///|
priv struct Listener[T] {
  skip : UInt64
  active : Ref[Bool]
  insert : (T) -> Unit
  retract : (T) -> Unit
  reset : () -> Unit
}

///|
/// A typed handle to a live reduction. The owner retains the reducer until
/// unsubscribe. A detached handle continues to read the last result.
struct Live[R] {
  active : Ref[Bool]
  read : () -> R
}

///|
/// Read the current result. The reducer defines how it is materialized.
pub fn[R] Live::value(self : Live[R]) -> R {
  (self.read)()
}

///|
/// True while the owning cube is still updating this result.
pub fn[R] Live::active(self : Live[R]) -> Bool {
  self.active.val
}

///|
fn[T] Listener::ingest(self : Listener[T], row : T, mask : UInt64) -> Unit {
  if (mask & self.skip) == mask {
    (self.insert)(row)
  }
}

///|
fn[T] Listener::update(
  self : Listener[T],
  row : T,
  old : UInt64,
  now : UInt64,
) -> Unit {
  let before = (old & self.skip) == old
  let after = (now & self.skip) == now
  if before && !after {
    (self.retract)(row)
  } else if after && !before {
    (self.insert)(row)
  }
}

///|
/// Maintain a custom aggregate over visible records. Supply a fresh identity
/// and inverse operations on a multiset. Callbacks must not edit the cube.
/// Use finish to copy mutable state into a detached application result.
pub fn[T, S, R] Cube::reduce(
  self : Cube[T],
  init : () -> S,
  insert : (S, T) -> S,
  retract : (S, T) -> S,
  finish : (S) -> R,
  ignore~ : Array[String] = [],
) -> Live[R] raise FilterError {
  let skip = self.skip_bits(ignore)
  let mut state = init()
  let active = Ref(true)
  let handler : Listener[T] = {
    skip,
    active,
    insert: row => state = insert(state, row),
    retract: row => state = retract(state, row),
    reset: () => state = init(),
  }
  for i, row in self.rows {
    handler.ingest(row, self.masks[i])
  }
  self.listeners.push(handler)
  { active, read: () => finish(state), }
}

///|
/// Stop maintenance. A handle from another cube is ignored.
pub fn[T, R] Cube::unsubscribe(self : Cube[T], handle : Live[R]) -> Bool {
  for i, h in self.listeners {
    if physical_equal(h.active, handle.active) {
      remove_registration(self.listeners, i)
      h.active.val = false
      return true
    }
  }
  false
}

///|
priv struct Frequencies {
  values : Map[String, Int32]
}

///|
fn Frequencies::empty() -> Frequencies {
  { values: {}, }
}

///|
fn Frequencies::change(
  self : Frequencies,
  key : String,
  sign : Int32,
) -> Frequencies {
  let n = self.values.get_or_default(key, 0) + sign
  if n == 0 {
    self.values.remove(key)
  } else {
    self.values[key] = n
  }

  self
}

///|
/// Count unique keys exactly, retaining duplicate multiplicities.
pub fn[T] Cube::distinct(
  self : Cube[T],
  key : (T) -> String,
  ignore~ : Array[String] = [],
) -> Live[Int32] raise FilterError {
  self.reduce(
    Frequencies::empty,
    (s, r) => s.change(key(r), 1),
    (s, r) => s.change(key(r), -1),
    s => s.values.length(),
    ignore~,
  )
}

///|
/// Frequency table over individual tags. One record contributes at most once
/// to each tag, so the sum may exceed the selected record count.
pub fn[T] Cube::tag_counts(
  self : Cube[T],
  tags : (T) -> Array[String],
  ignore~ : Array[String] = [],
) -> Live[Map[String, Int32]] raise FilterError {
  fn edit(s : Frequencies, r : T, sign : Int32) -> Frequencies {
    let seen = Map([])
    for k in tags(r) {
      if !seen.contains(k) {
        seen[k] = true
        let _ = s.change(k, sign)
      }
    }
    s
  }
  self.reduce(
    Frequencies::empty,
    (s, r) => edit(s, r, 1),
    (s, r) => edit(s, r, -1),
    s => s.values.copy(),
    ignore~,
  )
}
