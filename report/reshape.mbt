///|
/// Fold numeric columns into a label/value pair, repeating selected
/// dimension labels for each metric. Row-major order is deterministic.
pub fn Frame::longer(
  self : Frame,
  by : Array[String],
  metrics : Array[String],
  key~ : String = "metric",
  value~ : String = "value",
  skip_missing~ : Bool = false,
) -> Frame raise ReportError {
  if metrics.is_empty() {
    raise MissingKey
  }
  let dims = self.dimensions(by)
  let seen = Map([])
  let source = []
  for name in metrics {
    if seen.contains(name) {
      raise DuplicateField(name)
    }
    seen[name] = true
    source.push(self.numbers(name))
  }
  let repeated : Array[Array[String]] = Array::makei(by.length(), _ => [])
  let keys = []
  let values = []
  for row in 0..<self.n {
    for i, xs in source {
      if skip_missing && xs[row] == None {
        continue
      }
      for j, labels in dims {
        repeated[j].push(labels[row])
      }
      keys.push(metrics[i])
      values.push(xs[row])
    }
  }
  let columns : Array[(String, Field)] = []
  for j, name in by {
    columns.push((name, Labels(repeated[j])))
  }
  columns.push((key, Labels(keys)))
  columns.push((value, Numbers(values)))
  Frame::new(columns)
}

///|
/// Spread a label into numeric columns. A repeated coordinate is rejected
/// even if its first observation was missing. Aggregate duplicates first.
/// Supply a domain to fix column order and restrict the output vocabulary.
pub fn Frame::wider(
  self : Frame,
  by : Array[String],
  key : String,
  value : String,
  domain? : Array[String],
  max_cells~ : Int32 = 1000000,
) -> Frame raise ReportError {
  let groups = self.partitions(by)
  let keys = self.labels(key)
  let values = self.numbers(value)
  let names = []
  let positions = Map([])
  match domain {
    Some(labels) =>
      for label in labels {
        if positions.contains(label) {
          raise DuplicateField(label)
        }
        positions[label] = names.length()
        names.push(label)
      }
    None =>
      for label in keys {
        if !positions.contains(label) {
          positions[label] = names.length()
          names.push(label)
        }
      }
  }
  let width = names.length() + by.length()
  if max_cells < 0 ||
    width.to_int64() * groups.length().to_int64() > max_cells.to_int64() {
    raise InvalidWindow
  }
  let columns : Array[(String, Field)] = []
  for name in by {
    if positions.contains(name) {
      raise DuplicateField(name)
    }
    let labels = self.labels(name)
    columns.push((name, Labels(groups.map(ids => labels[ids[0]]))))
  }
  let data : Array[Array[Double?]] = Array::makei(names.length(), _ => {
    Array::make(groups.length(), None)
  })
  for i, ids in groups {
    let seen = Map([])
    for row in ids {
      guard positions.get(keys[row]) is Some(j) else { continue }
      if seen.contains(j) {
        raise DuplicateJoinKey(row)
      }
      seen[j] = true
      data[j][i] = values[row]
    }
  }
  for i, name in names {
    columns.push((name, Numbers(data[i])))
  }
  Frame::new(columns)
}

///|
/// Stack frames by column name, accepting different column orders.
/// Reject type mismatches and extra columns. No cells are coerced.
pub fn Frame::stack(self : Frame, other : Frame) -> Frame raise ReportError {
  for name in other.names {
    if !self.fields.contains(name) {
      raise MissingField(name)
    }
  }
  let columns : Array[(String, Field)] = []
  for name in self.names {
    match (self.fields[name], other.lookup(name)) {
      (Labels(a), Labels(b)) => {
        let joined = a.copy()
        joined.append(b)
        columns.push((name, Labels(joined)))
      }
      (Numbers(a), Numbers(b)) => {
        let joined = a.copy()
        joined.append(b)
        columns.push((name, Numbers(joined)))
      }
      _ => raise WrongField(name)
    }
  }
  let frame = Frame::new(columns)
  { ..frame, n: self.n + other.n, }
}
