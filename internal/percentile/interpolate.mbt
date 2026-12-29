///|
/// Type-7 interpolation on a sorted sample with indices 0 through last.
/// Check the closest grid point by division: multiplying 0.07 by 100
/// rounds just above seven. An epsilon would erase legitimate neighbors.
pub fn interpolate(last : Int32, p : Double, at : (Int32) -> Double) -> Double {
  if last == 0 {
    return at(0)
  }
  let scale = last.to_double()
  let pos = p * scale
  let knot = pos.round()
  if pos == knot || p == knot / scale {
    return at(knot.to_int())
  }
  let i = pos.floor().to_int()
  let f = pos - i.to_double()
  let left = at(i)
  let right = at(i + 1)
  if left == right {
    return left
  }
  left * (1.0 - f) + right * f
}
