///|
/// Immutable snapshot of one group. The caller must keep sums within Int64.
#derive(Eq)
pub(all) struct Bin {
  key : String
  count : Int32
  sum : Int64
  min : Int64?
  max : Int64?
}

///|
/// Empty groups have no mean.
pub fn Bin::mean(self : Bin) -> Double? {
  if self.count == 0 {
    None
  } else {
    Some(self.sum.to_double() / self.count.to_double())
  }
}

///|
priv struct Acc {
  mut count : Int32
  mut sum : Int64
  weights : @sorted_map.SortedMap[Int64, Int32]
}

///|
fn Acc::empty() -> Acc {
  { count: 0, sum: 0L, weights: @sorted_map.SortedMap([]), }
}

// Retain multiplicities so retracting a duplicate extreme is safe.

///|
fn Acc::adjust(self : Acc, value : Int64, sign : Int32) -> Unit {
  self.count += sign
  self.sum += value * sign.to_int64()
  let n = self.weights.get_or_default(value, 0) + sign
  if n == 0 {
    self.weights.remove(value)
  } else {
    self.weights[value] = n
  }
}

///|
fn Acc::snapshot(self : Acc, key : String) -> Bin {
  {
    key,
    count: self.count,
    sum: self.sum,
    min: self.weights.first().map(p => p.0),
    max: self.weights.last().map(p => p.0),
  }
}
