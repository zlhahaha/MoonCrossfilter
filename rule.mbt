///|
/// Ad hoc predicates for cross-dimensional OR and nested exclusions.
/// These read the existing indexes without changing interactive filters.
pub(all) enum Rule {
  Matches(String, Filter)
  Every(Array[Rule])
  Either(Array[Rule])
  Except(Rule)
  AtLeastOf(Int32, Array[Rule])
}

///|
/// Compact set of source positions, independent of the dimension mask.
/// Unused bits in the last word must always be zero, including after NOT.
priv struct Bits {
  words : Array[UInt64]
  size : Int32
}

///|
fn Bits::new(size : Int32, full : Bool) -> Bits {
  let n = size / 64 + (if size % 64 == 0 { 0 } else { 1 })
  let set = { size, words: Array::make(n, 0UL), }
  if full {
    set.invert()
  }
  set
}

///|
fn Bits::invert(self : Bits) -> Unit {
  for i, word in self.words {
    self.words[i] = word.lnot()
  }
  let remaining = self.size % 64
  if remaining > 0 {
    let last = self.words.length() - 1
    let mask = (1UL << remaining) - 1UL
    self.words[last] = self.words[last] & mask
  }
}

///|
fn Bits::add(self : Bits, i : Int32) -> Unit {
  let k = i / 64
  self.words[k] = self.words[k] | (1UL << (i % 64))
}

///|
fn Bits::remove(self : Bits, i : Int32) -> Unit {
  let k = i / 64
  self.words[k] = self.words[k] & (1UL << (i % 64)).lnot()
}

///|
fn Bits::join(self : Bits, other : Bits, intersect : Bool) -> Unit {
  for i, word in other.words {
    if intersect {
      self.words[i] = self.words[i] & word
    } else {
      self.words[i] = self.words[i] | word
    }
  }
}

///|
fn Bits::count(self : Bits) -> Int32 {
  let mut count = 0
  for word in self.words {
    count += word.popcnt()
  }
  count
}

///|
fn Bits::intersection_size(self : Bits, other : Bits) -> Int32 {
  let mut count = 0
  for i, word in self.words {
    count += (word & other.words[i]).popcnt()
  }
  count
}

// Iterate only set positions, in ascending order. Clearing the low bit
// never subtracts from zero, even for a partially filled final word.

///|
fn Bits::each(self : Bits, visit : (Int32) -> Unit) -> Unit {
  for block, word in self.words {
    let mut pending = word
    while pending != 0UL {
      let bit = pending.ctz()
      visit(block * 64 + bit)
      pending = pending & (pending - 1UL)
    }
  }
}

///|
fn[T] Cube::predicate_bits(
  self : Cube[T],
  name : String,
  filter : Filter,
) -> Bits raise FilterError {
  let axis = self.axis(name)
  axis.validate(name, filter)
  // Use direct postings for positive categorical selections. All labels
  // are already unique per row even for a multi-tag index.
  match (axis.index, filter) {
    (Labels(_, postings), OneOf(keys)) => {
      let bits = Bits::new(self.size(), false)
      for key in keys {
        if postings.get(key) is Some(ids) {
          for i in ids {
            bits.add(i)
          }
        }
      }
      bits
    }
    (Tags(_, data), OneOf(keys)) => {
      let bits = Bits::new(self.size(), false)
      for key in keys {
        if data.postings.get(key) is Some(ids) {
          for id in ids {
            bits.add(id)
          }
        }
      }
      bits
    }
    (Numbers(_, data), _) => {
      let bits = Bits::new(self.size(), false)
      if filter.accepts_number(None) {
        for i in data.missing {
          bits.add(i)
        }
      }
      for span in data.spans(filter) {
        for k in span.0..<span.1 {
          bits.add(data.sorted[k].1)
        }
      }
      bits
    }
    _ => {
      let result = Bits::new(self.size(), true)
      let initial = { ..axis, current: Any, }
      initial.delta(filter, i => result.remove(i))
      result
    }
  }
}

///|
fn[T] Cube::evaluate(
  self : Cube[T],
  rule : Rule,
  depth : Int32,
) -> Bits raise FilterError {
  if depth > 128 {
    raise RuleTooDeep
  }
  match rule {
    Matches(name, filter) => self.predicate_bits(name, filter)
    Except(inner) => {
      let bits = self.evaluate(inner, depth + 1)
      bits.invert()
      bits
    }
    Every(terms) | Either(terms) => {
      let intersect = rule is Every(_)
      let result = Bits::new(self.size(), intersect)
      // Validate every branch even if an earlier operand was decisive.
      for term in terms {
        result.join(self.evaluate(term, depth + 1), intersect)
      }
      result
    }
    AtLeastOf(minimum, terms) => {
      if minimum < 0 || minimum > terms.length() {
        raise InvalidThreshold(minimum)
      }
      let counts = Array::make(self.size(), 0)
      for term in terms {
        let bits = self.evaluate(term, depth + 1)
        bits.each(i => counts[i] += 1)
      }
      let result = Bits::new(self.size(), false)
      for i, n in counts {
        if n >= minimum {
          result.add(i)
        }
      }
      result
    }
  }
}

///|
fn[T] Cube::visible_bits(
  self : Cube[T],
  ignored : Array[String],
) -> Bits raise FilterError {
  let skip = self.skip_bits(ignored)
  let selected = Bits::new(self.size(), false)
  for i, m in self.masks {
    if (m & skip) == m {
      selected.add(i)
    }
  }
  selected
}

///|
fn[T] Cube::capture_bits(self : Cube[T], bits : Bits) -> Cohort[T] {
  let rows = []
  let ids = []
  bits.each(i => {
    rows.push(self.rows[i])
    ids.push(i)
  })
  { generation: self.generation, ids, rows, }
}

///|
/// Evaluate a rule against the whole source. Set selected_only to intersect
/// the result with the current interactive filters.
pub fn[T] Cube::query(
  self : Cube[T],
  rule : Rule,
  selected_only~ : Bool = false,
) -> Cohort[T] raise FilterError {
  let bits = self.evaluate(rule, 0)
  if selected_only {
    bits.join(self.visible_bits([]), true)
  }
  self.capture_bits(bits)
}

///|
/// Count rule matches within the active selection. Pass ignored dimension
/// names to compute available counts for a linked view.
pub fn[T] Cube::count_rule(
  self : Cube[T],
  rule : Rule,
  ignore~ : Array[String] = [],
) -> Int32 raise FilterError {
  let bits = self.evaluate(rule, 0)
  bits.intersection_size(self.visible_bits(ignore))
}
