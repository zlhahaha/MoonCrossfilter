///|
/// Total number of records, including filtered-out rows.
pub fn[T] Cube::size(self : Cube[T]) -> Int32 {
  self.rows.length()
}

///|
/// Index a batch and immediately apply existing filters to the new rows.
/// Sorted numeric batches append directly. Unordered data is merged.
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
  let n = rows.length()
  for a in self.axes.values() {
    // New postings can have entirely different cardinality, even if the
    // source length is unchanged. Keep only the projection and filter.
    a.index = match a.index {
      Tags(f, _) => Tags(f, { rows: Array(capacity=n), postings: {}, })
      Labels(f, _) => Labels(f, {})
      Numbers(f, _) => Numbers(f, { sorted: [], missing: [], })
    }
  }
  for v in self.views {
    for key in v.output.groups.keys() {
      v.output.touch(key)
    }
    reset_buffer(v.cells, n)
    reset_buffer(v.pending, 0)
    v.shared.clear()
    v.output.groups = Map([])
  }
  for handler in self.listeners {
    (handler.reset)()
  }
  self.generation.val = false
  self.generation = Ref(true)
  reset_buffer(self.rows, n)
  reset_buffer(self.masks, n)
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
    if physical_equal(v.output, view) {
      remove_registration(self.views, i)
      return true
    }
  }
  false
}

///|
/// Array::clear only changes length. Reuse the buffer when the next batch
/// overwrites all old positions, otherwise release its references first.
fn[T] reset_buffer(buffer : Array[T], next : Int32) -> Unit {
  let old = buffer.length()
  buffer.clear()
  if next < old || next == 0 {
    buffer.shrink_to_fit()
  }
  buffer.reserve_capacity(next)
}

///|
/// A shortened registry can still retain its last callback. Compact on
/// explicit teardown, outside the filter update path.
fn[T] remove_registration(items : Array[T], i : Int32) -> Unit {
  ignore(items.remove(i))
  items.shrink_to_fit()
}
