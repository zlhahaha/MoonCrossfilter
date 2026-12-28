///|
/// Typed arithmetic over numeric report columns. Use Fallback for explicit
/// imputation. Otherwise a missing operand yields a missing result.
pub(all) enum Formula {
  Field(String)
  Constant(Double)
  Plus(Formula, Formula)
  Minus(Formula, Formula)
  Times(Formula, Formula)
  Ratio(Formula, Formula)
  ChangeFrom(Formula, Formula)
  Smaller(Formula, Formula)
  Larger(Formula, Formula)
  Fallback(Formula, Formula)
  Absolute(Formula)
  Root(Formula)
  Negative(Formula)
  Bound(Formula, Double, Double)
}

///|
fn finite(x : Double) -> Double? {
  if x.is_nan() || x.is_inf() {
    None
  } else {
    Some(x)
  }
}

///|
fn binary(
  left : Array[Double?],
  right : Array[Double?],
  op : (Double, Double) -> Double?,
) -> Array[Double?] {
  Array::makei(left.length(), i => {
    match (left[i], right[i]) {
      (Some(a), Some(b)) => op(a, b)
      _ => None
    }
  })
}

// Resolve field names before applying the arithmetic. Empty frames are
// validated in exactly the same way as nonempty ones.

///|
fn Frame::calculate(
  self : Frame,
  formula : Formula,
  depth : Int32,
) -> Array[Double?] raise ReportError {
  if depth > 128 {
    raise TooDeep
  }
  fn eval(term : Formula) -> Array[Double?] raise ReportError {
    self.calculate(term, depth + 1)
  }
  match formula {
    Field(name) => self.numbers(name)
    Constant(x) => {
      if finite(x) == None {
        raise InvalidValue("constant", 0)
      }
      Array::make(self.n, Some(x))
    }
    Plus(a, b) => binary(eval(a), eval(b), (x, y) => finite(x + y))
    Minus(a, b) => binary(eval(a), eval(b), (x, y) => finite(x - y))
    Times(a, b) => binary(eval(a), eval(b), (x, y) => finite(x * y))
    Smaller(a, b) => binary(eval(a), eval(b), (x, y) => Some(x.min(y)))
    Larger(a, b) => binary(eval(a), eval(b), (x, y) => Some(x.max(y)))
    Ratio(a, b) =>
      binary(eval(a), eval(b), (x, y) => {
        if y == 0.0 {
          None
        } else {
          finite(x / y)
        }
      })
    ChangeFrom(a, b) =>
      binary(eval(a), eval(b), (x, y) => {
        if y == 0.0 {
          None
        } else {
          let delta = x - y
          if delta.is_inf() {
            finite(x / y.abs() - y / y.abs())
          } else {
            finite(delta / y.abs())
          }
        }
      })
    Fallback(a, b) => {
      let left = eval(a)
      let right = eval(b)
      Array::makei(self.n, i => {
        match left[i] {
          Some(_) => left[i]
          None => right[i]
        }
      })
    }
    Absolute(a) => eval(a).map(v => v.map(x => x.abs()))
    Root(a) =>
      eval(a).map(v => {
        match v {
          Some(x) if x >= 0.0 => Some(x.sqrt())
          _ => None
        }
      })
    Negative(a) => eval(a).map(v => v.map(x => -x))
    Bound(a, lo, hi) => {
      if lo > hi || finite(lo) == None || finite(hi) == None {
        raise InvalidWindow
      }
      eval(a).map(v => v.map(x => x.max(lo).min(hi)))
    }
  }
}

///|
/// Append one calculated metric. Overflow, division by zero and negative
/// square roots are null, not NaN or infinity.
pub fn Frame::derive_metric(
  self : Frame,
  name : String,
  formula : Formula,
) -> Frame raise ReportError {
  let xs = self.calculate(formula, 0)
  self.with_field(name, Numbers(xs))
}

///|
/// Compute a sequence of dependent metrics. A column may refer to any
/// earlier result in the batch. An error leaves the input unchanged.
pub fn Frame::derive_many(
  self : Frame,
  definitions : Array[(String, Formula)],
) -> Frame raise ReportError {
  let mut current = self
  for definition in definitions {
    let (name, formula) = definition
    current = current.derive_metric(name, formula)
  }
  current
}

///|
/// Numeric binning. The labels array must contain one more item than cuts.
/// Comparison is left-inclusive. A value equal to a cut enters the next band.
pub fn Frame::band(
  self : Frame,
  source : String,
  name : String,
  cuts : Array[Double],
  labels : Array[String],
  missing~ : String,
) -> Frame raise ReportError {
  let xs = self.numbers(source)
  if labels.length() != cuts.length() + 1 {
    raise UnequalLength(name)
  }
  for i, x in cuts {
    if finite(x) == None || (i > 0 && cuts[i - 1] >= x) {
      raise InvalidValue(name, i)
    }
  }
  let result = []
  for value in xs {
    guard value is Some(x) else {
      result.push(missing)
      continue
    }
    let mut lo = 0
    let mut hi = cuts.length()
    while lo < hi {
      let mid = lo + (hi - lo) / 2
      if cuts[mid] <= x {
        lo = mid + 1
      } else {
        hi = mid
      }
    }
    result.push(labels[lo])
  }
  self.with_field(name, Labels(result))
}

///|
/// Linear rescaling over non-null values. A constant input maps to the
/// midpoint. The result preserves missing entries.
pub fn Frame::rescale(
  self : Frame,
  source : String,
  name : String,
  low~ : Double = 0.0,
  high~ : Double = 1.0,
) -> Frame raise ReportError {
  if !(low <= high) || finite(low) == None || finite(high) == None {
    raise InvalidWindow
  }
  let xs = self.numbers(source)
  let mut minimum : Double? = None
  let mut maximum : Double? = None
  for value in xs {
    if value is Some(x) {
      minimum = Some(
        match minimum {
          Some(m) => m.min(x)
          None => x
        },
      )
      maximum = Some(
        match maximum {
          Some(m) => m.max(x)
          None => x
        },
      )
    }
  }
  let out = []
  for value in xs {
    guard value is Some(x) else {
      out.push(None)
      continue
    }
    let a = minimum.unwrap()
    let b = maximum.unwrap()
    let t = if a == b {
      0.5
    } else if (b - a).is_inf() {
      (x / 2.0 - a / 2.0) / (b / 2.0 - a / 2.0)
    } else {
      (x - a) / (b - a)
    }
    out.push(finite((1.0 - t) * low + t * high))
  }
  self.with_field(name, Numbers(out))
}
