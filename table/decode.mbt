///|
/// Validated rows and rejected input positions from one import.
/// The caller chooses whether to reject the entire batch or accept good rows.
struct Batch {
  schema : Schema
  records : Array[Row]
  problems : Array[Issue]
  positions : Array[Int32]
}

///|
/// Number of accepted records.
pub fn Batch::count(self : Batch) -> Int32 {
  self.records.length()
}

///|
/// All rejected lines with one diagnostic each, in source order.
pub fn Batch::issues(self : Batch) -> Array[Issue] {
  self.problems.copy()
}

///|
/// Original row numbers of the accepted records.
pub fn Batch::source_rows(self : Batch) -> Array[Int32] {
  self.positions.copy()
}

///|
/// Strict by default. Partial acceptance must be explicitly requested.
pub fn Batch::rows(
  self : Batch,
  partial~ : Bool = false,
) -> Array[Row] raise TableError {
  if !partial && !self.problems.is_empty() {
    raise RowRejected(self.problems[0])
  }
  self.records.copy()
}

///|
fn Column::decode(self : Column, input : Json) -> Result[Value, Reason] {
  if input is Null {
    if self.nullable {
      return Ok(Absent)
    }
    return Err(MissingRequired)
  }
  match self.kind {
    Text =>
      match input {
        String(s) => Ok(Label(s))
        _ => Err(ExpectedText)
      }
    Flag =>
      match input {
        True => Ok(Boolean(true))
        False => Ok(Boolean(false))
        _ => Err(ExpectedBoolean)
      }
    Integer => {
      guard input is Number(_, repr=Some(raw)) &&
        parse_units(raw, 0) is Some(n) &&
        n >= -2147483648L &&
        n <= 2147483647L else {
        return Err(ExpectedInteger)
      }
      Ok(Whole(n.to_int()))
    }
    Decimal => {
      guard input is Number(n, ..) && !n.is_inf() && !n.is_nan() else {
        return Err(ExpectedNumber)
      }
      Ok(Real(n))
    }
    Fixed(scale) => {
      let raw = match input {
        String(s) => s
        Number(_, repr=Some(s)) => s
        _ => return Err(InvalidAmount)
      }
      match parse_units(raw, scale) {
        Some(x) => Ok(Units(x))
        None => Err(InvalidAmount)
      }
    }
    Tags => {
      guard input is Array(xs) else { return Err(ExpectedTags) }
      let tags = []
      for x in xs {
        guard x is String(tag) else { return Err(ExpectedTags) }
        tags.push(tag)
      }
      Ok(List(tags))
    }
  }
}

///|
fn Schema::empty_batch(self : Schema) -> Batch {
  { schema: self, records: [], problems: [], positions: [], }
}

///|
fn Batch::accept(self : Batch, row : Int32, value : Json) -> Unit {
  guard value is Object(fields) else {
    self.problems.push({ row, column: None, reason: ExpectedObject, })
    return
  }
  if self.schema.strict {
    for name in fields.keys() {
      if !self.schema.positions.contains(name) {
        self.problems.push({ row, column: Some(name), reason: UnexpectedField, })
        return
      }
    }
  }
  let values = []
  for col in self.schema.columns {
    match col.decode(fields.get_or_default(col.name, @json.null)) {
      Ok(x) => values.push(x)
      Err(reason) => {
        self.problems.push({ row, column: Some(col.name), reason, })
        return
      }
    }
  }
  self.records.push({ schema: self.schema, values, })
  self.positions.push(row)
}

///|
fn parse_document(text : StringView) -> Json? {
  Some(@json.parse(text, reject_duplicate_keys=true, preserve_number_repr=true)) catch {
    _ => None
  }
}

///|
/// Decode a JSON array of objects. A malformed root fails the entire call,
/// whereas invalid individual rows produce issues in the returned batch.
pub fn Schema::decode(self : Schema, text : String) -> Batch raise TableError {
  guard parse_document(text[:]) is Some(Array(records)) else {
    raise InvalidDocument
  }
  let batch = self.empty_batch()
  for i, record in records {
    batch.accept(i + 1, record)
  }
  batch
}

///|
/// Parse one JSON object per line. Whitespace-only lines are ignored.
/// A malformed line does not prevent validation of later records.
pub fn Schema::lines(self : Schema, text : String) -> Batch {
  let batch = self.empty_batch()
  let mut row = 0
  for line in text.split("\n") {
    row += 1
    let trimmed = line.trim()
    if trimmed.is_empty() {
      continue
    }
    match parse_document(trimmed) {
      Some(value) => batch.accept(row, value)
      None => batch.problems.push({ row, column: None, reason: Malformed, })
    }
  }
  batch
}

///|
fn Value::json(self : Value, kind : Kind) -> Json {
  match self {
    Absent => @json.null
    Label(s) => @json.Json::string(s)
    Boolean(flag) => @json.Json::boolean(flag)
    Whole(n) => @json.Json::number(n.to_double())
    Real(x) => @json.Json::number(x)
    // Only Fixed columns decode to Units. Use the same scale as Schema::format.
    Units(n) => @json.Json::string(format_units(n, kind.unit_scale().unwrap()))
    List(xs) => @json.Json::array(xs.map(s => @json.Json::string(s)))
  }
}

///|
/// Encode only declared columns. Exact amounts use decimal strings.
pub fn Row::to_object(self : Row) -> Json {
  let fields = Map([])
  for i, col in self.schema.columns {
    fields[col.name] = self.values[i].json(col.kind)
  }
  @json.Json::object(fields)
}

///|
/// Export visible records in source order for round-trip tests or downloads.
pub fn export_rows(rows : Array[Row], lines~ : Bool = false) -> String {
  if lines {
    return rows.map(row => row.to_object().stringify()).join("\n")
  }
  @json.Json::array(rows.map(row => row.to_object())).stringify()
}
