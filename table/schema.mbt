///|
/// Input types. Fixed stores exact decimal units in an Int64. The input
/// must be a JSON number with a preserved representation or a decimal string.
#derive(Eq)
pub(all) enum Kind {
  Text
  Flag
  Integer
  Decimal
  Fixed(Int32)
  Tags
}

///|
/// Decimal places for values stored as integral measurement units.
fn Kind::unit_scale(self : Kind) -> Int32? {
  match self {
    Integer => Some(0)
    Fixed(scale) => Some(scale)
    _ => None
  }
}

///|
/// A column specification. Labels are used verbatim, including whitespace.
#derive(Eq)
pub(all) struct Column {
  name : String
  kind : Kind
  nullable : Bool
}

///|
/// Structured setup and validation errors. Row numbers start at one.
pub(all) suberror TableError {
  EmptySchema
  DuplicateColumn(String)
  UnknownColumn(String)
  BadScale(String)
  WrongType(String)
  InvalidDocument
  RowRejected(Issue)
  IncompatibleSchema
  DuplicateIndex(String)
  TooManyIndexes
  InvalidKey(String)
  DuplicateKey(String)
  MissingRow(String)
}

///|
/// A validated projection from JSON objects into typed records.
struct Schema {
  columns : Array[Column]
  positions : Map[String, Int32]
  strict : Bool
}

///|
/// Shorthand for required columns. Null and absent fields are equivalent
/// for columns explicitly marked nullable.
pub fn column(name : String, kind : Kind, nullable~ : Bool = false) -> Column {
  { name, kind, nullable, }
}

///|
/// Compile once for reuse across batches. Unknown fields may optionally
/// be treated as row errors, rather than being discarded.
pub fn Schema::new(
  columns : Array[Column],
  strict~ : Bool = false,
) -> Schema raise TableError {
  if columns.is_empty() {
    raise EmptySchema
  }
  let positions = Map([])
  for i, col in columns {
    if positions.contains(col.name) {
      raise DuplicateColumn(col.name)
    }
    if col.kind is Fixed(scale) && (scale < 0 || scale > 18) {
      raise BadScale(col.name)
    }
    positions[col.name] = i
  }
  { columns: columns.copy(), positions, strict, }
}

///|
/// Column definitions in source order.
pub fn Schema::columns(self : Schema) -> Array[Column] {
  self.columns.copy()
}

///|
fn Schema::index(self : Schema, name : String) -> Int32 raise TableError {
  guard self.positions.get(name) is Some(i) else { raise UnknownColumn(name) }
  i
}

///|
/// Lookup by declared name.
pub fn Schema::get(self : Schema, name : String) -> Column? {
  self.positions.get(name).map(i => self.columns[i])
}

///|
/// A validated projected value. Fixed amounts are expressed in minor units.
#derive(Eq)
pub(all) enum Value {
  Absent
  Label(String)
  Boolean(Bool)
  Whole(Int32)
  Real(Double)
  Units(Int64)
  List(Array[String])
}

///|
fn Value::snapshot(self : Value) -> Value {
  match self {
    List(xs) => List(xs.copy())
    _ => self
  }
}

///|
/// Typed immutable record. Array-valued fields are copied when read.
struct Row {
  schema : Schema
  values : Array[Value]
}

///|
/// None denotes an unknown name. Some(Absent) denotes a declared null.
pub fn Row::get(self : Row, name : String) -> Value? {
  self.schema.positions.get(name).map(i => self.values[i].snapshot())
}

///|
/// String accessor with a missing value distinct from the empty string.
pub fn Row::text(self : Row, name : String) -> String? {
  match self.get(name) {
    Some(Label(s)) => Some(s)
    _ => None
  }
}

///|
/// Strict 32-bit integer projection.
pub fn Row::integer(self : Row, name : String) -> Int32? {
  match self.get(name) {
    Some(Whole(n)) => Some(n)
    _ => None
  }
}

///|
/// Numeric coordinate. Fixed units are intentionally not rounded to Double.
pub fn Row::number(self : Row, name : String) -> Double? {
  match self.get(name) {
    Some(Whole(n)) => Some(n.to_double())
    Some(Real(x)) => Some(x)
    _ => None
  }
}

///|
/// Measurement in exact units for sums or distributions.
pub fn Row::units(self : Row, name : String) -> Int64? {
  match self.get(name) {
    Some(Whole(n)) => Some(n.to_int64())
    Some(Units(n)) => Some(n)
    _ => None
  }
}

///|
/// A detached list, preserving source order and duplicates.
pub fn Row::tags(self : Row, name : String) -> Array[String]? {
  match self.get(name) {
    Some(List(xs)) => Some(xs)
    _ => None
  }
}

///|
/// Failure reason without copying the original payload into diagnostics.
#derive(Eq)
pub(all) enum Reason {
  Malformed
  ExpectedObject
  MissingRequired
  UnexpectedField
  ExpectedText
  ExpectedBoolean
  ExpectedInteger
  ExpectedNumber
  ExpectedTags
  InvalidAmount
}

///|
/// First problem found in an input record. Line numbers include blanks for NDJSON.
pub(all) struct Issue {
  row : Int32
  column : String?
  reason : Reason
}
