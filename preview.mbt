///|
priv struct Plan[T] {
  constraints : Array[(Axis[T], Filter)]
  after : Transitions
}

// Project a transaction into adaptive scratch space. No changes reach the
// cube, listeners or views until validation and delta construction finish.

///|
fn[T] Cube::validate_batch(
  self : Cube[T],
  edits : Array[(String, Filter)],
) -> Array[(Axis[T], Filter)] raise FilterError {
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

  plan
}

///|
fn[T] Cube::plan(
  self : Cube[T],
  edits : Array[(String, Filter)],
) -> Plan[T] raise FilterError {
  self.index_plan(self.validate_batch(edits))
}

///|
fn[T] Cube::index_plan(
  self : Cube[T],
  plan : Array[(Axis[T], Filter)],
) -> Plan[T] {
  let after = Transitions::new(self.size())
  for pair in plan {
    let (axis, next) = pair
    axis.delta(next, i => after.flip(i, axis.bit))
  }
  { constraints: plan, after, }
}

///|
/// Read-only impact of an edit batch within a given view. Indices point
/// into the source array as it existed at preview time.
pub(all) struct Preview {
  entered : Array[Int32]
  exited : Array[Int32]
  touched : Int32
  before : Int32
  after : Int32
}

///|
/// Preview a batch without triggering reducers or replacing saved filters.
/// Supplying ignore projects both sides through the same view.
pub fn[T] Cube::preview(
  self : Cube[T],
  edits : Array[(String, Filter)],
  ignore~ : Array[String] = [],
) -> Preview raise FilterError {
  let skip = self.skip_bits(ignore)
  let plan = self.plan(edits)
  let entered = []
  let exited = []
  plan.after.each((i, flip) => {
    let mask = self.masks[i] ^ flip
    let old = self.masks[i]
    let was = (old & skip) == old
    let now = (mask & skip) == mask
    if was && !now {
      exited.push(i)
    }
    if !was && now {
      entered.push(i)
    }
  })
  entered.sort()
  exited.sort()
  let before = self.count_ignoring(skip)
  {
    entered,
    exited,
    touched: plan.after.length(),
    before,
    after: before + entered.length() - exited.length(),
  }
}

///|
fn[T] Cube::count_ignoring(self : Cube[T], skip : UInt64) -> Int32 {
  if skip == 0UL {
    return self.count()
  }
  let mut count = 0
  for mask in self.masks {
    if (mask & skip) == mask {
      count += 1
    }
  }
  count
}

///|
/// Summary of the current constraint on one dimension.
pub(all) struct Impact {
  name : String
  family : Family
  active : Bool
  rejected : Int32
  recovered : Int32
}

///|
/// Count all rejected rows and the subset recoverable by clearing just this
/// constraint. Shared failures do not credit either constraint.
pub fn[T] Cube::impacts(self : Cube[T]) -> Array[Impact] {
  let out = []
  for name, axis in self.axes {
    let mut rejected = 0
    let mut recovered = 0
    for mask in self.masks {
      if (mask & axis.bit) != 0UL {
        rejected += 1
      }
      if mask == axis.bit {
        recovered += 1
      }
    }
    out.push({
      name,
      family: axis.index.family(),
      active: axis.current != Any,
      rejected,
      recovered,
    })
  }
  out.sort_by((a, b) => {
    let order = b.recovered.compare(a.recovered)
    if order == 0 {
      a.name.compare(b.name)
    } else {
      order
    }
  })
  out
}

///|
/// One deduplicated combination of filters blocking records.
pub(all) struct Relaxation {
  clear : Array[String]
  recovered : Int32
  direct : Int32
}

///|
/// Suggest small sets of constraints to clear. Each candidate is an observed
/// blocker mask. Results include rows hidden by subsets of that mask.
/// Cost is quadratic in distinct blocker masks, so specify a candidate cap.
pub fn[T] Cube::relaxations(
  self : Cube[T],
  max_clear : Int32,
  candidate_limit~ : Int32 = 128,
) -> Array[Relaxation] {
  if max_clear <= 0 || candidate_limit <= 0 {
    return []
  }
  let frequencies = Map([])
  for mask in self.masks {
    if mask != 0UL {
      frequencies[mask] = frequencies.get_or_default(mask, 0) + 1
    }
  }
  let candidates = []
  for bits, n in frequencies {
    let names = []
    for key, axis in self.axes {
      if (bits & axis.bit) != 0UL {
        names.push(key)
      }
    }
    if names.length() <= max_clear {
      names.sort()
      candidates.push((bits, n, names))
    }
  }
  candidates.sort_by((a, b) => {
    let order = b.1.compare(a.1)
    if order == 0 {
      a.0.compare(b.0)
    } else {
      order
    }
  })
  let suggestions = []
  for i in 0..<candidate_limit.min(candidates.length()) {
    let (bits, direct, clear) = candidates[i]
    let mut recovered = 0
    for mask, n in frequencies {
      if (mask & bits) == mask {
        recovered += n
      }
    }
    suggestions.push({ clear, direct, recovered, })
  }
  suggestions.sort_by((a, b) => {
    let order = a.clear.length().compare(b.clear.length())
    if order == 0 {
      b.recovered.compare(a.recovered)
    } else {
      order
    }
  })
  suggestions
}
