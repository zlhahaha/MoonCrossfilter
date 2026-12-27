// Subtracting the contribution of a dominant outlier can erase every
// significant bit of the remaining variance. Keep a multiset and defer
// repair until read so a batch of removals needs at most one rebuild.

///|
priv struct MomentState {
  pairs : Map[(Double, Double), Int32]
  mut cached : Moments
  mut dirty : Bool
}

///|
fn MomentState::new() -> MomentState {
  { pairs: {}, cached: Moments::empty(), dirty: false, }
}

///|
fn MomentState::change(
  self : MomentState,
  pair : (Double, Double)?,
  sign : Int32,
) -> MomentState {
  let old = self.cached
  let next = old.adjust(pair, sign)
  self.cached = next
  if old.invalid != next.invalid {
    return self
  }
  let key = pair.unwrap()
  let count = self.pairs.get_or_default(key, 0) + sign
  if count == 0 {
    self.pairs.remove(key)
  } else {
    self.pairs[key] = count
  }
  if next.n == 0 {
    self.dirty = false
  } else if sign < 0 &&
    (
      next.xx < old.xx * 1.0e-6 ||
      next.yy < old.yy * 1.0e-6 ||
      old.xx.is_inf() ||
      old.yy.is_inf() ||
      old.xy.is_nan() ||
      next.x.is_nan() ||
      next.y.is_nan()
    ) {
    self.dirty = true
  }
  self
}

///|
fn MomentState::read(self : MomentState) -> Moments {
  if self.dirty {
    let mut clean = Moments::empty()
    for pair, n in self.pairs {
      let (x, y) = pair
      let block = { ..Moments::empty(), x, y, n, }
      clean = clean.merge(block)
    }
    self.cached = { ..clean, invalid: self.cached.invalid, }
    self.dirty = false
  }
  self.cached
}
