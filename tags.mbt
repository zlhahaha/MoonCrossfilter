///|
priv struct TagIndex {
  rows : Array[Map[String, Bool]]
  postings : Map[String, Array[Int32]]
}

///|
/// Index zero or more tags per record. Repeated tags count once.
pub fn[T] Cube::tags(
  self : Cube[T],
  name : String,
  key : (T) -> Array[String],
) -> Unit raise FilterError {
  self.register(name, Tags(key, { rows: [], postings: {}, }))
}

///|
fn TagIndex::insert(self : TagIndex, id : Int32, tags : Array[String]) -> Unit {
  let seen = Map([])
  for key in tags {
    if !seen.contains(key) {
      seen[key] = true
      self.postings.get_or_init(key, () => []).push(id)
    }
  }
  self.rows.push(seen)
}

///|
fn Filter::clone_filter(self : Filter) -> Filter {
  match self {
    Windows(xs) => Windows(xs.copy())
    OneOf(xs) => OneOf(xs.copy())
    AllOf(xs) => AllOf(xs.copy())
    NoneOf(xs) => NoneOf(xs.copy())
    _ => self
  }
}

///|
fn tag_predicate(filter : Filter) -> (Map[String, Bool]) -> Bool {
  match filter {
    OneOf(keys) => tags => keys.any(k => tags.contains(k))
    AllOf(keys) => tags => keys.every(k => tags.contains(k))
    NoneOf(keys) => tags => !keys.any(k => tags.contains(k))
    _ => _ => true
  }
}

///|
fn Filter::tag_keys(self : Filter) -> Array[String] {
  match self {
    OneOf(keys) | AllOf(keys) | NoneOf(keys) => keys
    _ => []
  }
}

///|
/// Every match of a nonempty conjunction is in its shortest posting.
/// A missing required key makes this side of the transition empty.
fn TagIndex::candidates(self : TagIndex, filter : Filter) -> Array[String] {
  guard filter is AllOf(keys) && !keys.is_empty() else {
    return filter.tag_keys()
  }
  let mut best = keys[0]
  let mut size = self.rows.length()
  for key in keys {
    guard self.postings.get(key) is Some(ids) else { return [] }
    if ids.length() < size {
      best = key
      size = ids.length()
    }
  }
  [best]
}

///|
/// Shared keys of two unions cannot cause a transition: rows with those
/// keys pass both filters. For two negated unions they fail both instead.
fn TagIndex::candidate_lists(
  self : TagIndex,
  old : Filter,
  next : Filter,
) -> Array[Array[Int32]] {
  let keys = Map([])
  for key in self.candidates(old) {
    keys[key] = 1
  }
  let subtract = match (old, next) {
    (OneOf(_), OneOf(_)) | (NoneOf(_), NoneOf(_)) => true
    _ => false
  }
  for key in self.candidates(next) {
    keys[key] = keys.get_or_default(key, 0) | 2
  }
  let lists = []
  for key, sides in keys {
    if (!subtract || sides != 3) && self.postings.get(key) is Some(ids) {
      lists.push(ids)
    }
  }
  lists
}

///|
fn TagIndex::changes(
  self : TagIndex,
  old : Filter,
  next : Filter,
  visit : (Int32) -> Unit,
) -> Unit {
  let before = tag_predicate(old)
  let after = tag_predicate(next)
  fn check_row(id : Int32) -> Unit {
    let tags = self.rows[id]
    if before(tags) != after(tags) {
      visit(id)
    }
  }
  if before({}) != after({}) {
    for i in 0..<self.rows.length() {
      check_row(i)
    }
    return
  }
  let lists = self.candidate_lists(old, next)
  match lists {
    [] => ()
    [one] =>
      for id in one {
        check_row(id)
      }
    [left, right] => {
      // Insertion order is source order. Merge overlapping postings
      // directly so the common two-key edit needs no per-row hash set.
      let mut j = 0
      for id in left {
        while j < right.length() && right[j] < id {
          check_row(right[j])
          j += 1
        }
        if j < right.length() && right[j] == id {
          j += 1
        }
        check_row(id)
      }
      while j < right.length() {
        check_row(right[j])
        j += 1
      }
    }
    _ => {
      let seen = Map([])
      for ids in lists {
        for id in ids {
          if !seen.contains(id) {
            seen[id] = true
            check_row(id)
          }
        }
      }
    }
  }
}
