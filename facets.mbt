///|
/// One possible choice. available ignores the indexed dimension, matching
/// applies all filters, and source counts the original postings.
pub(all) struct Choice {
  label : String
  selected : Bool
  available : Int32
  matching : Int32
  source : Int32
}

///|
/// Result of searching a categorical or multi-tag dimension.
pub(all) struct Facets {
  choices : Array[Choice]
  total_labels : Int32
  available_rows : Int32
  untagged : Int32
}

///|
/// Sort choices by available count, source frequency or native label order.
pub(all) enum FacetOrder {
  Available
  Source
  Label
}

///|
fn compare_choices(
  a : Choice,
  b : Choice,
  order : FacetOrder,
  pin : Bool,
) -> Int32 {
  if pin && a.selected != b.selected {
    return if a.selected { -1 } else { 1 }
  }
  let cmp = match order {
    Available => b.available.compare(a.available)
    Source => b.source.compare(a.source)
    Label => 0
  }
  if cmp != 0 {
    cmp
  } else {
    a.label.compare(b.label)
  }
}

///|
/// Search labels with case-insensitive substring matching, pagination and
/// optional selection pinning. Keep selected values absent from the source
/// so a user can always remove a stale choice. Numeric axes use histogram.
pub fn[T] Cube::facets(
  self : Cube[T],
  name : String,
  search~ : String = "",
  offset~ : Int32 = 0,
  limit~ : Int32 = 50,
  order~ : FacetOrder = Available,
  pin~ : Bool = true,
  hide_empty~ : Bool = false,
  ignore~ : Array[String] = [],
) -> Facets raise FilterError {
  let axis = self.axis(name)
  let extra = self.skip_bits(ignore)
  let skip = extra | axis.bit
  let mut untagged = 0
  let postings = match axis.index {
    Labels(_, p) => p
    Tags(_, data) => {
      for i, tags in data.rows {
        let mask = self.masks[i]
        if tags.is_empty() && (mask & skip) == mask {
          untagged += 1
        }
      }
      data.postings
    }
    Numbers(_, _) => raise WrongKind(name)
  }
  let selected = Map([])
  for label in axis.current.tag_keys() {
    selected[label] = true
  }
  let needle = search.to_lower()
  let choices = []
  fn collect(label : String, ids : Array[Int32]) -> Unit {
    if !needle.is_empty() && !label.to_lower().contains(needle[:]) {
      return
    }
    let mut available = 0
    let mut matching = 0
    for i in ids {
      let mask = self.masks[i]
      if (mask & skip) == mask {
        available += 1
      }
      if (mask & extra) == mask {
        matching += 1
      }
    }
    let active = selected.contains(label)
    if hide_empty && available == 0 && !active {
      return
    }
    choices.push({
      label,
      selected: active,
      available,
      matching,
      source: ids.length(),
    })
  }
  for label, ids in postings {
    collect(label, ids)
  }
  for label in selected.keys() {
    if !postings.contains(label) {
      collect(label, [])
    }
  }
  choices.sort_by((a, b) => compare_choices(a, b, order, pin))
  let total_labels = choices.length()
  let start = offset.max(0).min(total_labels)
  let count = limit.max(0).min(total_labels - start)
  let page = Array::makei(count, i => choices[start + i])
  {
    choices: page,
    total_labels,
    available_rows: self.count_ignoring(skip),
    untagged,
  }
}

///|
/// Toggle one label in a set filter. The last removal resets the dimension
/// unless clear_empty=false. Duplicate inputs are normalized.
pub fn[T] Cube::toggle_filter(
  self : Cube[T],
  name : String,
  label : String,
  clear_empty~ : Bool = true,
) -> Filter raise FilterError {
  let axis = self.axis(name)
  if axis.index is Numbers(_, _) {
    raise WrongKind(name)
  }
  let seen = Map([])
  let out = []
  for x in axis.current.tag_keys() {
    if x != label && !seen.contains(x) {
      out.push(x)
    }
    seen[x] = true
  }
  if !seen.contains(label) {
    out.push(label)
  }
  if clear_empty && out.is_empty() {
    return Any
  }
  match axis.current {
    AllOf(_) => AllOf(out)
    NoneOf(_) => NoneOf(out)
    _ => OneOf(out)
  }
}

///|
/// Numeric order with missing values first, last or omitted.
pub(all) enum NullOrder {
  First
  Last
  Omit
}

///|
/// One row returned by ordered paging. Source position breaks equal-value ties.
pub(all) struct Hit[T] {
  index : Int32
  value : Double?
  row : T
}

///|
/// Use an existing numeric index for ordered pagination. Ties use ascending
/// source position, even when the value order is descending.
pub fn[T] Cube::ordered(
  self : Cube[T],
  name : String,
  offset : Int32,
  limit : Int32,
  descending~ : Bool = false,
  nulls~ : NullOrder = Last,
  ignore~ : Array[String] = [],
) -> Array[Hit[T]] raise FilterError {
  let a = self.axis(name)
  guard a.index is Numbers(_, data) else { raise WrongKind(name) }
  let bits = self.skip_bits(ignore)
  let out = []
  if limit <= 0 {
    return out
  }
  let mut remaining = offset
  fn emit(i : Int32, x : Double?) -> Bool {
    let mask = self.masks[i]
    if (mask & bits) != mask {
      return false
    }
    if remaining > 0 {
      remaining -= 1
      return false
    }
    out.push({ index: i, value: x, row: self.rows[i], })
    out.length() == limit
  }
  fn missing() -> Bool {
    for i in data.missing {
      if emit(i, None) {
        return true
      }
    }
    false
  }
  if nulls is First && missing() {
    return out
  }
  let rows = data.sorted
  if descending {
    let mut end = rows.length()
    while end > 0 {
      let x = rows[end - 1].0
      let mut start = end - 1
      while start > 0 && rows[start - 1].0 == x {
        start -= 1
      }
      for i in start..<end {
        if emit(rows[i].1, Some(x)) {
          return out
        }
      }
      end = start
    }
  } else {
    for pair in rows {
      if emit(pair.1, Some(pair.0)) {
        return out
      }
    }
  }
  if nulls is Last {
    let _ = missing()
  }
  out
}
