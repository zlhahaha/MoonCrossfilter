///|
priv struct NumericIndex {
  sorted : Array[(Int32, Int32)]
  missing : Array[Int32]
}

///|
/// Preserve nulls separately so zero and missing never compare equal.
pub fn[T] Cube::optional_number(
  self : Cube[T],
  name : String,
  key : (T) -> Int32?,
) -> Unit raise FilterError {
  self.register(name, Numbers(key, { sorted: [], missing: [], }))
}

///|
fn NumericIndex::insert(self : NumericIndex, id : Int32, x : Int32?) -> Unit {
  match x {
    Some(value) => self.sorted.push((value, id))
    None => self.missing.push(id)
  }
}

///|
fn Filter::accepts_number(self : Filter, value : Int32?) -> Bool {
  match (self, value) {
    (Any, _) | (Missing, None) | (Present, Some(_)) => true
    (AtLeast(lo), Some(x)) => x >= lo
    (Below(hi), Some(x)) => x < hi
    (Range(lo, hi), Some(x)) => lo <= x && x < hi
    (Windows(windows), Some(x)) =>
      windows.any(pair => pair.0 <= x && x < pair.1)
    _ => false
  }
}

// Collapse overlapping or touching intervals in index space. Gaps with no
// observations disappear naturally. Caller-owned arrays are never sorted.

///|
fn NumericIndex::spans(
  self : NumericIndex,
  filter : Filter,
) -> Array[(Int32, Int32)] {
  let d = self.sorted
  match filter {
    Any | Present => [(0, d.length())]
    AtLeast(lo) => [(lower(d, lo), d.length())]
    Below(hi) => [(0, lower(d, hi))]
    Range(lo, hi) => [(lower(d, lo), lower(d, hi))]
    Windows(ranges) => {
      let spans = ranges.map(r => (lower(d, r.0), lower(d, r.1)))
      spans.sort_by((a, b) => a.0.compare(b.0))
      let merged : Array[(Int32, Int32)] = []
      for span in spans {
        let (lo, hi) = span
        if lo == hi {
          continue
        }
        let last = merged.length() - 1
        if last >= 0 && lo <= merged[last].1 {
          let (a, b) = merged[last]
          merged[last] = (a, b.max(hi))
        } else {
          merged.push(span)
        }
      }
      merged
    }
    _ => []
  }
}

// Two monotone cursors subtract sorted lists of disjoint half-open spans.
// Each pass enumerates only postings in the difference.

///|
fn NumericIndex::subtract(
  self : NumericIndex,
  source : Array[(Int32, Int32)],
  exclude : Array[(Int32, Int32)],
  emit : (Int32) -> Unit,
) -> Unit {
  let mut j = 0
  for span in source {
    let (lo, hi) = span
    let mut pos = lo
    while j < exclude.length() && exclude[j].0 < hi {
      let (a, b) = exclude[j]
      for k in pos..<a {
        emit(self.sorted[k].1)
      }
      pos = pos.max(b)
      if b >= hi {
        break
      }
      j += 1
    }
    for k in pos..<hi {
      emit(self.sorted[k].1)
    }
  }
}

///|
fn NumericIndex::changes(
  self : NumericIndex,
  old : Filter,
  next : Filter,
  visit : (Int32) -> Unit,
) -> Unit {
  if old.accepts_number(None) != next.accepts_number(None) {
    for i in self.missing {
      visit(i)
    }
  }
  let a = self.spans(old)
  let b = self.spans(next)
  self.subtract(a, b, visit)
  self.subtract(b, a, visit)
}
