///|
/// Result of an application-provided per-key reducer.
pub(all) struct GroupResult[R] {
  key : String
  count : Int32
  result : R
}

///|
priv struct Partition[S] {
  mut count : Int32
  mut state : S
}

///|
/// Application-defined reduction with a fresh state per active key.
/// When a group loses its last row the state is released. The next insertion
/// initializes a fresh identity. The finish function should return a snapshot.
pub fn[T, S, R] Cube::group_reduce(
  self : Cube[T],
  key : (T) -> String,
  init : () -> S,
  insert : (S, T) -> S,
  retract : (S, T) -> S,
  finish : (S) -> R,
  ignore~ : Array[String] = [],
) -> Live[Array[GroupResult[R]]] raise FilterError {
  fn add(
    groups : Map[String, Partition[S]],
    row : T,
  ) -> Map[String, Partition[S]] {
    let p = groups.get_or_init(key(row), () => { count: 0, state: init(), })
    p.state = insert(p.state, row)
    p.count += 1
    groups
  }
  fn remove(
    groups : Map[String, Partition[S]],
    row : T,
  ) -> Map[String, Partition[S]] {
    let id = key(row)
    let p = groups[id]
    p.state = retract(p.state, row)
    p.count -= 1
    if p.count == 0 {
      groups.remove(id)
    }
    groups
  }
  fn snapshot(groups : Map[String, Partition[S]]) -> Array[GroupResult[R]] {
    let results = []
    for name, p in groups {
      results.push({ key: name, count: p.count, result: finish(p.state), })
    }
    results.sort_by((a, b) => a.key.compare(b.key))
    results
  }
  self.reduce(() => Map([]), add, remove, snapshot, ignore~)
}

///|
/// Count unique visitors, products or other entities per group.
pub fn[T] Cube::group_distinct(
  self : Cube[T],
  key : (T) -> String,
  entity : (T) -> String,
  ignore~ : Array[String] = [],
) -> Live[Array[GroupResult[Int32]]] raise FilterError {
  self.group_reduce(
    key,
    Frequencies::empty,
    (s, row) => s.change(entity(row), 1),
    (s, row) => s.change(entity(row), -1),
    s => s.values.length(),
    ignore~,
  )
}

///|
/// Per-key correlations from complete, finite pairs. Group count includes
/// incomplete rows. Use result.count() to get the effective sample size.
pub fn[T] Cube::group_moments(
  self : Cube[T],
  key : (T) -> String,
  pair : (T) -> (Double, Double)?,
  ignore~ : Array[String] = [],
) -> Live[Array[GroupResult[Moments]]] raise FilterError {
  self.group_reduce(
    key,
    MomentState::new,
    (s, r) => s.change(pair(r), 1),
    (s, r) => s.change(pair(r), -1),
    MomentState::read,
    ignore~,
  )
}

///|
/// Ratio of totals. A zero denominator is undefined even for nonempty groups.
pub(all) struct Rate {
  numerator : Int64
  denominator : Int64
}

///|
/// Compute the ratio after aggregation to avoid averaging individual rates.
pub fn Rate::value(self : Rate) -> Double? {
  if self.denominator == 0L {
    return None
  }
  Some(self.numerator.to_double() / self.denominator.to_double())
}

///|
/// Maintain ratios such as conversions/impressions or cost/units by group.
pub fn[T] Cube::group_rate(
  self : Cube[T],
  key : (T) -> String,
  values : (T) -> (Int64, Int64),
  ignore~ : Array[String] = [],
) -> Live[Array[GroupResult[Rate]]] raise FilterError {
  fn update(rate : Rate, row : T, sign : Int64) -> Rate {
    let (n, d) = values(row)
    {
      numerator: rate.numerator + sign * n,
      denominator: rate.denominator + sign * d,
    }
  }
  self.group_reduce(
    key,
    () => { numerator: 0L, denominator: 0L, },
    (s, row) => update(s, row, 1L),
    (s, row) => update(s, row, -1L),
    s => s,
    ignore~,
  )
}

///|
/// One item in a group ranking. Ties share a competition rank and receive
/// successive display positions in key order.
pub(all) struct Ranked[R] {
  group : GroupResult[R]
  position : Int32
  rank : Int32
  dense_rank : Int32
}

///|
/// Rank typed group results without changing the incoming snapshot.
/// The comparator returns a negative number when its first value wins.
/// Set include_ties to keep every result equal to the cutoff score.
pub fn[R] rank_groups(
  groups : Array[GroupResult[R]],
  compare : (R, R) -> Int32,
  limit~ : Int32 = 2147483647,
  include_ties~ : Bool = false,
) -> Array[Ranked[R]] {
  if limit <= 0 {
    return []
  }
  let sorted = groups.copy()
  sorted.sort_by((a, b) => {
    let cmp = compare(a.result, b.result)
    if cmp == 0 {
      a.key.compare(b.key)
    } else {
      cmp
    }
  })
  let mut rank = 0
  let mut dense_rank = 0
  let out = []
  for i, group in sorted {
    let tied = i > 0 && compare(sorted[i - 1].result, group.result) == 0
    if i >= limit && !(include_ties && tied) {
      break
    }
    if !tied {
      rank = i + 1
      dense_rank += 1
    }
    out.push({ group, position: i + 1, rank, dense_rank, })
  }
  out
}
