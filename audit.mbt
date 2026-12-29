///|
/// First mismatch discovered by an integrity scan. Locations use dimension
/// names, source positions and zero-based view registration order.
#derive(Eq)
pub(all) enum Fault {
  LabelMismatch(String, Int32)
  NumberMismatch(String, Int32)
  TagsMismatch(String, Int32)
  VisibilityMismatch(Int32)
  CountMismatch(Int32, Int32)
  GroupMismatch(Int32, Int32)
  MeasureMismatch(Int32, Int32)
  SummaryMismatch(Int32, String)
}

///|
/// Size and selectivity of one index. Entries may exceed rows for tags.
pub(all) struct IndexReport {
  name : String
  family : Family
  entries : Int32
  distinct : Int32
  missing : Int32
  largest_bucket : Int32
}

///|
/// A structural inventory. Counts are logical entries, not heap bytes.
pub(all) struct Inventory {
  rows : Int32
  selected : Int32
  indexes : Array[IndexReport]
  views : Int32
  reducers : Int32
  groups : Int32
  weight_entries : Int32
}

///|
fn posting_report(
  name : String,
  family : Family,
  buckets : Map[String, Array[Int32]],
  missing : Int32,
) -> IndexReport {
  let mut entries = 0
  let mut largest_bucket = 0
  for ids in buckets.values() {
    entries += ids.length()
    largest_bucket = largest_bucket.max(ids.length())
  }
  {
    name,
    family,
    entries,
    distinct: buckets.length(),
    missing,
    largest_bucket,
  }
}

///|
fn NumericIndex::report(self : NumericIndex, name : String) -> IndexReport {
  let mut distinct = 0
  let mut run = 0
  let mut largest_bucket = 0
  for i, pair in self.sorted {
    if i == 0 || self.sorted[i - 1].0 != pair.0 {
      distinct += 1
      run = 0
    }
    run += 1
    largest_bucket = largest_bucket.max(run)
  }
  {
    name,
    family: Numeric,
    entries: self.sorted.length(),
    distinct,
    missing: self.missing.length(),
    largest_bucket,
  }
}

///|
/// Inspect posting counts, sparsity and materialized group state.
pub fn[T] Cube::inventory(self : Cube[T]) -> Inventory {
  let indexes = []
  for name, a in self.axes {
    let report = match a.index {
      Numbers(_, d) => d.report(name)
      Labels(_, buckets) => posting_report(name, Category, buckets, 0)
      Tags(_, data) => {
        let mut missing = 0
        for row in data.rows {
          if row.is_empty() {
            missing += 1
          }
        }
        posting_report(name, MultiTag, data.postings, missing)
      }
    }
    indexes.push(report)
  }
  indexes.sort_by((a, b) => a.name.compare(b.name))
  let mut groups = 0
  let mut weight_entries = 0
  for view in self.views {
    groups += view.output.groups.length()
    for acc in view.output.groups.values() {
      weight_entries += acc.weights.length()
    }
  }
  {
    rows: self.size(),
    selected: self.count(),
    indexes,
    groups,
    weight_entries,
    views: self.views.length(),
    reducers: self.listeners.length(),
  }
}

// Independent row predicates deliberately bypass span arithmetic, posting
// differences and the bit-transition path used by apply.

///|
fn[T] Axis::accepts(self : Axis[T], row : T) -> Bool {
  match self.index {
    Labels(key, _) =>
      match self.current {
        OneOf(xs) => xs.contains(key(row))
        _ => true
      }
    Numbers(key, _) => self.current.accepts_number(key(row))
    Tags(key, _) => {
      let tags = key(row)
      match self.current {
        OneOf(xs) => xs.any(x => tags.contains(x))
        AllOf(xs) => xs.every(x => tags.contains(x))
        NoneOf(xs) => !xs.any(x => tags.contains(x))
        _ => true
      }
    }
  }
}

///|
fn[T] Index::drift(self : Index[T], name : String, rows : Array[T]) -> Fault? {
  match self {
    Labels(key, postings) =>
      for label, ids in postings {
        for id in ids {
          if key(rows[id]) != label {
            return Some(LabelMismatch(name, id))
          }
        }
      }
    Numbers(key, data) => {
      for pair in data.sorted {
        let (value, id) = pair
        if key(rows[id]) != Some(value) {
          return Some(NumberMismatch(name, id))
        }
      }
      for id in data.missing {
        if key(rows[id]) != None {
          return Some(NumberMismatch(name, id))
        }
      }
    }
    Tags(key, data) =>
      for i, row in rows {
        let current = Map([])
        for tag in key(row) {
          current[tag] = true
        }
        let previous = data.rows[i]
        if current.length() != previous.length() ||
          !current.keys().all(k => previous.contains(k)) {
          return Some(TagsMismatch(name, i))
        }
      }
  }
  None
}

///|
priv struct Expected {
  values : Map[Int64, Int32]
  mut count : Int32
  mut sum : Int64
}

///|
fn Expected::empty() -> Expected {
  { values: {}, count: 0, sum: 0L, }
}

///|
fn Expected::record(self : Expected, x : Int64) -> Unit {
  self.values[x] = self.values.get_or_default(x, 0) + 1
  self.count += 1
  self.sum += x
}

///|
fn Expected::matches(self : Expected, acc : Acc) -> Bool {
  if self.count != acc.count ||
    self.sum != acc.sum ||
    self.values.length() != acc.weights.length() {
    return false
  }
  for x, n in self.values {
    if acc.weights.get(x) != Some(n) {
      return false
    }
  }
  true
}

///|
fn[T] Binding::check_source(
  self : Binding[T],
  index : Int32,
  rows : Array[T],
  masks : Array[UInt64],
) -> Fault? {
  let expected = Map([])
  for i, row in rows {
    let key = (self.project)(row)
    let value = (self.measure)(row)
    let cell = self.cells[i]
    guard self.output.groups.get(key) is Some(actual) &&
      physical_equal(actual, cell.acc) else {
      return Some(GroupMismatch(index, i))
    }
    if cell.value != value {
      return Some(MeasureMismatch(index, i))
    }
    let stats = expected.get_or_init(key, Expected::empty)
    if (masks[i] & self.skip) == masks[i] {
      stats.record(value)
    }
  }
  for key, acc in self.output.groups {
    guard expected.get(key) is Some(stats) && stats.matches(acc) else {
      return Some(SummaryMismatch(index, key))
    }
  }
  None
}

///|
/// Re-evaluate indexed projections, masks, count and grouped accumulators
/// against the source. Intended for diagnostics, outside the hot path.
/// Arbitrary user-defined reducers cannot be inspected.
pub fn[T] Cube::audit(self : Cube[T]) -> Fault? {
  for name, a in self.axes {
    if a.index.drift(name, self.rows) is Some(issue) {
      return Some(issue)
    }
  }
  let mut count = 0
  for i, row in self.rows {
    let mut expected = 0UL
    for a in self.axes.values() {
      if !a.accepts(row) {
        expected = expected | a.bit
      }
    }
    if self.masks[i] != expected {
      return Some(VisibilityMismatch(i))
    }
    if expected == 0UL {
      count += 1
    }
  }
  if count != self.count() {
    return Some(CountMismatch(count, self.count()))
  }
  for i, view in self.views {
    if view.check_source(i, self.rows, self.masks) is Some(issue) {
      return Some(issue)
    }
  }
  None
}

///|
/// Re-project all data after external changes to the source records.
/// Clears cached state, invalidates positions and retains constraints.
pub fn[T] Cube::reindex(self : Cube[T]) -> Unit {
  self.replace(self.rows.copy())
}
