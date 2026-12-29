///|
/// A centered sum of squares in units of 2^shift. Keep the part of the
/// mean below the last bit of high so timestamps one ULP apart stay distinct.
pub struct Axis {
  shift : Int32
  high : Double
  low : Double
  squares : Double
}

///|
pub fn scale(x : Double, shift : Int32) -> Double {
  if shift == 0 || x == 0.0 {
    x
  } else {
    @math.scalbn(x, shift)
  }
}

///|
/// Reserve -1024 for a zero-only sample. Zeros then adopt the scale of
/// the first nonzero reading, even when that reading is subnormal.
/// Ordinary input stays in the original units. The bounds leave room
/// for squaring differences and accumulating up to Int32::max_value rows.
pub fn Axis::point(value : Double) -> Axis {
  let exponent = ((value.reinterpret_as_int64() >> 52).to_int() & 2047) - 1023
  let shift = if value == 0.0 {
    -1024
  } else if exponent < -400 || exponent > 400 {
    exponent
  } else {
    0
  }
  { shift, high: scale(value, -shift), low: 0.0, squares: 0.0, }
}

///|
/// Parallel centered moments, also valid for removal of a single point.
/// Return the difference of means in the new units for paired covariance.
pub fn Axis::join(
  self : Axis,
  other : Axis,
  ratio : Double,
  cross : Double,
) -> (Axis, Double) {
  let shift = self.shift.max(other.shift)
  let a = self.shift - shift
  let b = other.shift - shift
  let anchor = scale(self.high, a)
  let tail = scale(self.low, a)
  let delta = scale(other.high, b) - anchor + (scale(other.low, b) - tail)
  // Error-free TwoSum for the mean update. Only round the mean on output.
  let step = tail + ratio * delta
  let high = anchor + step
  let moved = high - anchor
  let low = anchor - (high - moved) + (step - moved)
  let pooled = scale(self.squares, 2 * a) + scale(other.squares, 2 * b)
  let squares = (pooled + cross * delta * delta).max(0.0)
  ({ shift, high, low, squares, }, delta)
}

///|
pub fn Axis::push(self : Axis, x : Double, n : Int32) -> Axis {
  let ratio = 1.0 / n.to_double()
  self.join(Axis::point(x), ratio, (n - 1).to_double() * ratio).0
}

///|
pub fn Axis::mean(self : Axis) -> Double {
  scale(self.high + self.low, self.shift)
}

///|
pub fn Axis::variance(self : Axis, divisor : Double) -> Double {
  scale(self.squares / divisor, 2 * self.shift)
}

///|
pub fn Axis::deviation(self : Axis, divisor : Double) -> Double {
  scale((self.squares / divisor).sqrt(), self.shift)
}

///|
pub fn Axis::score(self : Axis, value : Double, sigma : Double) -> Double {
  (scale(value, -self.shift) - self.high - self.low) / sigma
}
