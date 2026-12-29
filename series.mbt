///|
/// Fixed-width, finite time grid. Callers supply integer ticks such as
/// minutes since a chosen epoch. Calendar and timezone handling is external.
struct Timeline {
  origin : Int32
  width : Int32
  end : Int32
  length : Int32
}

///|
/// Create count full periods of equal width. Reject unrepresentable end
/// bounds instead of wrapping, including on the JavaScript target.
pub fn Timeline::new(
  origin : Int32,
  width : Int32,
  count : Int32,
) -> Timeline raise BucketError {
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
  { origin, width, length: count, end: end.to_int(), }
}

///|
/// Zero-based period index, absent outside the grid.
pub fn Timeline::period(self : Timeline, tick : Int32) -> Int32? {
  if tick < self.origin || tick >= self.end {
    return None
  }
  Some(
    ((tick.to_int64() - self.origin.to_int64()) / self.width.to_int64()).to_int(),
  )
}

///|
fn Timeline::edge(self : Timeline, index : Int32) -> Int32 {
  (self.origin.to_int64() + index.to_int64() * self.width.to_int64()).to_int()
}

///|
/// Brush one or more complete periods [start,stop).
pub fn Timeline::brush(self : Timeline, start : Int32, stop : Int32) -> Filter? {
  if start < 0 || stop > self.length || start >= stop {
    return None
  }
  Some(Range(self.edge(start), self.edge(stop)))
}

///|
priv struct SeriesState {
  totals : Array[Int64]
  counts : Array[Int32]
  mut before : Int32
  mut after : Int32
}

///|
fn Timeline::start(self : Timeline) -> SeriesState {
  {
    totals: Array::make(self.length, 0L),
    counts: Array::make(self.length, 0),
    before: 0,
    after: 0,
  }
}

///|
fn SeriesState::adjust(
  self : SeriesState,
  grid : Timeline,
  tick : Int32,
  value : Int64,
  sign : Int32,
) -> SeriesState {
  match grid.period(tick) {
    Some(i) => {
      self.totals[i] += value * sign.to_int64()
      self.counts[i] += sign
    }
    None =>
      if tick < grid.origin {
        self.before += sign
      } else {
        self.after += sign
      }
  }
  self
}

///|
/// Immutable snapshot with prefix sums for constant-time interval totals.
struct Series {
  grid : Timeline
  totals : Array[Int64]
  counts : Array[Int32]
  before : Int32
  after : Int32
}

///|
fn SeriesState::freeze(self : SeriesState, grid : Timeline) -> Series {
  let totals = [0L]
  let counts = [0]
  for i, n in self.counts {
    counts.push(counts[i] + n)
    totals.push(totals[i] + self.totals[i])
  }
  { grid, totals, counts, before: self.before, after: self.after, }
}

///|
/// Live time series with explicit empty periods. Updates are constant time
/// per row, snapshots linear in the number of periods. Keep prefix totals
/// and requested window sums within the signed 64-bit range.
pub fn[T] Cube::series(
  self : Cube[T],
  grid : Timeline,
  tick : (T) -> Int32,
  measure~ : (T) -> Int64 = _ => 1L,
  ignore~ : Array[String] = [],
) -> Live[Series] raise FilterError {
  self.reduce(
    () => grid.start(),
    (s, r) => s.adjust(grid, tick(r), measure(r), 1),
    (s, r) => s.adjust(grid, tick(r), measure(r), -1),
    s => s.freeze(grid),
    ignore~,
  )
}

///|
/// Records outside the time grid as (before, after).
pub fn Series::outside(self : Series) -> (Int32, Int32) {
  (self.before, self.after)
}

///|
/// Number of periods including gaps.
pub fn Series::length(self : Series) -> Int32 {
  self.grid.length
}

///|
/// Aggregate over a half-open interval in the source tick units.
pub(all) struct Window {
  start : Int32
  stop : Int32
  count : Int32
  sum : Int64
}

///|
/// Mean per record, undefined when there were no records.
pub fn Window::mean(self : Window) -> Double? {
  if self.count == 0 {
    None
  } else {
    Some(self.sum.to_double() / self.count.to_double())
  }
}

///|
fn Series::slice(self : Series, a : Int32, b : Int32) -> Window {
  {
    start: self.grid.edge(a),
    stop: self.grid.edge(b),
    count: self.counts[b] - self.counts[a],
    sum: self.totals[b] - self.totals[a],
  }
}

///|
/// Query [start,stop) by period index. Invalid windows return None.
pub fn Series::window(self : Series, start : Int32, stop : Int32) -> Window? {
  if start < 0 || stop > self.length() || start >= stop {
    return None
  }
  Some(self.slice(start, stop))
}

///|
/// One bar per period, including gaps.
pub fn Series::points(self : Series) -> Array[Window] {
  Array::makei(self.length(), i => self.slice(i, i + 1))
}

///|
/// Cumulative observations ending at every period boundary.
pub fn Series::cumulative(self : Series) -> Array[Window] {
  Array::makei(self.length(), i => self.slice(0, i + 1))
}

///|
/// Trailing windows aligned to the last included period. Set partial to
/// include shorter leading windows while the full span is unavailable.
pub fn Series::rolling(
  self : Series,
  width : Int32,
  partial~ : Bool = false,
) -> Array[Window] {
  if width <= 0 {
    return []
  }
  let first = if partial { 1 } else { width }
  let out = []
  for end in first..<=self.length() {
    out.push(self.slice((end - width).max(0), end))
  }
  out
}

///|
/// Partition into non-overlapping windows. The last block may be shorter.
pub fn Series::resample(
  self : Series,
  width : Int32,
  keep_tail~ : Bool = true,
) -> Array[Window] {
  if width <= 0 {
    return []
  }
  let out = []
  let mut pos = 0
  while pos < self.length() {
    let remaining = self.length() - pos
    if !keep_tail && remaining < width {
      break
    }
    let next = pos + width.min(remaining)
    out.push(self.slice(pos, next))
    pos = next
  }
  out
}

///|
/// Maximal runs with zero records. A zero-sum period with observations
/// never counts as a gap.
pub fn Series::gaps(self : Series, minimum~ : Int32 = 1) -> Array[Window] {
  let gaps = []
  let mut i = 0
  while i < self.length() {
    let start = i
    while i < self.length() && self.counts[i] == self.counts[i + 1] {
      i += 1
    }
    if i - start >= minimum.max(1) {
      gaps.push(self.slice(start, i))
    }
    i += 1
  }
  gaps
}

///|
/// Pair of equal-width windows. Sums may be zero or negative.
pub(all) struct PeriodComparison {
  previous : Window
  current : Window
}

///|
/// Relative change using the absolute baseline as denominator.
/// A zero baseline has no well-defined relative change.
pub fn PeriodComparison::growth(self : PeriodComparison) -> Double? {
  let before = self.previous.sum
  let after = self.current.sum
  if before == 0L {
    return None
  }
  // Same-sign differences fit in Int64 and can be one minor unit even
  // when the totals round to the same Double. Opposite signs cannot
  // cancel but the difference can exceed the signed integer range.
  let delta = if (before < 0L) == (after < 0L) {
    (after - before).to_double()
  } else {
    after.to_double() - before.to_double()
  }
  Some(delta / before.to_double().abs())
}

///|
/// Compare each complete trailing window with the one lag periods earlier.
/// For adjacent windows set lag equal to width.
pub fn Series::compare_periods(
  self : Series,
  width : Int32,
  lag : Int32,
) -> Array[PeriodComparison] {
  if width <= 0 ||
    lag <= 0 ||
    width > self.length() ||
    lag > self.length() - width {
    return []
  }
  let out = []
  for end in (width + lag)..<=self.length() {
    let previous = self.slice(end - lag - width, end - lag)
    let current = self.slice(end - width, end)
    out.push({ previous, current, })
  }
  out
}
