///|
/// A projected data source bound to a crossfilter cube. Always append
/// through this handle when accepting records from an external source.
struct Table {
  schema : Schema
  engine : @cf.Cube[Row]
}

///|
fn register(
  engine : @cf.Cube[Row],
  spec : Column,
) -> Unit raise @cf.FilterError {
  let name = spec.name
  match spec.kind {
    Integer => engine.optional_number(name, row => row.integer(name))
    Decimal => engine.decimal(name, row => row.number(name))
    Tags =>
      engine.tags(name, row => {
        match row.tags(name) {
          Some(xs) => xs
          None => []
        }
      })
    Text | Flag => {
      fn labels(row : Row) -> Array[String] {
        match row.get(name) {
          Some(Label(s)) => [s]
          Some(Boolean(flag)) => [flag.to_string()]
          _ => []
        }
      }
      if spec.nullable {
        engine.tags(name, labels)
      } else {
        engine.category(name, row => labels(row)[0])
      }
    }
    Fixed(_) => () // Exact measures are not lossy floating point coordinates.
  }
}

///|
/// Bind specified columns as dimensions. Non-null text and flags are
/// categories. Nullable categorical data uses zero-or-one tags, preserving
/// genuine empty strings. Fixed is reserved for measurement.
pub fn Batch::bind(
  self : Batch,
  dimensions : Array[String],
  partial~ : Bool = false,
) -> Table raise TableError {
  let rows = self.rows(partial~)
  if dimensions.length() > 64 {
    raise TooManyIndexes
  }
  let seen = Map([])
  let specs = []
  for name in dimensions {
    if seen.contains(name) {
      raise DuplicateIndex(name)
    }
    seen[name] = true
    let spec = self.schema.columns[self.schema.index(name)]
    if spec.kind is Fixed(_) {
      raise WrongType(name)
    }
    specs.push(spec)
  }
  let engine = @cf.Cube::new(rows)
  for spec in specs {
    register(engine, spec) catch {
      _ => raise DuplicateIndex(spec.name)
    }
  }
  { schema: self.schema, engine, }
}

///|
/// Native cube for views, filters and snapshots. Keep row schemas compatible
/// if mutating the engine directly.
pub fn Table::cube(self : Table) -> @cf.Cube[Row] {
  self.engine
}

///|
fn Table::validated(
  self : Table,
  batch : Batch,
  partial : Bool,
) -> Array[Row] raise TableError {
  if self.schema.columns != batch.schema.columns {
    raise IncompatibleSchema
  }
  batch.rows(partial~)
}

///|
/// Append only after checking the entire input against the original schema.
pub fn Table::append(
  self : Table,
  batch : Batch,
  partial~ : Bool = false,
) -> Int32 raise TableError {
  let rows = self.validated(batch, partial)
  self.engine.append(rows)
  rows.length()
}

///|
/// Replace the source while retaining queries and attached views. A rejected
/// row prevents replacement unless partial acceptance is explicitly enabled.
pub fn Table::replace(
  self : Table,
  batch : Batch,
  partial~ : Bool = false,
) -> Unit raise TableError {
  let rows = self.validated(batch, partial)
  self.engine.replace(rows)
}

///|
/// Reconcile a complete batch by non-null text identifier. Quarantined
/// records always reject synchronization to avoid accidental deletion.
pub fn Table::sync(
  self : Table,
  name : String,
  batch : Batch,
) -> @cf.Applied raise TableError {
  let rows = self.validated(batch, false)
  let col = self.schema.columns[self.schema.index(name)]
  if col.kind != Text || col.nullable {
    raise InvalidKey(name)
  }
  self.engine.sync(r => r.text(name).unwrap(), rows, (a, b) => {
    a.values == b.values
  }) catch {
    @cf.DuplicateSource(id) | @cf.RepeatedKey(id) => raise DuplicateKey(id)
    _ => raise InvalidKey(name)
  }
}

///|
/// Construct a safe exact-value projection. An explicit fallback is
/// mandatory for nullable measurements to avoid silent imputation.
pub fn Schema::measure(
  self : Schema,
  name : String,
  missing? : Int64,
) -> ((Row) -> Int64) raise TableError {
  let col = self.columns[self.index(name)]
  if col.nullable && missing is None {
    raise WrongType(name)
  }
  match col.kind {
    Integer | Fixed(_) =>
      row => {
        match row.units(name) {
          Some(value) => value
          None => missing.unwrap()
        }
      }
    _ => raise WrongType(name)
  }
}

///|
/// Format an aggregated integer using the original column scale.
pub fn Schema::format(
  self : Schema,
  name : String,
  amount : Int64,
) -> String raise TableError {
  match self.columns[self.index(name)].kind {
    Integer => amount.to_string()
    Fixed(scale) => format_units(amount, scale)
    _ => raise WrongType(name)
  }
}

///|
/// Resolve a text or boolean group key at setup time.
pub fn Schema::label(
  self : Schema,
  name : String,
  missing? : String,
) -> ((Row) -> String) raise TableError {
  let col = self.columns[self.index(name)]
  if col.nullable && missing is None {
    raise WrongType(name)
  }
  match col.kind {
    Text | Flag =>
      row => {
        match row.get(name) {
          Some(Label(text)) => text
          Some(Boolean(flag)) => flag.to_string()
          _ => missing.unwrap()
        }
      }
    _ => raise WrongType(name)
  }
}
