///|
/// Post-aggregation operations. Rows counts all input rows. Observations
/// counts only valid measurements. Other computations skip missing values.
pub(all) enum Summary {
  Rows
  Observations(String)
  Missing(String)
  DistinctLabels(String)
  Total(String)
  Average(String)
  Smallest(String)
  Largest(String)
  Quantile(String, Double)
  Variance(String, Bool)
  WeightedMean(String, String)
  Correlation(String, String)
}

///|
priv enum Prepared {
  Size
  Unique(Array[String])
  Single(Array[Double?], Summary)
  Paired(Array[Double?], Array[Double?], Summary)
}

///|
fn Frame::prepare(self : Frame, op : Summary) -> Prepared raise ReportError {
  match op {
    Rows => Size
    DistinctLabels(name) => Unique(self.labels(name))
    WeightedMean(a, b) | Correlation(a, b) =>
      Paired(self.numbers(a), self.numbers(b), op)
    Quantile(name, p) => {
      if !(p >= 0.0 && p <= 1.0) {
        raise InvalidProbability
      }
      Single(self.numbers(name), op)
    }
    Observations(name)
    | Missing(name)
    | Total(name)
    | Average(name)
    | Smallest(name)
    | Largest(name)
    | Variance(name, _) => Single(self.numbers(name), op)
  }
}

///|
fn percentile(values : Array[Double], p : Double) -> Double? {
  if values.is_empty() {
    return None
  }
  values.sort()
  let pos = p * (values.length() - 1).to_double()
  let first = pos.floor().to_int()
  let fraction = pos - first.to_double()
  if fraction == 0.0 {
    return Some(values[first])
  }
  finite(values[first] * (1.0 - fraction) + values[first + 1] * fraction)
}

///|
fn summarize_single(
  ids : Array[Int32],
  xs : Array[Double?],
  op : Summary,
) -> Double? {
  if op is Quantile(_, p) {
    let values = []
    for i in ids {
      if xs[i] is Some(x) {
        values.push(x)
      }
    }
    return percentile(values, p)
  }
  let acc = Running::new()
  let mut smallest : Double? = None
  let mut largest : Double? = None
  let mut avg = 0.0
  let mut m2 = 0.0
  for i in ids {
    guard xs[i] is Some(x) else { continue }
    acc.adjust(Some(x), true)
    match op {
      Smallest(_) =>
        smallest = Some(
          match smallest {
            None => x
            Some(a) => a.min(x)
          },
        )
      Largest(_) =>
        largest = Some(
          match largest {
            None => x
            Some(a) => a.max(x)
          },
        )
      Variance(_, _) => {
        let delta = x - avg
        avg += delta / acc.count.to_double()
        m2 += delta * (x - avg)
      }
      _ => ()
    }
  }
  match op {
    Observations(_) => Some(acc.count.to_double())
    Missing(_) => Some((ids.length() - acc.count).to_double())
    Smallest(_) => smallest
    Largest(_) => largest
    Variance(_, sample) => {
      let n = acc.count - (if sample { 1 } else { 0 })
      if n <= 0 {
        None
      } else {
        finite(m2 / n.to_double())
      }
    }
    Average(_) =>
      if acc.count == 0 {
        None
      } else {
        finite(acc.total() / acc.count.to_double())
      }
    _ => if acc.count == 0 { None } else { finite(acc.total()) }
  }
}

///|
fn summarize_pair(
  ids : Array[Int32],
  xs : Array[Double?],
  ys : Array[Double?],
  op : Summary,
) -> Double? {
  if op is WeightedMean(_, _) {
    let numerator = Running::new()
    let denominator = Running::new()
    for i in ids {
      if xs[i] is Some(x) && ys[i] is Some(weight) {
        if weight < 0.0 {
          return None
        }
        numerator.adjust(Some(x * weight), true)
        denominator.adjust(Some(weight), true)
      }
    }
    if denominator.total() == 0.0 || finite(denominator.total()) == None {
      return None
    }
    return finite(numerator.total() / denominator.total())
  }
  let mut moments = @cf.Moments::empty()
  for i in ids {
    if xs[i] is Some(x) && ys[i] is Some(y) {
      moments = moments.push(x, y)
    }
  }
  match moments.correlation() {
    Some(r) => finite(r)
    None => None
  }
}

///|
fn Prepared::run(self : Prepared, ids : Array[Int32]) -> Double? {
  match self {
    Size => Some(ids.length().to_double())
    Unique(xs) => {
      let labels = Map([])
      for i in ids {
        labels[xs[i]] = true
      }
      Some(labels.length().to_double())
    }
    Single(xs, op) => summarize_single(ids, xs, op)
    Paired(xs, ys, op) => summarize_pair(ids, xs, ys, op)
  }
}

///|
/// Collapse a report to one row per label tuple in first appearance order.
/// An empty grouping list computes a grand total, including for empty input.
/// Negative weights yield None for the affected weighted mean.
pub fn Frame::summarize(
  self : Frame,
  by : Array[String],
  metrics : Array[(String, Summary)],
) -> Frame raise ReportError {
  if by.is_empty() && metrics.is_empty() {
    raise MissingKey
  }
  let groups = self.partitions(by)
  if by.is_empty() && groups.is_empty() {
    groups.push([])
  }
  let columns : Array[(String, Field)] = []
  for name in by {
    let labels = self.labels(name)
    columns.push((name, Labels(groups.map(ids => labels[ids[0]]))))
  }
  for metric in metrics {
    let (name, op) = metric
    let prepared = self.prepare(op)
    columns.push((name, Numbers(groups.map(ids => prepared.run(ids)))))
  }
  Frame::new(columns)
}
