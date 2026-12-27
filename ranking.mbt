///|
/// Ordering for nonempty groups. Ties are broken by ascending key.
pub(all) enum Order {
  Count
  Sum
  Minimum
  Maximum
}

///|
#derive(Eq, Compare)
priv struct Rank {
  score : Int64
  key : String
}

///|
/// Best k nonempty bins, using at most k entries of working storage.
/// Set ascending=true for the lowest k scores.
pub fn[T] View::top(
  self : View[T],
  k : Int32,
  by~ : Order = Count,
  ascending~ : Bool = false,
) -> Array[Bin] {
  if k <= 0 {
    return []
  }
  let best : @sorted_map.SortedMap[Rank, Acc] = @sorted_map.SortedMap([])
  for key, a in self.groups {
    if a.count == 0 {
      continue
    }
    let value = match by {
      Count => a.count.to_int64()
      Sum => a.sum
      Minimum => a.weights.first().unwrap().0
      Maximum => a.weights.last().unwrap().0
    }
    // Reverse the full signed domain without negating Int64 minimum.
    let rank = { score: if ascending { value } else { -1L - value }, key, }
    if best.length() == k {
      if rank >= best.last().unwrap().0 {
        continue
      }
      ignore(best.pop_last())
    }
    best[rank] = a
  }
  let out = []
  for rank, a in best {
    out.push(a.snapshot(rank.key))
  }
  out
}
