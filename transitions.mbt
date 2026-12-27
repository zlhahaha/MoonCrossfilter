// Store only toggled dimension bits. Each validated axis visits a row at
// most once, so zero is an unambiguous "not touched" sentinel in dense mode.

///|
priv struct Transitions {
  sparse : Map[Int32, UInt64]
  mut dense : Array[UInt64]?
  order : Array[Int32]
  threshold : Int32
  size : Int32
}

///|
fn Transitions::new(size : Int32) -> Transitions {
  { sparse: {}, dense: None, order: [], threshold: (size / 16).max(256), size, }
}

///|
fn Transitions::promote(self : Transitions) -> Unit {
  let full = Array::make(self.size, 0UL)
  for id, mask in self.sparse {
    full[id] = mask
    self.order.push(id)
  }
  self.sparse.clear()
  self.dense = Some(full)
}

///|
fn Transitions::flip(self : Transitions, id : Int32, bit : UInt64) -> Unit {
  match self.dense {
    Some(data) => {
      if data[id] == 0UL {
        self.order.push(id)
      }
      data[id] = data[id] | bit
    }
    None => {
      self.sparse[id] = self.sparse.get_or_default(id, 0UL) | bit
      if self.sparse.length() >= self.threshold {
        self.promote()
      }
    }
  }
}

///|
fn Transitions::length(self : Transitions) -> Int32 {
  match self.dense {
    Some(_) => self.order.length()
    None => self.sparse.length()
  }
}

///|
fn Transitions::bits(self : Transitions, id : Int32) -> UInt64 {
  match self.dense {
    Some(data) => data[id]
    None => self.sparse.get_or_default(id, 0UL)
  }
}

///|
fn Transitions::each(
  self : Transitions,
  visit : (Int32, UInt64) -> Unit,
) -> Unit {
  match self.dense {
    Some(data) =>
      for id in self.order {
        visit(id, data[id])
      }
    None =>
      for id, mask in self.sparse {
        visit(id, mask)
      }
  }
}

///|
fn compare_entry(a : (Double, Int32), b : (Double, Int32)) -> Int32 {
  let cmp = a.0.compare(b.0)
  if cmp == 0 {
    a.1.compare(b.1)
  } else {
    cmp
  }
}

// Sorted append is linear in new records only. Otherwise sort only the
// incoming batch and merge backward into the expanded original array.

///|
fn[T] NumericIndex::ingest(
  self : NumericIndex,
  rows : Array[T],
  base : Int32,
  key : (T) -> Double?,
) -> Unit {
  if self.sorted.is_empty() {
    for i, row in rows {
      self.insert(base + i, key(row))
    }
    self.sorted.sort_by(compare_entry)
    return
  }
  let incoming : Array[(Double, Int32)] = []
  let mut ordered = true
  for i, row in rows {
    match key(row) {
      None => self.missing.push(base + i)
      Some(value) => {
        if !incoming.is_empty() && incoming[incoming.length() - 1].0 > value {
          ordered = false
        }
        incoming.push((value, base + i))
      }
    }
  }
  if incoming.is_empty() {
    return
  }
  if !ordered {
    incoming.sort_by(compare_entry)
  }
  let n = self.sorted.length()
  if self.sorted[n - 1].0 <= incoming[0].0 {
    self.sorted.append(incoming)
    return
  }
  let mut a = n - 1
  let mut b = incoming.length() - 1
  let mut dest = n + incoming.length() - 1
  self.sorted.resize(dest + 1, (0.0, 0))
  while b >= 0 {
    if a >= 0 && self.sorted[a].0 > incoming[b].0 {
      self.sorted[dest] = self.sorted[a]
      a -= 1
    } else {
      self.sorted[dest] = incoming[b]
      b -= 1
    }
    dest -= 1
  }
}
