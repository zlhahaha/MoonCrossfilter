///|
/// Live grouped statistics. Read immutable results with bins or get.
/// T is a phantom type tying the handle to its source row type. Storing
/// the projection here would keep its captures alive after detachment.
#warnings("-unused_type_variable")
struct View[T] {
  feeds : Array[Feed]
  mut groups : Map[String, Acc]
}

///|
/// Only the cube owns maintenance state. A frozen chart retains its
/// aggregates and outstanding feeds, never row slots or projection closures.
priv struct Binding[T] {
  output : View[T]
  skip : UInt64
  project : (T) -> String
  measure : (T) -> Int64
  cells : Array[Contribution]
  shared : Map[(String, Int64), Contribution]
  pending : Array[Contribution]
}

///|
fn[T] Binding::add(self : Binding[T], row : T, mask : UInt64) -> Unit {
  let key = (self.project)(row)
  self.output.touch(key)
  let a = self.output.groups.get_or_init(key, Acc::empty)
  let x = (self.measure)(row)
  // Bound the interning table for high-cardinality measures such as IDs.
  let cell = match self.shared.get((key, x)) {
    Some(existing) => existing
    None => {
      let fresh = { acc: a, key, value: x, net: 0, queued: false, }
      if self.shared.length() < 4096 {
        self.shared[(key, x)] = fresh
      }
      fresh
    }
  }
  self.cells.push(cell)
  if (mask & self.skip) == mask {
    a.adjust(x, 1)
  }
}

// Only change the accumulator when visibility actually flipped.

///|
fn[T] Binding::transition(
  self : Binding[T],
  i : Int32,
  old : UInt64,
  now : UInt64,
) -> Unit {
  let was = (old & self.skip) == old
  let visible = (now & self.skip) == now
  if was != visible {
    let cell = self.cells[i]
    self.output.touch(cell.key)
    cell.acc.adjust(cell.value, if visible { 1 } else { -1 })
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
  let v : Binding[T] = {
    output: { feeds: [], groups: {}, },
    skip: self.skip_bits(ignore),
    project: key,
    measure,
    cells: Array(capacity=self.size()),
    shared: {},
    pending: [],
  }
  for i, row in self.rows {
    v.add(row, self.masks[i])
  }
  self.views.push(v)
  v.output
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
