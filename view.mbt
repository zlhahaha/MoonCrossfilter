///|
/// Live grouped statistics. Read immutable results with bins or get.
struct View[T] {
  skip : UInt64
  project : (T) -> String
  measure : (T) -> Int64
  feeds : Array[Feed]
  cells : Array[(Acc, Int64, String)]
  groups : Map[String, Acc]
}

///|
fn[T] View::add(self : View[T], row : T, mask : UInt64) -> Unit {
  let key = (self.project)(row)
  self.touch(key)
  let a = self.groups.get_or_init(key, Acc::empty)
  let x = (self.measure)(row)
  self.cells.push((a, x, key))
  if (mask & self.skip) == mask {
    a.adjust(x, 1)
  }
}

// Only change the accumulator when visibility actually flipped.

///|
fn[T] View::transition(
  self : View[T],
  i : Int32,
  old : UInt64,
  now : UInt64,
) -> Unit {
  let was = (old & self.skip) == old
  let visible = (now & self.skip) == now
  if was != visible {
    let (a, x, key) = self.cells[i]
    self.touch(key)
    a.adjust(x, if visible { 1 } else { -1 })
  }
}

///|
/// Register a live view. Its group key need not be an indexed dimension.
/// By default each row contributes one. Use ignore to keep alternatives visible.
pub fn[T] Cube::group(
  self : Cube[T],
  key : (T) -> String,
  measure~ : (T) -> Int64 = _ => 1L,
  ignore~ : Array[String] = [],
) -> View[T] raise FilterError {
  let v = {
    skip: self.skip_bits(ignore),
    project: key,
    measure,
    feeds: [],
    cells: [],
    groups: {},
  }
  for i, row in self.rows {
    v.add(row, self.masks[i])
  }
  self.views.push(v)
  v
}

///|
/// Group lookup. An existing but filtered-out key has count zero.
pub fn[T] View::get(self : View[T], key : String) -> Bin? {
  self.groups.get(key).map(a => a.snapshot(key))
}

///|
/// Groups sorted by key, including zero-count bins by default.
pub fn[T] View::bins(
  self : View[T],
  include_empty~ : Bool = true,
) -> Array[Bin] {
  let out = []
  for key, a in self.groups {
    if include_empty || a.count > 0 {
      out.push(a.snapshot(key))
    }
  }
  out.sort_by((a, b) => a.key.compare(b.key))
  out
}
