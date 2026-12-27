///|
/// Report errors identify an invalid column, operation or row before a
/// result is returned. Existing frames are immutable.
pub(all) suberror ReportError {
  MissingField(String)
  DuplicateField(String)
  WrongField(String)
  UnequalLength(String)
  InvalidValue(String, Int32)
  InvalidWindow
  InvalidProbability
  MissingKey
  DuplicateJoinKey(Int32)
  TooDeep
}

///|
/// Typed columns. Missing numeric results propagate as None. Labels remain
/// separate from numbers, so identifiers such as "001" never lose zeros.
pub(all) enum Field {
  Labels(Array[String])
  Numbers(Array[Double?])
}

///|
fn Field::length(self : Field) -> Int32 {
  match self {
    Labels(xs) => xs.length()
    Numbers(xs) => xs.length()
  }
}

///|
fn Field::copy(self : Field) -> Field {
  match self {
    Labels(xs) => Labels(xs.copy())
    Numbers(xs) => Numbers(xs.copy())
  }
}

///|
/// A rectangular, immutable report snapshot. Analytical numbers use Double.
/// Keep exact source values in the original Bin for accounting or export.
struct Frame {
  names : Array[String]
  fields : Map[String, Field]
  n : Int32
}

///|
fn validate_field(
  name : String,
  field : Field,
  length : Int32,
) -> Unit raise ReportError {
  if field.length() != length {
    raise UnequalLength(name)
  }
  if field is Numbers(xs) {
    for i, value in xs {
      if value is Some(x) && (x.is_nan() || x.is_inf()) {
        raise InvalidValue(name, i)
      }
    }
  }
}

///|
/// Construct a frame from columns of equal length. All input arrays are copied.
pub fn Frame::new(columns : Array[(String, Field)]) -> Frame raise ReportError {
  let names = []
  let fields = Map([])
  let n = if columns.is_empty() { 0 } else { columns[0].1.length() }
  for item in columns {
    let (name, col) = item
    if fields.contains(name) {
      raise DuplicateField(name)
    }
    validate_field(name, col, n)
    fields[name] = col.copy()
    names.push(name)
  }
  { names, fields, n, }
}

///|
/// Number of rows in this report.
pub fn Frame::length(self : Frame) -> Int32 {
  self.n
}

///|
/// Column names in declaration order.
pub fn Frame::columns(self : Frame) -> Array[String] {
  self.names.copy()
}

///|
fn Frame::lookup(self : Frame, name : String) -> Field raise ReportError {
  guard self.fields.get(name) is Some(f) else { raise MissingField(name) }
  f
}

///|
fn Frame::numbers(
  self : Frame,
  name : String,
) -> Array[Double?] raise ReportError {
  guard self.lookup(name) is Numbers(xs) else { raise WrongField(name) }
  xs
}

///|
fn Frame::labels(
  self : Frame,
  name : String,
) -> Array[String] raise ReportError {
  guard self.lookup(name) is Labels(xs) else { raise WrongField(name) }
  xs
}

///|
/// Read a defensive copy of a label column.
pub fn Frame::keys(
  self : Frame,
  name : String,
) -> Array[String] raise ReportError {
  self.labels(name).copy()
}

///|
/// Read a defensive copy of a numeric column.
pub fn Frame::values(
  self : Frame,
  name : String,
) -> Array[Double?] raise ReportError {
  self.numbers(name).copy()
}

///|
fn Frame::with_field(
  self : Frame,
  name : String,
  col : Field,
) -> Frame raise ReportError {
  if self.fields.contains(name) {
    raise DuplicateField(name)
  }
  validate_field(name, col, self.n)
  let names = self.names.copy()
  let fields = self.fields.copy()
  names.push(name)
  fields[name] = col
  { names, fields, n: self.n, }
}

///|
/// Add a caller-defined column. Existing columns are shared safely.
pub fn Frame::add(
  self : Frame,
  name : String,
  col : Field,
) -> Frame raise ReportError {
  self.with_field(name, col.copy())
}

///|
/// Select or reorder columns without editing the original report.
pub fn Frame::project(
  self : Frame,
  names : Array[String],
) -> Frame raise ReportError {
  let fields = Map([])
  for name in names {
    if fields.contains(name) {
      raise DuplicateField(name)
    }
    fields[name] = self.lookup(name)
  }
  { fields, names: names.copy(), n: self.n, }
}

///|
fn Frame::take(self : Frame, ids : Array[Int32]) -> Frame {
  let fields = Map([])
  for name, f in self.fields {
    let column : Field = match f {
      Labels(xs) => Labels(ids.map(i => xs[i]))
      Numbers(xs) => Numbers(ids.map(i => xs[i]))
    }
    fields[name] = column
  }
  { names: self.names, fields, n: ids.length(), }
}

///|
/// Page by current report order, with negative offsets clamped to zero.
pub fn Frame::page(self : Frame, offset : Int32, limit : Int32) -> Frame {
  let start = offset.max(0).min(self.n)
  let size = limit.max(0).min(self.n - start)
  self.take(Array::makei(size, i => start + i))
}

///|
/// Post-aggregation filter. The supplied predicate decides how to handle nulls.
pub fn Frame::having(
  self : Frame,
  name : String,
  keep : (Double?) -> Bool,
) -> Frame raise ReportError {
  let xs = self.numbers(name)
  let ids = []
  for i, x in xs {
    if keep(x) {
      ids.push(i)
    }
  }
  self.take(ids)
}

///|
/// Limit rows to a collection of dimension values.
pub fn Frame::where_in(
  self : Frame,
  name : String,
  allowed : Array[String],
) -> Frame raise ReportError {
  let xs = self.labels(name)
  let members = Map([])
  for k in allowed {
    members[k] = true
  }
  let ids = []
  for i, x in xs {
    if members.contains(x) {
      ids.push(i)
    }
  }
  self.take(ids)
}

///|
/// Export row objects in current order, with null for missing numbers.
pub fn Frame::json(self : Frame) -> Json {
  let out = []
  for i in 0..<self.n {
    let fields = Map([])
    for name in self.names {
      fields[name] = match self.fields[name] {
        Labels(xs) => @json.Json::string(xs[i])
        Numbers(xs) =>
          match xs[i] {
            Some(x) => @json.Json::number(x)
            None => @json.null
          }
      }
    }
    out.push(@json.Json::object(fields))
  }
  @json.Json::array(out)
}
