///|
/// Histogram boundaries must increase strictly. Fixed-width constructors
/// reject excessive allocations and bounds outside the Int32 domain.
pub(all) suberror BucketError {
  UnsortedCut(Int32)
  InvalidWidth
  TooManyCuts
  Overflow
}

///|
/// Reusable boundaries. Each cut belongs to the bucket on its right.
struct Buckets {
  cuts : Array[Int32]
}

///|
/// Make a partition from sorted, unique breakpoints. Zero cuts is valid.
pub fn Buckets::new(cuts : Array[Int32]) -> Buckets raise BucketError {
  for i in 1..<cuts.length() {
    if cuts[i] <= cuts[i - 1] {
      raise UnsortedCut(i)
    }
  }
  { cuts: cuts.copy(), }
}

///|
/// Regular interior bins plus two open tails. Example: (0,10,2) gives
/// (-infinity,0), [0,10), [10,20), [20,infinity).
pub fn Buckets::regular(
  origin : Int32,
  width : Int32,
  count : Int32,
) -> Buckets raise BucketError {
  if width <= 0 || count <= 0 {
    raise InvalidWidth
  }
  if count > 1000000 {
    raise TooManyCuts
  }
  let end = origin.to_int64() + width.to_int64() * count.to_int64()
  if end > 2147483647L {
    raise Overflow
  }
  let cuts = Array::makei(count + 1, i => {
    (origin.to_int64() + width.to_int64() * i.to_int64()).to_int()
  })
  { cuts, }
}

///|
/// Locate a value by upper bound search.
pub fn Buckets::locate(self : Buckets, value : Int32) -> Int32 {
  let mut lo = 0
  let mut hi = self.cuts.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if self.cuts[mid] <= value {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}

///|
/// Number of buckets including open tails.
pub fn Buckets::length(self : Buckets) -> Int32 {
  self.cuts.length() + 1
}

///|
/// Convert a bucket back to a numeric filter suitable for brushing.
pub fn Buckets::filter(self : Buckets, index : Int32) -> Filter? {
  if index < 0 || index >= self.length() {
    return None
  }
  if self.cuts.is_empty() {
    return Some(Present)
  }
  if index == 0 {
    return Some(Below(self.cuts[0]))
  }
  if index == self.cuts.length() {
    return Some(AtLeast(self.cuts[index - 1]))
  }
  Some(Range(self.cuts[index - 1], self.cuts[index]))
}

///|
/// A half-open histogram bar. Missing bounds denote open tails.
pub(all) struct Bar {
  lower : Int32?
  upper : Int32?
  count : Int32
  sum : Int64
  cumulative : Int32
}

///|
priv struct HistogramState {
  counts : Array[Int32]
  sums : Array[Int64]
  mut missing : Int32
}

///|
/// Snapshot of a live histogram. Missing values do not enter any bar.
struct Histogram {
  buckets : Buckets
  bars : Array[Bar]
  absent : Int32
}

///|
fn Buckets::start(self : Buckets) -> HistogramState {
  {
    counts: Array::make(self.length(), 0),
    sums: Array::make(self.length(), 0L),
    missing: 0,
  }
}

///|
fn HistogramState::edit(
  self : HistogramState,
  buckets : Buckets,
  value : Int32?,
  sign : Int32,
) -> HistogramState {
  match value {
    None => self.missing += sign
    Some(x) => {
      let i = buckets.locate(x)
      self.counts[i] += sign
      self.sums[i] += sign.to_int64() * x.to_int64()
    }
  }
  self
}

///|
fn HistogramState::finish(
  self : HistogramState,
  buckets : Buckets,
) -> Histogram {
  let mut n = 0
  let bars = []
  for i, count in self.counts {
    n += count
    let lower = if i == 0 { None } else { Some(buckets.cuts[i - 1]) }
    let upper = if i == buckets.cuts.length() {
      None
    } else {
      Some(buckets.cuts[i])
    }
    bars.push({ lower, upper, count, sum: self.sums[i], cumulative: n, })
  }
  { buckets, bars, absent: self.missing, }
}

///|
/// Track a fixed set of numeric bins in logarithmic time per row transition.
pub fn[T] Cube::histogram(
  self : Cube[T],
  buckets : Buckets,
  value : (T) -> Int32?,
  ignore~ : Array[String] = [],
) -> Live[Histogram] raise FilterError {
  self.reduce(
    () => buckets.start(),
    (s, row) => s.edit(buckets, value(row), 1),
    (s, row) => s.edit(buckets, value(row), -1),
    s => s.finish(buckets),
    ignore~,
  )
}

///|
/// Return all bars in ascending order, including empty intervals.
pub fn Histogram::bars(self : Histogram) -> Array[Bar] {
  self.bars.copy()
}

///|
/// Number of missing measurements.
pub fn Histogram::missing(self : Histogram) -> Int32 {
  self.absent
}

///|
/// Number of measurements excluding missing values.
pub fn Histogram::count(self : Histogram) -> Int32 {
  self.bars[self.bars.length() - 1].cumulative
}

///|
/// Bar containing a particular value.
pub fn Histogram::at(self : Histogram, value : Int32) -> Bar {
  self.bars[self.buckets.locate(value)]
}

///|
/// Compare only partitions with identical boundaries. For each bar return
/// the signed shift in probability mass, excluding missing observations.
pub fn Histogram::shift(
  self : Histogram,
  baseline : Histogram,
) -> Array[Double]? {
  if self.buckets.cuts != baseline.buckets.cuts ||
    self.count() == 0 ||
    baseline.count() == 0 {
    return None
  }
  let n = self.count().to_double()
  let m = baseline.count().to_double()
  Some(
    Array::makei(self.bars.length(), i => {
      self.bars[i].count.to_double() / n -
      baseline.bars[i].count.to_double() / m
    }),
  )
}

///|
/// Total variation distance between two nonempty, comparable histograms.
pub fn Histogram::distance(self : Histogram, baseline : Histogram) -> Double? {
  guard self.shift(baseline) is Some(changes) else { return None }
  let mut total = 0.0
  for x in changes {
    total += x.abs()
  }
  Some(total / 2.0)
}
