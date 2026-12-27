///|
/// Capture a detached copy of every constraint, suitable for undo with apply().
pub fn[T] Cube::filters(self : Cube[T]) -> Array[(String, Filter)] {
  let saved = []
  for name, a in self.axes {
    let filter = match a.current {
      OneOf(xs) => OneOf(xs.copy())
      other => other
    }
    saved.push((name, filter))
  }
  saved.sort_by((a, b) => a.0.compare(b.0))
  saved
}

///|
/// Explain which filters hide a source record. Returns None for an invalid index.
pub fn[T] Cube::excluded_by(self : Cube[T], index : Int32) -> Array[String]? {
  if index < 0 || index >= self.size() {
    return None
  }
  let mask = self.masks[index]
  let out = []
  for name, a in self.axes {
    if (mask & a.bit) != 0UL {
      out.push(name)
    }
  }
  out.sort()
  Some(out)
}

///|
/// Materialize just one page of results, in original input order.
/// Negative offsets are treated as zero.
pub fn[T] Cube::page(
  self : Cube[T],
  offset : Int32,
  limit : Int32,
  ignore~ : Array[String] = [],
) -> Array[T] raise FilterError {
  let bits = self.skip_bits(ignore)
  let out = []
  if limit <= 0 {
    return out
  }
  let mut remaining = offset
  for i, mask in self.masks {
    if (bits & mask) != mask {
      continue
    }
    if remaining > 0 {
      remaining -= 1
      continue
    }
    out.push(self.rows[i])
    if out.length() == limit {
      break
    }
  }
  out
}
