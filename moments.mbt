///|
/// Paired sufficient statistics. Internal central moments avoid subtracting
/// squared totals and support both merging partitions and removing rows.
struct Moments {
  n : Int32
  invalid : Int32
  x : @center.Axis
  y : @center.Axis
  xy : Double
}

///|
fn Moments::block(x : Double, y : Double, n : Int32) -> Moments {
  {
    n,
    invalid: 0,
    x: @center.Axis::point(x),
    y: @center.Axis::point(y),
    xy: 0.0,
  }
}

///|
/// Identity element for merging partitions.
pub fn Moments::empty() -> Moments {
  Moments::block(0.0, 0.0, 0)
}

///|
fn Moments::adjust(
  self : Moments,
  pair : (Double, Double)?,
  sign : Int32,
) -> Moments {
  guard pair is Some((a, b)) &&
    !a.is_nan() &&
    !b.is_nan() &&
    !a.is_inf() &&
    !b.is_inf() else {
    return { ..self, invalid: self.invalid + sign, }
  }
  self.merge(Moments::block(a, b, sign))
}

///|
/// Add one observation. Non-finite pairs count as omitted.
pub fn Moments::push(self : Moments, x : Double, y : Double) -> Moments {
  self.adjust(Some((x, y)), 1)
}

///|
/// Combine disjoint samples using the parallel central moment formula.
pub fn Moments::merge(self : Moments, other : Moments) -> Moments {
  let invalid = self.invalid + other.invalid
  if self.n == 0 {
    return { ..other, invalid, }
  }
  if other.n == 0 {
    return { ..self, invalid, }
  }
  let n = self.n + other.n
  if n == 0 {
    return { ..Moments::empty(), invalid, }
  }
  let ratio = other.n.to_double() / n.to_double()
  let cross = self.n.to_double() * ratio
  let (x, dx) = self.x.join(other.x, ratio, cross)
  let (y, dy) = self.y.join(other.y, ratio, cross)
  if n == 1 {
    return { ..Moments::block(x.mean(), y.mean(), 1), invalid, }
  }
  let shift = x.shift + y.shift
  let left = @center.scale(self.xy, self.x.shift + self.y.shift - shift)
  let right = @center.scale(other.xy, other.x.shift + other.y.shift - shift)
  { n, invalid, x, y, xy: left + right + cross * dx * dy, }
}

///|
/// Number of finite pairs.
pub fn Moments::count(self : Moments) -> Int32 {
  self.n
}

///|
/// Number of missing or non-finite pairs.
pub fn Moments::omitted(self : Moments) -> Int32 {
  self.invalid
}

///|
/// Per-axis arithmetic means.
pub fn Moments::means(self : Moments) -> (Double, Double)? {
  if self.n == 0 {
    None
  } else {
    Some((self.x.mean(), self.y.mean()))
  }
}

///|
/// Divide by n or n-1. Both axes use the same complete pairs.
pub fn Moments::variances(
  self : Moments,
  sample~ : Bool = false,
) -> (Double, Double)? {
  let divisor = if sample { self.n - 1 } else { self.n }
  if divisor <= 0 {
    return None
  }
  let d = divisor.to_double()
  Some((self.x.variance(d), self.y.variance(d)))
}

///|
/// Standard deviations in input units.
pub fn Moments::deviations(
  self : Moments,
  sample~ : Bool = false,
) -> (Double, Double)? {
  let divisor = if sample { self.n - 1 } else { self.n }
  if divisor <= 0 {
    return None
  }
  let d = divisor.to_double()
  Some((self.x.deviation(d), self.y.deviation(d)))
}

///|
/// Population or sample covariance.
pub fn Moments::covariance(self : Moments, sample~ : Bool = false) -> Double? {
  let divisor = if sample { self.n - 1 } else { self.n }
  if divisor <= 0 {
    None
  } else {
    Some(
      @center.scale(self.xy / divisor.to_double(), self.x.shift + self.y.shift),
    )
  }
}

///|
/// Pearson correlation. Undefined for either constant axis.
pub fn Moments::correlation(self : Moments) -> Double? {
  if self.x.squares <= 0.0 || self.y.squares <= 0.0 {
    return None
  }
  let rho = self.xy / self.x.squares.sqrt() / self.y.squares.sqrt()
  Some(rho.max(-1.0).min(1.0))
}

///|
/// Ordinary least-squares line with an intercept.
pub(all) struct Trend {
  slope : Double
  intercept : Double
  r_squared : Double?
  residual_sum_squares : Double
  sample_size : Int32
}

///|
/// Fit y on x. A constant response gives a horizontal line and undefined R².
pub fn Moments::trend(self : Moments) -> Trend? {
  if self.x.squares <= 0.0 {
    return None
  }
  let coefficient = self.xy / self.x.squares
  let slope = @center.scale(coefficient, self.y.shift - self.x.shift)
  let base = self.y.high - coefficient * self.x.high
  let intercept = @center.scale(
    base + (self.y.low - coefficient * self.x.low),
    self.y.shift,
  )
  let r_squared = self.correlation().map(r => r * r)
  let residual_sum_squares = @center.scale(
    (self.y.squares - coefficient * self.xy).max(0.0),
    2 * self.y.shift,
  )
  Some({
    slope,
    intercept,
    r_squared,
    residual_sum_squares,
    sample_size: self.n,
  })
}

///|
/// Evaluate the fitted line at x.
pub fn Trend::predict(self : Trend, x : Double) -> Double {
  self.intercept + self.slope * x
}

///|
/// Residual standard error with two fitted coefficients.
pub fn Trend::residual_error(self : Trend) -> Double? {
  if self.sample_size <= 2 {
    return None
  }
  Some((self.residual_sum_squares / (self.sample_size - 2).to_double()).sqrt())
}

///|
/// Maintain bivariate moments on the selected rows using signed Welford
/// updates. Retain multiplicities for recovery after severe cancellation.
pub fn[T] Cube::moments(
  self : Cube[T],
  pair : (T) -> (Double, Double)?,
  ignore~ : Array[String] = [],
) -> Live[Moments] raise FilterError {
  self.reduce(
    MomentState::new,
    (s, r) => s.change(pair(r), 1),
    (s, r) => s.change(pair(r), -1),
    MomentState::read,
    ignore~,
  )
}
