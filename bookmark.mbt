///|
/// Physical dimension family used when checking a saved filter.
#derive(Eq, @json.ToJson, @json.FromJson)
pub(all) enum Family {
  Category
  Numeric
  MultiTag
}

///|
fn[T] Index::family(self : Index[T]) -> Family {
  match self {
    Labels(_, _) => Category
    Numbers(_, _) => Numeric
    Tags(_, _) => MultiTag
  }
}

///|
#derive(Eq, @json.ToJson, @json.FromJson)
priv struct SavedAxis {
  name : String
  family : Family
  filter : Filter
}

///|
/// Detached, versioned state. Contains no raw records or view projections.
#derive(Eq, @json.ToJson, @json.FromJson)
struct Bookmark {
  version : Int32
  axes : Array[SavedAxis]
}

///|
/// Capture an ordered description of all dimensions and active conditions.
pub fn[T] Cube::bookmark(self : Cube[T]) -> Bookmark {
  let axes = []
  for name, a in self.axes {
    axes.push({
      name,
      family: a.index.family(),
      filter: a.current.clone_filter(),
    })
  }
  axes.sort_by((a, b) => a.name.compare(b.name))
  { version: 1, axes, }
}

///|
/// Serialize only the query. Selected labels can themselves be sensitive.
pub fn Bookmark::encode(self : Bookmark) -> String {
  @json.ToJson::to_json(self).stringify()
}

///|
/// Reject unsupported representations and duplicate axis names.
/// Compatibility with the destination dataset is checked by restore.
pub fn Bookmark::decode(input : String) -> Bookmark raise FilterError {
  let value : Bookmark = try {
    let json = @json.parse(input[:], reject_duplicate_keys=true)
    @json.from_json(json)
  } catch {
    _ => raise InvalidBookmark
  }
  if value.version != 1 {
    raise UnsupportedVersion(value.version)
  }
  if value.axes.length() > 64 {
    raise TooManyDimensions
  }
  let seen = Map([])
  for spec in value.axes {
    if seen.contains(spec.name) {
      raise Duplicate(spec.name)
    }
    seen[spec.name] = true
  }
  value.axes.sort_by((a, b) => a.name.compare(b.name))
  value
}

///|
/// Compare two filter states. Reports axes added, removed or structurally
/// changed, including changes to the order of categorical alternatives.
pub fn Bookmark::diff(self : Bookmark, other : Bookmark) -> Array[String] {
  let left = Map([])
  let changed = []
  for axis in self.axes {
    left[axis.name] = axis
  }
  for axis in other.axes {
    if left.remove_and_get(axis.name) != Some(axis) {
      changed.push(axis.name)
    }
  }
  for key in left.keys() {
    changed.push(key)
  }
  changed.sort()
  changed
}

///|
/// Return fresh copies for selective application on a different cube.
pub fn Bookmark::edits(self : Bookmark) -> Array[(String, Filter)] {
  self.axes.map(a => (a.name, a.filter.clone_filter()))
}

///|
/// Require the exact saved schema so a missing constraint cannot silently
/// broaden the result. As with apply, no partial change is visible on error.
pub fn[T] Cube::restore(
  self : Cube[T],
  saved : Bookmark,
) -> Change raise FilterError {
  if saved.version != 1 {
    raise UnsupportedVersion(saved.version)
  }
  let seen = Map([])
  for a in saved.axes {
    guard self.axes.get(a.name) is Some(axis) && axis.index.family() == a.family else {
      raise SchemaMismatch(a.name)
    }
    seen[a.name] = true
  }
  for key in self.axes.keys() {
    if !seen.contains(key) {
      raise SchemaMismatch(key)
    }
  }
  self.apply(saved.edits())
}
