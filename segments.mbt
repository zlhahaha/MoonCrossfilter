///|
/// Snapshot of named, possibly overlapping rule results, restricted to a
/// shared universe. Unlike Cohort it stores only bitsets and no raw rows.
struct Segments {
  sets : Map[String, Bits]
  universe : Bits
  covered : Bits
}

///|
/// Calculate named segments inside the current filters. Use ignore to
/// choose the base population, just as for live views.
pub fn[T] Cube::segments(
  self : Cube[T],
  definitions : Array[(String, Rule)],
  ignore~ : Array[String] = [],
) -> Segments raise FilterError {
  let universe = self.visible_bits(ignore)
  let covered = Bits::new(self.size(), false)
  let sets = Map([])
  for entry in definitions {
    let (name, rule) = entry
    if sets.contains(name) {
      raise Duplicate(name)
    }
    let members = self.evaluate(rule, 0)
    members.join(universe, true)
    covered.join(members, false)
    sets[name] = members
  }
  { sets, universe, covered, }
}

///|
/// Size of the common comparison population.
pub fn Segments::population(self : Segments) -> Int32 {
  self.universe.count()
}

///|
/// Number of records included in at least one segment.
pub fn Segments::covered(self : Segments) -> Int32 {
  self.covered.count()
}

///|
/// Source positions missed by every definition.
pub fn Segments::unclassified(self : Segments) -> Array[Int32] {
  let out = []
  self.universe.each(i => {
    if (self.covered.words[i / 64] & (1UL << (i % 64))) == 0UL {
      out.push(i)
    }
  })
  out
}

///|
/// Size of a segment. Unknown labels return None.
pub fn Segments::size(self : Segments, name : String) -> Int32? {
  self.sets.get(name).map(Bits::count)
}

///|
/// Common members and association measures of two named segments.
pub(all) struct Association {
  left : String
  right : String
  both : Int32
  left_only : Int32
  right_only : Int32
  neither : Int32
  confidence : Double?
  lift : Double?
  jaccard : Double?
}

///|
/// Confidence is P(right | left). Lift compares it with P(right).
/// Both indicators are undefined when their denominator vanishes.
pub fn Segments::association(
  self : Segments,
  left : String,
  right : String,
) -> Association? {
  guard self.sets.get(left) is Some(a) else { return None }
  guard self.sets.get(right) is Some(b) else { return None }
  let n = self.population()
  let both = a.intersection_size(b)
  let na = a.count()
  let nb = b.count()
  let left_only = na - both
  let right_only = nb - both
  let union = na + right_only
  let confidence = ratio(both, na)
  let lift = if nb == 0 {
    None
  } else {
    confidence.map(c => c * n.to_double() / nb.to_double())
  }
  Some({
    left,
    right,
    both,
    left_only,
    right_only,
    neither: n - union,
    confidence,
    lift,
    jaccard: ratio(both, union),
  })
}

///|
/// All unordered pairs in deterministic name order. Confidence is measured
/// from the first named segment to the second.
pub fn Segments::pairs(
  self : Segments,
  minimum_overlap~ : Int32 = 0,
) -> Array[Association] {
  let keys = self.sets.keys().to_array()
  keys.sort()
  let out = []
  for i, left in keys {
    for j in (i + 1)..<keys.length() {
      let pair = self.association(left, keys[j]).unwrap()
      if pair.both >= minimum_overlap {
        out.push(pair)
      }
    }
  }
  out
}

///|
/// Record counts indexed by the number of matching definitions.
/// The zero bucket includes every unclassified member of the universe.
pub fn Segments::multiplicity(self : Segments) -> Array[Int32] {
  let times = Array::make(self.universe.size, 0)
  for set in self.sets.values() {
    set.each(i => times[i] += 1)
  }
  let distribution = Array::make(self.sets.length() + 1, 0)
  self.universe.each(i => distribution[times[i]] += 1)
  distribution
}
