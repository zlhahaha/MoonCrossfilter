///|
/// Paired sufficient statistics. Internal central moments avoid subtracting
/// squared totals and support both merging partitions and removing rows.
struct Moments {
  n : Int32
  invalid : Int32
  x : Double
  y : Double
  xx : Double
  yy : Double
  xy : Double
}

///|
/// Identity element for merging partitions.
pub fn Moments::empty() -> Moments {
  { n: 0, invalid: 0, x: 0.0, y: 0.0, xx: 0.0, yy: 0.0, xy: 0.0, }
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
  let n = self.n + sign
  if n == 0 {
    return { ..Moments::empty(), invalid: self.invalid, }
  }
  let weight = sign.to_double()
  let dx = a - self.x
  let dy = b - self.y
  let x = self.x + weight * dx / n.to_double()
  let y = self.y + weight * dy / n.to_double()
  if n == 1 {
    return { ..Moments::empty(), n, x, y, invalid: self.invalid, }
  }
  let xx = self.xx + weight * dx * (a - x)
  let yy = self.yy + weight * dy * (b - y)
  let xy = self.xy + weight * dx * (b - y)
  { n, x, y, xx: xx.max(0.0), yy: yy.max(0.0), xy, invalid: self.invalid, }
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
  let dx = other.x - self.x
  let dy = other.y - self.y
  let ratio = other.n.to_double() / n.to_double()
  let cross = self.n.to_double() * ratio
  {
    n,
    invalid,
    x: self.x + ratio * dx,
    y: self.y + ratio * dy,
    xx: self.xx + other.xx + cross * dx * dx,
    yy: self.yy + other.yy + cross * dy * dy,
    xy: self.xy + other.xy + cross * dx * dy,
  }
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
    Some((self.x, self.y))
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
  Some((self.xx / d, self.yy / d))
}

///|
/// Standard deviations in input units.
pub fn Moments::deviations(
  self : Moments,
  sample~ : Bool = false,
) -> (Double, Double)? {
  self.variances(sample~).map(v => (v.0.sqrt(), v.1.sqrt()))
}

///|
/// Population or sample covariance.
pub fn Moments::covariance(self : Moments, sample~ : Bool = false) -> Double? {
  let divisor = if sample { self.n - 1 } else { self.n }
  if divisor <= 0 {
    None
  } else {
    Some(self.xy / divisor.to_double())
  }
}

///|
/// Pearson correlation. Undefined for either constant axis.
pub fn Moments::correlation(self : Moments) -> Double? {
  if self.xx <= 0.0 || self.yy <= 0.0 {
    return None
  }
  let rho = self.xy / self.xx.sqrt() / self.yy.sqrt()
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
  if self.xx <= 0.0 {
    return None
  }
  let slope = self.xy / self.xx
  let intercept = self.y - slope * self.x
  let r_squared = self.correlation().map(r => r * r)
  let residual_sum_squares = (self.yy - slope * self.xy).max(0.0)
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
