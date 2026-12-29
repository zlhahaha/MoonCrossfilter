///|
/// A projected data source bound to a crossfilter cube. Always append
/// through this handle when accepting records from an external source.
struct Table {
  schema : Schema
  engine : @cf.Cube[Row]
}

///|
/// Return false for an exact measurement that cannot serve as a coordinate.
fn bind_dimension(
  engine : @cf.Cube[Row],
  spec : Column,
) -> Bool raise @cf.FilterError {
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
    Fixed(_) => return false
  }
  true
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
  // Register on an empty cube so all validation precedes indexing rows.
  let engine = @cf.Cube::new([])
  for name in dimensions {
    let spec = self.schema.columns[self.schema.index(name)]
    let bound = bind_dimension(engine, spec) catch {
      _ => raise DuplicateIndex(name)
    }
    if !bound {
      raise WrongType(name)
    }
  }
  engine.append(rows)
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
  self.reconcile(name, batch, None)
}

///|
/// Apply a batch of complete rows by key. Insert new keys and overwrite
/// matching keys, retaining other rows unless explicitly listed in remove.
/// A missing removal target, repeated key, or rejected input aborts all edits.
pub fn Table::patch(
  self : Table,
  name : String,
  batch : Batch,
  remove~ : Array[String] = [],
) -> @cf.Applied raise TableError {
  self.reconcile(name, batch, Some(remove))
}

///|
/// None denotes an authoritative snapshot. Some([]) is an upsert-only batch.
fn Table::reconcile(
  self : Table,
  name : String,
  batch : Batch,
  removals : Array[String]?,
) -> @cf.Applied raise TableError {
  let rows = self.validated(batch, false)
  let col = self.schema.columns[self.schema.index(name)]
  if col.kind != Text || col.nullable {
    raise InvalidKey(name)
  }
  let key = (row : Row) => row.text(name).unwrap()
  try {
    match removals {
      None => self.engine.sync(key, rows, (a, b) => a.values == b.values)
      Some(ids) => {
        let edits : Array[@cf.Mutation[Row]] = rows.map(row => Put(row))
        for id in ids {
          edits.push(Delete(id))
        }
        self.engine.mutate(key, edits)
      }
    }
  } catch {
    @cf.DuplicateSource(id) | @cf.RepeatedKey(id) | @cf.AlreadyExists(id) =>
      raise DuplicateKey(id)
    @cf.NotFound(id) => raise MissingRow(id)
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
  guard self.columns[self.index(name)].kind.unit_scale() is Some(scale) else {
    raise WrongType(name)
  }
  format_units(amount, scale)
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
