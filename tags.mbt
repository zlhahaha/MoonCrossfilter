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

// Outside the union of both lists every row behaves like an untagged row.
// If that default flips we must also inspect records without postings.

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
  let seen = Map([])
  let keys = Map([])
  for filter in [old, next] {
    for key in filter.tag_keys() {
      if keys.contains(key) {
        continue
      }
      keys[key] = true
      if self.postings.get(key) is Some(ids) {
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
