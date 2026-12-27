///|
/// In-memory dataset. Use immutable records and pure projections.
struct Cube[T] {
  rows : Array[T]
  masks : Array[UInt64]
  axes : Map[String, Axis[T]]
  listeners : Array[Listener[T]]
  views : Array[View[T]]
  mut selected : Int32
}

///|
/// Copy the row array; records themselves are shared.
pub fn[T] Cube::new(rows : Array[T]) -> Cube[T] {
  {
    rows: rows.copy(),
    masks: Array::make(rows.length(), 0UL),
    axes: {},
    views: [],
    listeners: [],
    selected: rows.length(),
  }
}

///|
fn[T] Cube::register(
  self : Cube[T],
  name : String,
  index : Index[T],
) -> Unit raise FilterError {
  if self.axes.contains(name) {
    raise Duplicate(name)
  }
  let n = self.axes.length()
  if n >= 64 {
    raise TooManyDimensions
  }
  index.ingest(self.rows, 0)
  self.axes[name] = { bit: 1UL << n, index, current: Any, }
}

///|
/// Register a categorical index, initially unconstrained.
pub fn[T] Cube::category(
  self : Cube[T],
  name : String,
  key : (T) -> String,
) -> Unit raise FilterError {
  self.register(name, Labels(key, {}))
}

///|
/// Register an ordered integer index, initially unconstrained.
pub fn[T] Cube::number(
  self : Cube[T],
  name : String,
  key : (T) -> Int32,
) -> Unit raise FilterError {
  self.optional_number(name, row => Some(key(row)))
}

///|
fn[T] Cube::axis(self : Cube[T], name : String) -> Axis[T] raise FilterError {
  guard self.axes.get(name) is Some(a) else { raise Unknown(name) }
  a
}

///|
/// Number of rows matching all active filters, in constant time.
pub fn[T] Cube::count(self : Cube[T]) -> Int32 {
  self.selected
}

///|
/// Matching records in input order.
pub fn[T] Cube::records(
  self : Cube[T],
  ignore~ : Array[String] = [],
) -> Array[T] raise FilterError {
  let skip = self.skip_bits(ignore)
  let out = []
  for i, mask in self.masks {
    if (mask & skip) == mask {
      out.push(self.rows[i])
    }
  }
  out
}

///|
fn[T] Cube::skip_bits(
  self : Cube[T],
  names : Array[String],
) -> UInt64 raise FilterError {
  let mut bits = 0UL
  for name in names {
    bits = bits | self.axis(name).bit
  }
  bits
}

///|
/// Net movement through the global selection. Touched counts distinct rows
/// whose membership changed on any edited axis, including hidden rows.
pub(all) struct Change {
  touched : Int32
  entered : Int32
  exited : Int32
}

///|
/// Apply a batch atomically. A repeated dimension is ambiguous and rejected.
pub fn[T] Cube::apply(
  self : Cube[T],
  edits : Array[(String, Filter)],
) -> Change raise FilterError {
  let plan = []
  let mut used = 0UL
  for edit in edits {
    let (name, next) = edit
    let a = self.axis(name)
    if (used & a.bit) != 0UL {
      raise Duplicate(name)
    }
    a.validate(name, next)
    used = used | a.bit
    plan.push((a, next))
  }
  // XOR each changed bit once. Save the original mask for a single
  // before/after transition even if the row crossed several boundaries.
  let before = Map([])
  for pair in plan {
    let (a, next) = pair
    a.delta(next, i => {
      let mask = self.masks[i]
      if !before.contains(i) {
        before[i] = mask
      }
      self.masks[i] = mask ^ a.bit
    })
  }
  let mut entered = 0
  let mut exited = 0
  for i, old in before {
    let now = self.masks[i]
    for v in self.views {
      v.transition(i, old, now)
    }
    for handler in self.listeners {
      handler.update(self.rows[i], old, now)
    }
    if old == 0UL {
      exited += 1
    }
    if now == 0UL {
      entered += 1
    }
  }
  self.selected += entered - exited
  { touched: before.length(), entered, exited, }
}

///|
/// Replace one dimension's constraint.
pub fn[T] Cube::select(
  self : Cube[T],
  name : String,
  filter : Filter,
) -> Change raise FilterError {
  self.apply([(name, filter)])
}

///|
/// Clear all constraints in one transaction.
pub fn[T] Cube::reset(self : Cube[T]) -> Change raise FilterError {
  self.apply(self.axes.keys().map(k => (k, Any)).to_array())
}
