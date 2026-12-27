///|
/// A detached subset of source positions and row references. Appending to
/// a cube preserves identity. Replacing or compacting it starts a new generation.
struct Cohort[T] {
  generation : Ref[Bool]
  ids : Array[Int32]
  rows : Array[T]
}

///|
/// Capture the current records without synchronizing future selections.
pub fn[T] Cube::cohort(
  self : Cube[T],
  ignore~ : Array[String] = [],
) -> Cohort[T] raise FilterError {
  let bits = self.skip_bits(ignore)
  let rows = []
  let ids = []
  for i, mask in self.masks {
    if (mask & bits) == mask {
      rows.push(self.rows[i])
      ids.push(i)
    }
  }
  { generation: self.generation, ids, rows, }
}

///|
/// Capture the result of an uncommitted scenario.
pub fn[T] Cube::scenario(
  self : Cube[T],
  edits : Array[(String, Filter)],
  ignore~ : Array[String] = [],
) -> Cohort[T] raise FilterError {
  let bits = self.skip_bits(ignore)
  let plan = self.plan(edits)
  let rows = []
  let ids = []
  for i, old in self.masks {
    let mask = plan.after.get_or_default(i, old)
    if (mask & bits) == mask {
      rows.push(self.rows[i])
      ids.push(i)
    }
  }
  { generation: self.generation, ids, rows, }
}

///|
/// True while the original source indices remain valid.
pub fn[T] Cohort::is_current(self : Cohort[T]) -> Bool {
  self.generation.val
}

///|
/// Number of distinct source positions.
pub fn[T] Cohort::count(self : Cohort[T]) -> Int32 {
  self.ids.length()
}

///|
/// Sorted source positions. Equal records at different positions are distinct.
pub fn[T] Cohort::indices(self : Cohort[T]) -> Array[Int32] {
  self.ids.copy()
}

///|
/// Selected records in source order.
pub fn[T] Cohort::rows(self : Cohort[T]) -> Array[T] {
  self.rows.copy()
}

///|
/// Logarithmic membership test by source position.
pub fn[T] Cohort::contains(self : Cohort[T], index : Int32) -> Bool {
  let mut lo = 0
  let mut hi = self.ids.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    let id = self.ids[mid]
    if id == index {
      return true
    }
    if id < index {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  false
}

///|
/// Set algebra by source position. No row hash or primary key is required.
pub(all) enum SetOp {
  Union
  Intersection
  Difference
  Exclusive
}

///|
/// Merge two ordered position lists in linear time. Different generations
/// cannot safely be joined even if their records compare equal.
pub fn[T] Cohort::combine(
  self : Cohort[T],
  other : Cohort[T],
  op : SetOp,
) -> Cohort[T] raise FilterError {
  if !physical_equal(self.generation, other.generation) {
    raise DifferentSource
  }
  let rows = []
  let ids = []
  let mut l = 0
  let mut r = 0
  while l < self.count() || r < other.count() {
    if r >= other.count() || (l < self.count() && self.ids[l] < other.ids[r]) {
      if !(op is Intersection) {
        ids.push(self.ids[l])
        rows.push(self.rows[l])
      }
      l += 1
    } else if l >= self.count() || self.ids[l] > other.ids[r] {
      if op is Union || op is Exclusive {
        ids.push(other.ids[r])
        rows.push(other.rows[r])
      }
      r += 1
    } else {
      if op is Union || op is Intersection {
        ids.push(self.ids[l])
        rows.push(self.rows[l])
      }
      l += 1
      r += 1
    }
  }
  { generation: self.generation, ids, rows, }
}

///|
/// Overlap counts and similarity of two captured sets.
pub(all) struct Overlap {
  retained : Int32
  lost : Int32
  gained : Int32
  jaccard : Double?
  retention : Double?
}

///|
fn ratio(n : Int32, d : Int32) -> Double? {
  if d == 0 {
    None
  } else {
    Some(n.to_double() / d.to_double())
  }
}

///|
/// Compare with a subsequent selection. Ratios with empty denominators
/// are undefined, including Jaccard for two empty cohorts.
pub fn[T] Cohort::overlap(
  self : Cohort[T],
  next : Cohort[T],
) -> Overlap raise FilterError {
  let retained = self.combine(next, Intersection).count()
  let lost = self.count() - retained
  let gained = next.count() - retained
  {
    retained,
    lost,
    gained,
    jaccard: ratio(retained, retained + lost + gained),
    retention: ratio(retained, self.count()),
  }
}

///|
/// A pair of grouped observations from two arbitrary cohorts. Aggregate
/// comparisons do not require identical record identity or origin.
pub(all) struct Comparison {
  key : String
  baseline : Bin
  current : Bin
  baseline_share : Double?
  current_share : Double?
}

///|
/// Relative change in count. Undefined for a newly appearing group.
pub fn Comparison::growth(self : Comparison) -> Double? {
  ratio(self.current.count - self.baseline.count, self.baseline.count)
}

///|
/// Difference of group means. A vanished group has no current mean.
pub fn Comparison::mean_change(self : Comparison) -> Double? {
  match (self.baseline.mean(), self.current.mean()) {
    (Some(a), Some(b)) => Some(b - a)
    _ => None
  }
}

///|
/// Absolute difference of proportions, expressed as a fraction.
pub fn Comparison::share_change(self : Comparison) -> Double? {
  match (self.baseline_share, self.current_share) {
    (Some(a), Some(b)) => Some(b - a)
    _ => None
  }
}

///|
fn[T] Cohort::aggregate(
  self : Cohort[T],
  key : (T) -> String,
  measure : (T) -> Int64,
) -> Map[String, Acc] {
  let groups = Map([])
  for row in self.rows {
    adjust_key(groups, key(row), measure(row), 1)
  }
  groups
}

///|
/// Compare per-key summaries, including keys present on only one side.
/// The first cohort is the baseline, the argument is the current sample.
pub fn[T] Cohort::compare_groups(
  self : Cohort[T],
  current : Cohort[T],
  key : (T) -> String,
  measure~ : (T) -> Int64 = _ => 1L,
) -> Array[Comparison] {
  let old = self.aggregate(key, measure)
  let now = current.aggregate(key, measure)
  let empty = Acc::empty()
  let keys = Map([])
  for k in old.keys() {
    keys[k] = true
  }
  for k in now.keys() {
    keys[k] = true
  }
  let labels = keys.keys().to_array()
  labels.sort()
  labels.map(k => {
    let a = old.get_or_default(k, empty).snapshot(k)
    let b = now.get_or_default(k, empty).snapshot(k)
    {
      key: k,
      baseline: a,
      current: b,
      baseline_share: ratio(a.count, self.count()),
      current_share: ratio(b.count, current.count()),
    }
  })
}
