///|
/// Exact membership pattern. Each source row belongs to a single pattern,
/// unlike pairwise overlaps which may count the same row many times.
pub(all) struct Intersection {
  members : Array[String]
  count : Int32
  fraction : Double
}

///|
fn compare_names(a : Array[String], b : Array[String]) -> Int32 {
  for i in 0..<a.length().min(b.length()) {
    let order = a[i].compare(b[i])
    if order != 0 {
      return order
    }
  }
  a.length().compare(b.length())
}

///|
/// Compute disjoint intersections for an UpSet chart. Each source position
/// carries an interned prefix identifier. Splitting only populated prefixes
/// avoids enumerating a power set or imposing a 64-segment limit.
pub fn Segments::intersections(
  self : Segments,
  minimum~ : Int32 = 1,
  include_empty~ : Bool = true,
) -> Array[Intersection] {
  let population = self.population()
  if population == 0 {
    return []
  }
  let names = self.sets.keys().to_array()
  names.sort()
  let codes = Array::make(self.universe.size, 0)
  // Node zero is the empty prefix. Each other node points to a shorter
  // membership path and stores the index of its most recent label.
  let nodes = [(0, -1)]
  for i, key in names {
    let splits = Map([])
    self.sets[key].each(id => {
      let previous = codes[id]
      let next = splits.get_or_init(previous, () => {
        let code = nodes.length()
        nodes.push((previous, i))
        code
      })
      codes[id] = next
    })
  }
  let frequencies = Map([])
  self.universe.each(id => {
    let code = codes[id]
    frequencies[code] = frequencies.get_or_default(code, 0) + 1
  })
  let out = []
  for code, count in frequencies {
    if count < minimum || (code == 0 && !include_empty) {
      continue
    }
    let members = []
    let mut index = code
    while index != 0 {
      let (parent, label) = nodes[index]
      members.push(names[label])
      index = parent
    }
    members.sort()
    out.push({
      members,
      count,
      fraction: count.to_double() / population.to_double(),
    })
  }
  out.sort_by((a, b) => {
    let cmp = b.count.compare(a.count)
    if cmp == 0 {
      compare_names(a.members, b.members)
    } else {
      cmp
    }
  })
  out
}

///|
/// One step of a priority-based assignment. Eligible includes already
/// assigned rows, claimed includes only previously unassigned rows.
pub(all) struct Allocation {
  segment : String
  eligible : Int32
  claimed : Int32
  remaining : Int32
}

///|
/// Allocate each member to its earliest matching segment. This is useful
/// for campaigns where independent segment counts could double-count people.
/// Definition order is supplied explicitly and may omit segments.
pub fn Segments::allocate(
  self : Segments,
  priority : Array[String],
) -> Array[Allocation] raise FilterError {
  let assigned = Bits::new(self.universe.size, false)
  let seen = Map([])
  let out = []
  let mut remaining = self.population()
  for name in priority {
    guard self.sets.get(name) is Some(bits) else { raise Unknown(name) }
    if seen.contains(name) {
      raise Duplicate(name)
    }
    seen[name] = true
    let eligible = bits.count()
    let claimed = eligible - bits.intersection_size(assigned)
    assigned.join(bits, false)
    remaining -= claimed
    out.push({ segment: name, eligible, claimed, remaining, })
  }
  out
}
