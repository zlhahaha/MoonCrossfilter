///|
/// Mutations on a source with unique application keys. Rows are immutable.
/// Insert and Update enforce existence, Put accepts either case.
pub(all) enum Mutation[T] {
  Insert(T)
  Update(T)
  Put(T)
  Delete(String)
}

///|
/// Keyed batches validate the source and all operations before changing data.
pub(all) suberror MutationError {
  DuplicateSource(String)
  RepeatedKey(String)
  AlreadyExists(String)
  NotFound(String)
}

///|
/// Successful reconciliation. Lists preserve edit order, except sync removals
/// which are listed in original source order.
pub(all) struct Applied {
  inserted : Array[String]
  updated : Array[String]
  deleted : Array[String]
  selected_before : Int32
  selected_after : Int32
  rebuilt : Bool
}

///|
fn[T] Cube::positions(
  self : Cube[T],
  key : (T) -> String,
) -> Map[String, Int32] raise MutationError {
  let result = Map([])
  for i, row in self.rows {
    let id = key(row)
    if result.contains(id) {
      raise DuplicateSource(id)
    }
    result[id] = i
  }
  result
}

///|
priv struct Batch[T] {
  added : Array[T]
  patches : Map[Int32, T]
  removals : Map[Int32, Bool]
  inserted : Array[String]
  updated : Array[String]
  deleted : Array[String]
}

///|
fn[T] Batch::empty() -> Batch[T] {
  {
    added: [],
    patches: {},
    removals: {},
    inserted: [],
    updated: [],
    deleted: [],
  }
}

///|
fn[T] Batch::insert(self : Batch[T], id : String, row : T) -> Unit {
  self.inserted.push(id)
  self.added.push(row)
}

///|
fn[T] Batch::update(
  self : Batch[T],
  id : String,
  index : Int32,
  row : T,
) -> Unit {
  self.updated.push(id)
  self.patches[index] = row
}

///|
fn[T] Batch::delete(self : Batch[T], id : String, index : Int32) -> Unit {
  self.deleted.push(id)
  self.removals[index] = true
}

///|
fn[T] Batch::commit(self : Batch[T], cube : Cube[T]) -> Applied {
  let selected_before = cube.count()
  let rebuilt = !self.patches.is_empty() || !self.removals.is_empty()
  if rebuilt {
    let rows = []
    for i, row in cube.rows {
      if self.removals.contains(i) {
        continue
      }
      rows.push(self.patches.get_or_default(i, row))
    }
    rows.append(self.added)
    cube.replace(rows)
  } else {
    cube.append(self.added)
  }
  {
    inserted: self.inserted,
    updated: self.updated,
    deleted: self.deleted,
    selected_before,
    selected_after: cube.count(),
    rebuilt,
  }
}

///|
/// Apply one mutation per business key. The order of surviving rows stays
/// fixed. A mixed batch performs one rebuild, pure inserts use append.
pub fn[T] Cube::mutate(
  self : Cube[T],
  key : (T) -> String,
  mutations : Array[Mutation[T]],
) -> Applied raise MutationError {
  let positions = self.positions(key)
  let seen = Map([])
  let batch = Batch::empty()
  for op in mutations {
    let id = match op {
      Insert(row) | Update(row) | Put(row) => key(row)
      Delete(id) => id
    }
    if seen.contains(id) {
      raise RepeatedKey(id)
    }
    seen[id] = true
    match (op, positions.get(id)) {
      (Insert(_), Some(_)) => raise AlreadyExists(id)
      (Update(_) | Delete(_), None) => raise NotFound(id)
      (Insert(row) | Put(row), None) => batch.insert(id, row)
      (Update(row) | Put(row), Some(index)) => batch.update(id, index, row)
      (Delete(_), Some(index)) => batch.delete(id, index)
    }
  }
  batch.commit(self)
}

///|
/// Reconcile an authoritative snapshot by key. The equality callback may
/// skip unchanged rows. It must compare every projected field used by this
/// cube. The incoming array order affects newly inserted rows only.
pub fn[T] Cube::sync(
  self : Cube[T],
  key : (T) -> String,
  incoming : Array[T],
  same : (T, T) -> Bool,
) -> Applied raise MutationError {
  let positions = self.positions(key)
  let batch = Batch::empty()
  let seen = Map([])
  for row in incoming {
    let id = key(row)
    if seen.contains(id) {
      raise RepeatedKey(id)
    }
    seen[id] = true
    match positions.get(id) {
      Some(index) => {
        let old = self.rows[index]
        if !same(old, row) {
          batch.update(id, index, row)
        }
      }
      None => batch.insert(id, row)
    }
  }
  for index, row in self.rows {
    let id = key(row)
    if !seen.contains(id) {
      batch.delete(id, index)
    }
  }
  batch.commit(self)
}

///|
/// Key-based changes between captures. Rows are aligned by key even across
/// different source generations. Updated pairs are (old,new).
pub(all) struct RowDiff[T] {
  inserted : Array[T]
  removed : Array[T]
  updated : Array[(T, T)]
  unchanged : Int32
}

///|
/// Compare captured records by application identity. Unlike position-based
/// overlap, this method accepts snapshots from different cubes.
pub fn[T] Cohort::diff_rows(
  self : Cohort[T],
  other : Cohort[T],
  key : (T) -> String,
  same : (T, T) -> Bool,
) -> RowDiff[T] raise MutationError {
  let before = Map([])
  for row in self.rows {
    let id = key(row)
    if before.contains(id) {
      raise DuplicateSource(id)
    }
    before[id] = row
  }
  let seen = Map([])
  let inserted = []
  let updated = []
  let removed = []
  let mut unchanged = 0
  for row in other.rows {
    let id = key(row)
    if seen.contains(id) {
      raise RepeatedKey(id)
    }
    seen[id] = true
    match before.get(id) {
      None => inserted.push(row)
      Some(previous) =>
        if same(previous, row) {
          unchanged += 1
        } else {
          updated.push((previous, row))
        }
    }
  }
  for row in self.rows {
    if !seen.contains(key(row)) {
      removed.push(row)
    }
  }
  { inserted, removed, updated, unchanged, }
}
