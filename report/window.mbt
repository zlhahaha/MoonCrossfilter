///|
/// Calculations within a sorted partition. Offsets and window widths are
/// in rows. Numeric reductions skip nulls. Rank compares all sort fields.
pub(all) enum Analytic {
  RowNumber
  Rank
  DenseRank
  PercentRank
  CumulativeFraction
  Lag(String, Int32)
  Lead(String, Int32)
  RunningTotal(String)
  MovingMean(String, Int32, Int32)
  MovingTotal(String, Int32, Int32)
  MovingCount(String, Int32)
  Proportion(String)
  StandardScore(String)
  ForwardFill(String)
  BackwardFill(String)
  Interpolate(String)
}

///|
/// A reusable partition and ordering over an immutable frame. Several
/// metrics can share the same sort without reordering the output table.
struct WindowPlan {
  frame : Frame
  groups : Array[Array[Int32]]
  keys : Array[Criterion]
}

///|
/// Partition by label fields and sort each partition stably.
pub fn Frame::window(
  self : Frame,
  by : Array[String],
  order : Array[Sort],
) -> WindowPlan raise ReportError {
  let groups = self.partitions(by)
  let keys = self.criteria(order)
  for ids in groups {
    order_indices(ids, keys)
  }
  { frame: self, groups, keys, }
}

///|
fn WindowPlan::rank_values(
  self : WindowPlan,
  ids : Array[Int32],
  op : Analytic,
  out : Array[Double?],
) -> Unit {
  let mut start = 0
  let mut dense = 0
  let n = ids.length()
  while start < n {
    let mut end = start + 1
    while end < n && compare_rows(self.keys, ids[start], ids[end]) == 0 {
      end += 1
    }
    dense += 1
    for j in start..<end {
      let value = match op {
        RowNumber => (j + 1).to_double()
        Rank => (start + 1).to_double()
        DenseRank => dense.to_double()
        PercentRank =>
          if n == 1 {
            0.0
          } else {
            start.to_double() / (n - 1).to_double()
          }
        _ => end.to_double() / n.to_double()
      }
      out[ids[j]] = Some(value)
    }
    start = end
  }
}

///|
fn offset_values(
  ids : Array[Int32],
  xs : Array[Double?],
  out : Array[Double?],
  distance : Int32,
  ahead : Bool,
) -> Unit {
  if distance >= ids.length() {
    return
  }
  let bound = ids.length() - distance
  for i in 0..<bound {
    let left = ids[i]
    let right = ids[i + distance]
    if ahead {
      out[left] = xs[right]
    } else {
      out[right] = xs[left]
    }
  }
}

// Compensated summation also accepts negative contributions for sliding
// windows. Clear both terms when the last non-null observation leaves.

///|
priv struct Running {
  mut sum : Double
  mut scale : Double
  mut residual : Double
  mut count : Int32
}

///|
fn Running::new() -> Running {
  { sum: 0.0, scale: 1.0, residual: 0.0, count: 0, }
}

///|
fn Running::adjust(self : Running, x : Double?, add : Bool) -> Unit {
  guard x is Some(value) else { return }
  self.count += if add { 1 } else { -1 }
  if self.count == 0 {
    self.scale = 1.0
    self.sum = 0.0
    self.residual = 0.0
    return
  }
  let signed = if add { value } else { -value }
  // Scale by a power of two only on overflow. The maximum number of
  // finite operands is bounded by Int32. Keeping a finite internal sum
  // lets later windows recover when the large terms have been removed.
  if self.scale == 1.0 && (self.sum + signed).is_inf() && !signed.is_inf() {
    self.scale = 4294967296.0
    self.sum /= self.scale
    self.residual /= self.scale
  }
  let term = signed / self.scale
  let combined = self.sum + term
  if self.sum.abs() >= term.abs() {
    self.residual += self.sum - combined + term
  } else {
    self.residual += term - combined + self.sum
  }
  self.sum = combined
}

///|
fn Running::total(self : Running) -> Double {
  (self.sum + self.residual) * self.scale
}

///|
fn Running::mean(self : Running) -> Double {
  (self.sum + self.residual) / self.count.to_double() * self.scale
}

///|
fn sliding_values(
  ids : Array[Int32],
  xs : Array[Double?],
  out : Array[Double?],
  width : Int32,
  minimum : Int32,
  op : Analytic,
) -> Unit {
  let running = Running::new()
  for i, id in ids {
    if i >= width {
      running.adjust(xs[ids[i - width]], false)
    }
    running.adjust(xs[id], true)
    if op is MovingCount(_, _) {
      out[id] = Some(running.count.to_double())
    } else if running.count >= minimum {
      let value = if op is MovingMean(_, _, _) {
        running.mean()
      } else {
        running.total()
      }
      out[id] = finite(value)
    }
  }
}

///|
fn partition_share(
  ids : Array[Int32],
  xs : Array[Double?],
  out : Array[Double?],
) -> Unit {
  let running = Running::new()
  for i in ids {
    running.adjust(xs[i], true)
  }
  let denominator = running.sum + running.residual
  if denominator == 0.0 || finite(denominator) == None {
    return
  }
  for i in ids {
    if xs[i] is Some(x) {
      out[i] = finite(x / running.scale / denominator)
    }
  }
}

///|
fn standardize(
  ids : Array[Int32],
  xs : Array[Double?],
  out : Array[Double?],
) -> Unit {
  let mut n = 0
  let mut mean = 0.0
  let mut m2 = 0.0
  for id in ids {
    if xs[id] is Some(x) {
      n += 1
      let delta = x - mean
      mean += delta / n.to_double()
      m2 += delta * (x - mean)
    }
  }
  if n < 2 || m2 <= 0.0 || finite(m2) == None {
    return
  }
  let sigma = (m2 / n.to_double()).sqrt()
  for id in ids {
    if xs[id] is Some(x) {
      out[id] = finite((x - mean) / sigma)
    }
  }
}

// Linear interpolation uses row positions and never extrapolates endpoints.
// Forward and backward fills respect partition boundaries.

///|
fn fill_gaps(
  ids : Array[Int32],
  xs : Array[Double?],
  out : Array[Double?],
  op : Analytic,
) -> Unit {
  let mut last = None
  let mut last_pos = -1
  for i in 0..<ids.length() {
    let id = if op is BackwardFill(_) {
      ids[ids.length() - 1 - i]
    } else {
      ids[i]
    }
    match xs[id] {
      Some(value) => {
        if op is Interpolate(_) && last is Some(start) {
          let width = (i - last_pos).to_double()
          for j in (last_pos + 1)..<i {
            let fraction = (j - last_pos).to_double() / width
            out[ids[j]] = finite(start * (1.0 - fraction) + value * fraction)
          }
        }
        last_pos = i
        last = Some(value)
        out[id] = Some(value)
      }
      None => if !(op is Interpolate(_)) { out[id] = last }
    }
  }
}

///|
fn WindowPlan::evaluate(
  self : WindowPlan,
  op : Analytic,
) -> Array[Double?] raise ReportError {
  let out = Array::make(self.frame.n, None)
  match op {
    RowNumber | Rank | DenseRank | PercentRank | CumulativeFraction =>
      for ids in self.groups {
        self.rank_values(ids, op, out)
      }
    Lag(name, n) | Lead(name, n) => {
      if n < 0 {
        raise InvalidWindow
      }
      let xs = self.frame.numbers(name)
      for ids in self.groups {
        offset_values(ids, xs, out, n, op is Lead(_, _))
      }
    }
    MovingMean(name, w, m) | MovingTotal(name, w, m) => {
      if w <= 0 || m <= 0 || m > w {
        raise InvalidWindow
      }
      let xs = self.frame.numbers(name)
      for ids in self.groups {
        sliding_values(ids, xs, out, w, m, op)
      }
    }
    MovingCount(name, w) => {
      if w <= 0 {
        raise InvalidWindow
      }
      let xs = self.frame.numbers(name)
      for ids in self.groups {
        sliding_values(ids, xs, out, w, 0, op)
      }
    }
    RunningTotal(name) => {
      let xs = self.frame.numbers(name)
      for ids in self.groups {
        sliding_values(ids, xs, out, ids.length(), 1, op)
      }
    }
    Proportion(name) | StandardScore(name) => {
      let xs = self.frame.numbers(name)
      for ids in self.groups {
        if op is Proportion(_) {
          partition_share(ids, xs, out)
        } else {
          standardize(ids, xs, out)
        }
      }
    }
    ForwardFill(name) | BackwardFill(name) | Interpolate(name) => {
      let xs = self.frame.numbers(name)
      for ids in self.groups {
        fill_gaps(ids, xs, out, op)
      }
    }
  }
  out
}

///|
/// Append several analytics calculated from the original frame. Each result
/// is written to its input row, even when the window order is different.
pub fn WindowPlan::compute(
  self : WindowPlan,
  columns : Array[(String, Analytic)],
) -> Frame raise ReportError {
  let mut result = self.frame
  for item in columns {
    let (name, op) = item
    result = result.with_field(name, Numbers(self.evaluate(op)))
  }
  result
}
