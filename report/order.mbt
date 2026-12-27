///|
/// A sort criterion. Missing placement is independent of direction.
pub(all) struct Sort {
  field : String
  descending : Bool
  nulls_first : Bool
}

///|
/// Ascending by default with nulls last.
pub fn sort_key(
  field : String,
  descending~ : Bool = false,
  nulls_first~ : Bool = false,
) -> Sort {
  { field, descending, nulls_first, }
}

///|
priv struct Criterion {
  field : Field
  desc : Bool
  first : Bool
}

///|
fn Criterion::compare_rows(self : Criterion, a : Int32, b : Int32) -> Int32 {
  let cmp = match self.field {
    Labels(xs) => xs[a].compare(xs[b])
    Numbers(xs) =>
      match (xs[a], xs[b]) {
        (None, None) => 0
        (None, Some(_)) => return if self.first { -1 } else { 1 }
        (Some(_), None) => return if self.first { 1 } else { -1 }
        (Some(x), Some(y)) => x.compare(y)
      }
  }
  if self.desc {
    -cmp
  } else {
    cmp
  }
}

///|
fn Frame::criteria(
  self : Frame,
  order : Array[Sort],
) -> Array[Criterion] raise ReportError {
  let out = []
  for spec in order {
    out.push({
      field: self.lookup(spec.field),
      desc: spec.descending,
      first: spec.nulls_first,
    })
  }
  out
}

///|
fn compare_rows(keys : Array[Criterion], a : Int32, b : Int32) -> Int32 {
  for key in keys {
    let cmp = key.compare_rows(a, b)
    if cmp != 0 {
      return cmp
    }
  }
  0
}

///|
fn order_indices(ids : Array[Int32], keys : Array[Criterion]) -> Unit {
  if keys.is_empty() {
    return
  }
  ids.sort_by((a, b) => {
    let cmp = compare_rows(keys, a, b)
    if cmp == 0 {
      a.compare(b)
    } else {
      cmp
    }
  })
}

///|
/// Stable multi-column sort. Labels follow native String comparison.
pub fn Frame::ordered(
  self : Frame,
  order : Array[Sort],
) -> Frame raise ReportError {
  let criteria = self.criteria(order)
  let ids = Array::makei(self.n, i => i)
  order_indices(ids, criteria)
  self.take(ids)
}

// Intern composite keys incrementally instead of concatenating labels.
// Reuse the same interner across join inputs. Node zero is the root.

///|
priv struct Dictionary {
  children : Array[Map[String, Int32]]
}

///|
fn Dictionary::new() -> Dictionary {
  { children: [Map([])], }
}

///|
fn Dictionary::intern(
  self : Dictionary,
  keys : Array[Array[String]],
  row : Int32,
) -> Int32 {
  let mut node = 0
  for values in keys {
    let label = values[row]
    let branches = self.children[node]
    match branches.get(label) {
      Some(next) => node = next
      None => {
        let next = self.children.length()
        self.children.push(Map([]))
        branches[label] = next
        node = next
      }
    }
  }
  node
}

///|
fn Frame::dimensions(
  self : Frame,
  by : Array[String],
) -> Array[Array[String]] raise ReportError {
  let seen = Map([])
  let out = []
  for name in by {
    if seen.contains(name) {
      raise DuplicateField(name)
    }
    seen[name] = true
    out.push(self.labels(name))
  }
  out
}

///|
fn Frame::partitions(
  self : Frame,
  by : Array[String],
) -> Array[Array[Int32]] raise ReportError {
  if by.is_empty() {
    return if self.n == 0 { [] } else { [Array::makei(self.n, i => i)] }
  }
  let keys = self.dimensions(by)
  let dictionary = Dictionary::new()
  let groups = Map([])
  let result = []
  for i in 0..<self.n {
    let code = dictionary.intern(keys, i)
    let members = groups.get_or_init(code, () => {
      let ids = []
      result.push(ids)
      ids
    })
    members.push(i)
  }
  result
}

///|
/// Group-local top k. Partitions follow first appearance. The final tie
/// group is included in full only when include_ties is set.
pub fn Frame::top_each(
  self : Frame,
  by : Array[String],
  order : Array[Sort],
  k : Int32,
  include_ties~ : Bool = false,
) -> Frame raise ReportError {
  let keys = self.criteria(order)
  let parts = self.partitions(by)
  let keep = []
  if k <= 0 {
    return self.take(keep)
  }
  for ids in parts {
    order_indices(ids, keys)
    for pos, id in ids {
      if pos >= k && (!include_ties || compare_rows(keys, ids[k - 1], id) != 0) {
        break
      }
      keep.push(id)
    }
  }
  self.take(keep)
}

///|
/// Keep one row per distinct tuple of labels. By default the earliest
/// source row wins, or use order to retain the preferred observation.
pub fn Frame::unique(
  self : Frame,
  by : Array[String],
  order~ : Array[Sort] = [],
) -> Frame raise ReportError {
  if by.is_empty() {
    raise MissingKey
  }
  self.top_each(by, order, 1)
}

///|
/// Attach numeric benchmark columns from a lookup frame. The right key
/// must be unique. Unmatched left rows receive missing numeric values.
pub fn Frame::lookup_metrics(
  self : Frame,
  other : Frame,
  by : Array[String],
  fields : Array[(String, String)],
) -> Frame raise ReportError {
  if by.is_empty() {
    raise MissingKey
  }
  let left = self.dimensions(by)
  let right = other.dimensions(by)
  let dictionary = Dictionary::new()
  let positions = Map([])
  for j in 0..<other.n {
    let code = dictionary.intern(right, j)
    if positions.contains(code) {
      raise DuplicateJoinKey(j)
    }
    positions[code] = j
  }
  let indices = Array::makei(self.n, i => {
    positions.get(dictionary.intern(left, i))
  })
  let mut frame = self
  for pair in fields {
    let (source, name) = pair
    let xs = other.numbers(source)
    let values = indices.map(index => {
      match index {
        None => None
        Some(i) => xs[i]
      }
    })
    frame = frame.with_field(name, Numbers(values))
  }
  frame
}
