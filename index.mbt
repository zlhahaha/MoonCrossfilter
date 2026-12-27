///|
/// Any removes a constraint. OneOf([]) selects nothing. Range is [lo, hi).
#derive(Eq, @json.ToJson, @json.FromJson)
pub(all) enum Filter {
  Any
  AllOf(Array[String])
  NoneOf(Array[String])
  OneOf(Array[String])
  Interval(Double?, Double?)
  Range(Int32, Int32)
  Windows(Array[(Int32, Int32)])
  AtLeast(Int32)
  Below(Int32)
  Missing
  Present
}

///|
/// Invalid requests are rejected before any row changes.
pub(all) suberror FilterError {
  Unknown(String)
  Duplicate(String)
  WrongKind(String)
  Reversed(String)
  NonFinite(String)
  TooManyDimensions
  InvalidBookmark
  UnsupportedVersion(Int32)
  SchemaMismatch(String)
  HistoryConflict
  DifferentSource
  InvalidThreshold(Int32)
  RuleTooDeep
}

///|
priv enum Index[T] {
  Tags((T) -> Array[String], TagIndex)
  Labels((T) -> String, Map[String, Array[Int32]])
  Numbers((T) -> Double?, NumericIndex)
}

///|
priv struct Axis[T] {
  bit : UInt64
  index : Index[T]
  mut current : Filter
}

///|
fn[T] Index::ingest(self : Index[T], rows : Array[T], base : Int32) -> Unit {
  match self {
    Tags(f, data) =>
      for i, row in rows {
        data.insert(base + i, f(row))
      }
    Labels(f, buckets) =>
      for i, row in rows {
        buckets.get_or_init(f(row), () => []).push(base + i)
      }
    Numbers(f, data) => {
      for i, row in rows {
        data.insert(base + i, f(row))
      }
      data.sorted.sort_by((a, b) => {
        let cmp = a.0.compare(b.0)
        if cmp == 0 {
          a.1.compare(b.1)
        } else {
          cmp
        }
      })
    }
  }
}

///|
fn lower(data : Array[(Double, Int32)], x : Double) -> Int32 {
  let mut l = 0
  let mut r = data.length()
  while l < r {
    let m = l + (r - l) / 2
    if data[m].0 < x {
      l = m + 1
    } else {
      r = m
    }
  }
  l
}

///|
fn choices(f : Filter) -> Map[String, Bool]? {
  match f {
    OneOf(xs) => {
      let s = Map([])
      for x in xs {
        s[x] = true
      }
      Some(s)
    }
    _ => None
  }
}

///|
fn[T] Axis::validate(
  self : Axis[T],
  name : String,
  next : Filter,
) -> Unit raise FilterError {
  match (self.index, next) {
    (Tags(_, _), OneOf(_) | AllOf(_) | NoneOf(_)) => ()
    (_, Any) | (Labels(_, _), OneOf(_)) => ()
    (Numbers(_, _), Missing | Present | AtLeast(_) | Below(_)) => ()
    (Numbers(_, _), Windows(ranges)) =>
      for pair in ranges {
        if pair.0 > pair.1 {
          raise Reversed(name)
        }
      }
    (Numbers(_, _), Interval(lo, hi)) => {
      for endpoint in [lo, hi] {
        if endpoint is Some(x) && (x.is_nan() || x.is_inf()) {
          raise NonFinite(name)
        }
      }
      if lo is Some(l) && hi is Some(h) && l > h {
        raise Reversed(name)
      }
    }
    (Numbers(_, _), Range(a, b)) => if a > b { raise Reversed(name) }
    _ => raise WrongKind(name)
  }
}

// Each changed row is emitted once. Overlap and gaps are both skipped.

///|
fn[T] Axis::delta(
  self : Axis[T],
  next : Filter,
  visit : (Int32) -> Unit,
) -> Unit {
  match self.index {
    Tags(_, data) => data.changes(self.current, next, visit)
    Numbers(_, data) => data.changes(self.current, next, visit)
    Labels(_, buckets) => {
      let old = choices(self.current)
      let fresh = choices(next)
      fn emit(key : String) -> Unit {
        if buckets.get(key) is Some(ids) {
          for id in ids {
            visit(id)
          }
        }
      }
      match (old, fresh) {
        (Some(a), Some(b)) => {
          for k in a.keys() {
            if !b.contains(k) {
              emit(k)
            }
          }
          for k in b.keys() {
            if !a.contains(k) {
              emit(k)
            }
          }
        }
        (Some(s), None) | (None, Some(s)) =>
          for k in buckets.keys() {
            if !s.contains(k) {
              emit(k)
            }
          }
        _ => ()
      }
    }
  }
}
