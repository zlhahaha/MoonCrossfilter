///|
/// Independent change cursor for a chart or downstream cache. The owner
/// coalesces multiple transitions of each key between polls.
struct Feed {
  mut pending : Map[String, Bin?]
  include_empty : Bool
}

///|
/// One changed mark. None on the left indicates creation and None on the
/// right indicates removal. A zero bin remains distinct from a removed key.
pub(all) struct Patch {
  key : String
  before : Bin?
  after : Bin?
}

///|
fn Feed::visible(self : Feed, value : Bin?) -> Bin? {
  if !self.include_empty && value is Some(b) && b.count == 0 {
    return None
  }
  value
}

///|
/// Start watching a view. Pass initial=false if a complete snapshot was
/// already consumed. Each cursor tracks its own last observed state.
pub fn[T] View::watch(
  self : View[T],
  initial~ : Bool = true,
  include_empty~ : Bool = true,
) -> Feed {
  let feed : Feed = { pending: {}, include_empty, }
  if initial {
    for key in self.groups.keys() {
      feed.pending[key] = None
    }
  }
  self.feeds.push(feed)
  feed
}

// Capture just the first state, before any write. If a later batch restores
// this state, poll suppresses the net-zero change.

///|
fn[T] View::touch(self : View[T], key : String) -> Unit {
  if self.feeds.is_empty() {
    return
  }
  for feed in self.feeds {
    if !feed.pending.contains(key) {
      feed.pending[key] = feed.visible(self.get(key))
    }
  }
}

///|
/// Return sorted net changes since the last poll. None means the cursor
/// is closed or belongs to another view. Some([]) is a valid idle poll.
pub fn[T] View::poll(self : View[T], feed : Feed) -> Array[Patch]? {
  if !self.feeds.any(item => physical_equal(item, feed)) {
    return None
  }
  if feed.pending.is_empty() {
    return Some([])
  }
  let out = []
  for key, before in feed.pending {
    let after = feed.visible(self.get(key))
    if before != after {
      out.push({ key, before, after, })
    }
  }
  // Map::clear fills every bucket. A large initial snapshot must not
  // make each subsequent one-key poll pay for that peak capacity.
  feed.pending = Map([])
  out.sort_by((a, b) => a.key.compare(b.key))
  Some(out)
}

///|
/// Stop retaining changes for a consumer and discard outstanding patches.
pub fn[T] View::unwatch(self : View[T], feed : Feed) -> Bool {
  for i, item in self.feeds {
    if physical_equal(item, feed) {
      remove_registration(self.feeds, i)
      item.pending = Map([])
      return true
    }
  }
  false
}

///|
/// Atomic client-side mirror update. Reject missing or out-of-order patches
/// instead of silently overwriting a divergent local chart state.
pub fn patch_bins(cache : Map[String, Bin], patches : Array[Patch]) -> Bool {
  let seen = Map([])
  for patch in patches {
    if seen.contains(patch.key) || cache.get(patch.key) != patch.before {
      return false
    }
    if patch.after is Some(b) && b.key != patch.key {
      return false
    }
    seen[patch.key] = true
  }
  for patch in patches {
    match patch.after {
      Some(b) => cache[patch.key] = b
      None => cache.remove(patch.key)
    }
  }
  true
}

///|
/// Build a bounded set of chart marks. All unranked keys contribute to
/// a separate remainder with its own summary, avoiding label collisions.
pub(all) struct Breakdown {
  leading : Array[Bin]
  remainder : Bin?
  total : Bin
}

///|
fn combine_bins(key : String, bins : Array[Bin]) -> Bin {
  let mut sum = 0L
  let mut count = 0
  let mut min = None
  let mut max = None
  for b in bins {
    count += b.count
    sum += b.sum
    if b.min is Some(x) {
      min = match min {
        None => Some(x)
        Some(y) => Some(x.min(y))
      }
    }
    if b.max is Some(x) {
      max = match max {
        None => Some(x)
        Some(y) => Some(x.max(y))
      }
    }
  }
  { key, count, sum, min, max, }
}

///|
/// Top k plus an optional aggregate for the long tail. The remainder is
/// stored separately so a real category named "Other" remains usable.
pub fn[T] View::breakdown(
  self : View[T],
  k : Int32,
  by~ : Order = Count,
  ascending~ : Bool = false,
) -> Breakdown {
  let leading = self.top(k, by~, ascending~)
  let selected = Map([])
  for b in leading {
    selected[b.key] = true
  }
  let all = self.bins(include_empty=false)
  let tail = all.filter(b => !selected.contains(b.key))
  let remainder = if tail.is_empty() {
    None
  } else {
    Some(combine_bins("", tail))
  }
  { leading, remainder, total: combine_bins("", all), }
}
