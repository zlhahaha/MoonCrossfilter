///|
/// Policy for a committed batch. Auto is the default for apply and select.
#derive(Eq)
pub(all) enum Strategy {
  Auto
  Indexed
  Scan
}

// Both span lists are ordered and non-overlapping. Count their symmetric
// difference without fetching a single posting. Avoid summing two full sizes.

///|
fn NumericIndex::changed_count(
  self : NumericIndex,
  old : Filter,
  next : Filter,
) -> Int32 {
  let left = self.spans(old)
  let right = self.spans(next)
  let mut a = 0
  let mut b = 0
  for p in left {
    a += p.1 - p.0
  }
  for p in right {
    b += p.1 - p.0
  }
  let mut i = 0
  let mut j = 0
  while i < left.length() && j < right.length() {
    let x = left[i]
    let y = right[j]
    let shared = (x.1.min(y.1) - x.0.max(y.0)).max(0)
    a -= shared
    b -= shared
    if x.1 <= y.1 {
      i += 1
    } else {
      j += 1
    }
  }
  let missing = if old.accepts_number(None) != next.accepts_number(None) {
    self.missing.length()
  } else {
    0
  }
  a + b + missing
}

// A single-valued label index has disjoint postings. Count changed keys
// directly, including when one side represents the entire source.

///|
fn label_changes(
  buckets : Map[String, Array[Int32]],
  size : Int32,
  old : Filter,
  next : Filter,
) -> Int32 {
  fn only(a : Map[String, Bool], b : Map[String, Bool]) -> Int32 {
    let mut n = 0
    for k in a.keys() {
      if !b.contains(k) && buckets.get(k) is Some(ids) {
        n += ids.length()
      }
    }
    n
  }
  match (choices(old), choices(next)) {
    (Some(a), Some(b)) => only(a, b) + only(b, a)
    (None, Some(s)) | (Some(s), None) => size - only(s, {})
    _ => 0
  }
}

// A tag may share postings with other tags. Sample at most 128 positions
// across the source. Estimates affect cost only, never query semantics.

///|
fn TagIndex::estimated_changes(
  self : TagIndex,
  old : Filter,
  next : Filter,
) -> Int32 {
  let before = tag_predicate(old)
  let after = tag_predicate(next)
  let n = self.rows.length()
  let samples = n.min(128)
  if samples == 0 {
    return 0
  }
  let step = n / samples
  let tail = n % samples
  let mut changed = 0
  for i in 0..<samples {
    // Offset within each stratum varies to avoid aliasing periodic tags.
    let offset = (i * 73 + 19) % step
    let tags = self.rows[i * step + i * tail / samples + offset]
    if before(tags) != after(tags) {
      changed += 1
    }
  }
  changed * step + changed * tail / samples
}

///|
// Crossover estimates from examples/compare. A label lookup or a tag
// predicate costs more than a single numeric range check.
#cfg(target="js")
const CROSSOVER : Double = 0.05

///|
#cfg(not(target="js"))
const CROSSOVER : Double = 0.12

///|
fn[T] choose_strategy(
  edits : Array[(Axis[T], Filter)],
  size : Int32,
) -> Strategy {
  if size < 256 || edits.is_empty() {
    return Indexed
  }
  let mut work = 0.0
  let mut cost = 0.0
  for edit in edits {
    let (axis, next) = edit
    let n = match axis.index {
      Numbers(_, data) => {
        if next is Windows(ranges) && ranges.length() > 4 {
          return Indexed
        }
        cost += 1.0
        data.changed_count(axis.current, next)
      }
      Labels(_, buckets) => {
        cost += 1.5
        label_changes(buckets, size, axis.current, next)
      }
      Tags(_, data) => {
        cost += 2.0
        data.estimated_changes(axis.current, next)
      }
    }
    work += n.to_double()
  }
  if work >= size.to_double() * cost * CROSSOVER {
    Scan
  } else {
    Indexed
  }
}

// Compile membership tests once per batch. Unedited dimensions keep their
// cached bits, even when the selected count itself does not change.

///|
fn[T] Index::predicate(
  self : Index[T],
  rows : Array[T],
  filter : Filter,
) -> (Int32) -> Bool {
  if filter is Any {
    return _ => true
  }
  match self {
    Labels(project, _) => {
      let selected = choices(filter).unwrap()
      i => selected.contains(project(rows[i]))
    }
    Tags(_, data) => {
      let accept = tag_predicate(filter)
      i => accept(data.rows[i])
    }
    Numbers(project, _) => i => filter.accepts_number(project(rows[i]))
  }
}

///|
fn[T] Cube::commit_scan(
  self : Cube[T],
  edits : Array[(Axis[T], Filter)],
) -> Change {
  let checks = edits.map(pair => {
    (pair.0.bit, pair.0.index.predicate(self.rows, pair.1))
  })
  for pair in edits {
    pair.0.current = pair.1.clone_filter()
  }
  let mut entered = 0
  let mut exited = 0
  let mut touched = 0
  fn update_row(i : Int32, old : UInt64, now : UInt64) -> Unit {
    self.masks[i] = now
    touched += 1
    if old == 0UL {
      exited += 1
    }
    if now == 0UL {
      entered += 1
    }
    for v in self.views {
      v.stage(i, old, now)
    }
    for handler in self.listeners {
      handler.update(self.rows[i], old, now)
    }
  }
  if checks.length() == 1 {
    let (bit, accept) = checks[0]
    for i, old in self.masks {
      if ((old & bit) == 0UL) != accept(i) {
        update_row(i, old, old ^ bit)
      }
    }
  } else if !checks.is_empty() {
    for i, old in self.masks {
      let mut now = old
      for check in checks {
        let (bit, accept) = check
        if ((old & bit) == 0UL) != accept(i) {
          now = now ^ bit
        }
      }
      if now != old {
        update_row(i, old, now)
      }
    }
  }
  for v in self.views {
    v.flush()
  }
  self.selected += entered - exited
  { touched, entered, exited, }
}

///|
/// Apply a validated batch with explicit policy. Returns the net change
/// and the concrete path taken. Ordinary callers can keep using apply.
pub fn[T] Cube::apply_with(
  self : Cube[T],
  edits : Array[(String, Filter)],
  policy : Strategy,
) -> (Change, Strategy) raise FilterError {
  let plan = self.validate_batch(edits).filter(pair => pair.0.current != pair.1)
  let strategy = if policy == Auto {
    choose_strategy(plan, self.size())
  } else {
    policy
  }
  let change = if strategy == Scan {
    self.commit_scan(plan)
  } else {
    self.commit_index(self.index_plan(plan))
  }
  (change, strategy)
}
