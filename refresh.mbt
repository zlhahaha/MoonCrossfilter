///|
/// Total number of records, including filtered-out rows.
pub fn[T] Cube::size(self : Cube[T]) -> Int32 {
  self.rows.length()
}

///|
/// Index a batch and immediately apply existing filters to the new rows.
/// Numeric columns re-sort on insertion, so prefer batches to single rows.
pub fn[T] Cube::append(self : Cube[T], rows : Array[T]) -> Unit {
  if rows.is_empty() {
    return
  }
  let base = self.size()
  let masks = Array::make(rows.length(), 0UL)
  for a in self.axes.values() {
    a.index.ingest(rows, base)
    match (a.index, a.current) {
      (Tags(_, data), filter) => {
        let accept = tag_predicate(filter)
        for i in 0..<rows.length() {
          if !accept(data.rows[base + i]) {
            masks[i] = masks[i] | a.bit
          }
        }
      }
      (Labels(key, _), OneOf(_)) => {
        let set = choices(a.current).unwrap()
        for i, row in rows {
          if !set.contains(key(row)) {
            masks[i] = masks[i] | a.bit
          }
        }
      }
      (Numbers(key, _), filter) =>
        for i, row in rows {
          if !filter.accepts_number(key(row)) {
            masks[i] = masks[i] | a.bit
          }
        }
      _ => ()
    }
  }
  for i, row in rows {
    self.rows.push(row)
    self.masks.push(masks[i])
    if masks[i] == 0UL {
      self.selected += 1
    }
    for handler in self.listeners {
      handler.ingest(row, masks[i])
    }
    for v in self.views {
      v.add(row, masks[i])
    }
  }
}

///|
/// Replace the dataset, retaining indexes' definitions, constraints and view handles.
/// Groups no longer present in the new source disappear entirely.
pub fn[T] Cube::replace(self : Cube[T], rows : Array[T]) -> Unit {
  for a in self.axes.values() {
    match a.index {
      Tags(_, data) => {
        data.rows.clear()
        data.postings.clear()
      }
      Labels(_, b) => b.clear()
      Numbers(_, data) => {
        data.sorted.clear()
        data.missing.clear()
      }
    }
  }
  for v in self.views {
    for key in v.groups.keys() {
      v.touch(key)
    }
    v.cells.clear()
    v.shared.clear()
    v.groups.clear()
  }
  for handler in self.listeners {
    (handler.reset)()
  }
  self.generation.val = false
  self.generation = Ref(true)
  self.rows.clear()
  self.masks.clear()
  self.selected = 0
  self.append(rows)
}

///|
/// Delete matching source rows (including hidden ones) and compact indexes.
pub fn[T] Cube::remove_if(self : Cube[T], predicate : (T) -> Bool) -> Int32 {
  let kept = self.rows.filter(row => !predicate(row))
  let deleted = self.size() - kept.length()
  if deleted > 0 {
    self.replace(kept)
  }
  deleted
}

///|
/// Stop maintaining a view. It remains readable at its last state.
/// Returns false if already detached or owned by another cube.
pub fn[T] Cube::detach(self : Cube[T], view : View[T]) -> Bool {
  for i, v in self.views {
    if physical_equal(v, view) {
      ignore(self.views.remove(i))
      return true
    }
  }
  false
}
