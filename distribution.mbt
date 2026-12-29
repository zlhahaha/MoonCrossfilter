///|
/// Sorted, duplicate-compressed snapshot. Cumulative counts include the
/// current entry. Rank and range queries take logarithmic time.
struct Distribution {
  keys : Array[Int64]
  prefix : Array[Int32]
  n : Int32
}

///|
fn Acc::distribution(self : Acc) -> Distribution {
  let keys = []
  let prefix = []
  let mut n = 0
  for x, freq in self.weights {
    n += freq
    keys.push(x)
    prefix.push(n)
  }
  { keys, prefix, n, }
}

///|
/// Return exact order statistics for a group, including empty groups.
pub fn[T] View::distribution(self : View[T], key : String) -> Distribution? {
  self.groups.get(key).map(Acc::distribution)
}

///|
/// Maintain frequencies of a numeric measurement, with no need to assign group keys.
pub fn[T] Cube::distribution(
  self : Cube[T],
  measure : (T) -> Int64,
  ignore~ : Array[String] = [],
) -> Live[Distribution] raise FilterError {
  self.reduce(
    Acc::empty,
    (a, r) => {
      a.adjust(measure(r), 1)
      a
    },
    (a, r) => {
      a.adjust(measure(r), -1)
      a
    },
    Acc::distribution,
    ignore~,
  )
}

///|
/// Number of observations including repeated values.
pub fn Distribution::count(self : Distribution) -> Int32 {
  self.n
}

///|
/// Number of distinct observed values.
pub fn Distribution::distinct(self : Distribution) -> Int32 {
  self.keys.length()
}

///|
fn Distribution::bound(
  self : Distribution,
  value : Int64,
  after : Bool,
) -> Int32 {
  let mut lo = 0
  let mut hi = self.keys.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    let x = self.keys[mid]
    if x < value || (after && x == value) {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  if lo == 0 {
    0
  } else {
    self.prefix[lo - 1]
  }
}

///|
/// Number strictly below value, or below or equal when inclusive.
pub fn Distribution::rank(
  self : Distribution,
  value : Int64,
  inclusive~ : Bool = false,
) -> Int32 {
  self.bound(value, inclusive)
}

///|
/// Exact multiplicity.
pub fn Distribution::frequency(self : Distribution, value : Int64) -> Int32 {
  self.bound(value, true) - self.bound(value, false)
}

///|
/// Count observations in [lo,hi). Empty and reversed queries give zero.
pub fn Distribution::between(
  self : Distribution,
  lo : Int64,
  hi : Int64,
) -> Int32 {
  if hi <= lo {
    return 0
  }
  self.rank(hi) - self.rank(lo)
}

///|
/// Zero-based order statistic. Does not convert large integers to floating point.
pub fn Distribution::nth(self : Distribution, index : Int32) -> Int64? {
  if index < 0 || index >= self.n {
    return None
  }
  let mut lo = 0
  let mut hi = self.prefix.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if self.prefix[mid] <= index {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  Some(self.keys[lo])
}

///|
/// Empirical CDF, with all ties at the query value included.
pub fn Distribution::cdf(self : Distribution, value : Int64) -> Double? {
  if self.n == 0 {
    return None
  }
  Some(self.bound(value, true).to_double() / self.n.to_double())
}

///|
/// Nearest-rank percentile. Zero selects the minimum.
pub fn Distribution::nearest(self : Distribution, p : Double) -> Int64? {
  if !(p >= 0.0 && p <= 1.0) || self.n == 0 {
    return None
  }
  // Invert the same discrete CDF exposed by cdf(), including at ties.
  let size = self.n.to_double()
  let rank = (p * size).round()
  let index = if p > rank / size { rank.to_int() } else { rank.to_int() - 1 }
  self.nth(index.max(0))
}

///|
/// Linear interpolation at p*(n-1), also known as type 7.
/// Empty samples and invalid probabilities return None.
pub fn Distribution::quantile(self : Distribution, p : Double) -> Double? {
  if !(p >= 0.0 && p <= 1.0) || self.n == 0 {
    return None
  }
  if p == 0.25 || p == 0.5 || p == 0.75 {
    return Some(self.quartile4((p * 4.0).to_int()).to_double() / 4.0)
  }
  Some(
    @percentile.interpolate(self.n - 1, p, i => self.nth(i).unwrap().to_double()),
  )
}

///|
/// A value with its multiplicity.
pub(all) struct Frequency {
  value : Int64
  count : Int32
}

///|
/// Sorted unique observations with their weights.
pub fn Distribution::frequencies(self : Distribution) -> Array[Frequency] {
  let out = []
  let mut prev = 0
  for i, x in self.keys {
    let end = self.prefix[i]
    out.push({ value: x, count: end - prev, })
    prev = end
  }
  out
}

///|
/// All most frequent values in ascending order.
pub fn Distribution::modes(self : Distribution) -> Array[Int64] {
  let result = []
  let mut best = 0
  for f in self.frequencies() {
    if f.count > best {
      best = f.count
      result.clear()
    }
    if f.count == best {
      result.push(f.value)
    }
  }
  result
}

///|
/// A box plot with observed whiskers and counts outside Tukey's fences.
pub(all) struct BoxPlot {
  low : Int64
  q1 : Double
  median : Double
  q3 : Double
  high : Int64
  lower_outliers : Int32
  upper_outliers : Int32
}

///|
/// Type-7 quartiles have denominator four. Keep the numerator exact
/// through fence comparisons, even if two Int64 keys round to one Double.
fn Distribution::quartile4(self : Distribution, part : Int32) -> @bigint.BigInt {
  let pos = (self.n - 1).to_int64() * part.to_int64()
  let lo = (pos / 4L).to_int()
  let rem = (pos % 4L).to_int()
  let a = @bigint.BigInt::from_int64(self.nth(lo).unwrap())
  if rem == 0 {
    return a * @bigint.BigInt::from_int(4)
  }
  let b = @bigint.BigInt::from_int64(self.nth(lo + 1).unwrap())
  a * @bigint.BigInt::from_int(4 - rem) + b * @bigint.BigInt::from_int(rem)
}

///|
/// Find the first key on or above a lower fence, or above an upper fence.
fn Distribution::fence_bound(
  self : Distribution,
  fence8 : @bigint.BigInt,
  upper : Bool,
) -> Int32 {
  let mut lo = 0
  let mut hi = self.keys.length()
  let eight = @bigint.BigInt::from_int(8)
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    let x = @bigint.BigInt::from_int64(self.keys[mid]) * eight
    if x < fence8 || (upper && x == fence8) {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}

///|
/// Use interpolated quartiles and whiskers within 1.5 interquartile ranges.
pub fn Distribution::box_plot(self : Distribution) -> BoxPlot? {
  if self.n == 0 {
    return None
  }
  let q1 = self.quartile4(1)
  let q3 = self.quartile4(3)
  let spread = (q3 - q1) * @bigint.BigInt::from_int(3)
  let low = self.keys[self.fence_bound(q1 + q1 - spread, false)]
  let high = self.keys[self.fence_bound(q3 + q3 + spread, true) - 1]
  Some({
    low,
    q1: q1.to_double() / 4.0,
    median: self.quartile4(2).to_double() / 4.0,
    q3: q3.to_double() / 4.0,
    high,
    lower_outliers: self.rank(low),
    upper_outliers: self.n - self.rank(high, inclusive=true),
  })
}

///|
/// Weighted mean after removing the same fraction of observations from both
/// tails. Trimming is by observation count, even when a tied run is split.
pub fn Distribution::trimmed_mean(
  self : Distribution,
  fraction : Double,
) -> Double? {
  if self.n == 0 || !(fraction >= 0.0 && fraction < 0.5) {
    return None
  }
  let size = self.n.to_double()
  let nearest = (size * fraction).round()
  let drop = if fraction < nearest / size {
    nearest.to_int() - 1
  } else {
    nearest.to_int()
  }
  let end = self.n - drop
  // Each half times the total observation count fits in Int64 (n < 2^31).
  // Recombine once, before conversion, to preserve cancellation near zero.
  let mut high = 0L
  let mut low = 0L
  let mut prev = 0
  for i, x in self.keys {
    let next = self.prefix[i]
    let used = next.min(end) - prev.max(drop)
    if used > 0 {
      high += (x >> 32) * used.to_int64()
      low += (x & 4294967295L) * used.to_int64()
    }
    prev = next
    if prev >= end {
      break
    }
  }
  let sum = @bigint.BigInt::from_int64(high) *
    @bigint.BigInt::from_int64(4294967296L) +
    @bigint.BigInt::from_int64(low)
  Some(sum.to_double() / (end - drop).to_double())
}
