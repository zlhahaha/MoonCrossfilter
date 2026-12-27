// Independent scan oracle. No masks, index access or incremental aggregates.

///|
priv struct Event {
  area : String
  day : Int32
  cost : Int32
}

///|
fn verify_bins(
  view : @mooncrossfilter.View[Event],
  rows : Array[Event],
  keys : Array[String],
) -> Unit raise {
  let bins = view.bins()
  for k in keys {
    let values = rows.filter(r => r.area == k).map(r => r.cost.to_int64())
    values.sort()
    let mut total = 0L
    for x in values {
      total += x
    }
    let n = values.length()
    let b = view.get(k).unwrap()
    assert_true(b.count == n && b.sum == total)
    if n == 0 {
      assert_true(b.min == None && b.max == None && b.mean() == None)
    } else {
      assert_true(b.min == Some(values[0]) && b.max == Some(values[n - 1]))
      assert_true(b.mean() == Some(total.to_double() / n.to_double()))
    }
  }
  assert_true(bins.length() == keys.length())
}

///|
test "replay 1000 seeded batches against full scans with active appends" {
  let mut seed = 31
  fn pick(n : Int32) -> Int32 {
    seed = seed * 48271 % 32749
    seed % n
  }
  let keys = ["北", "南", "east", ""]
  fn event() -> Event {
    { area: keys[pick(4)], day: pick(30), cost: pick(201) - 100, }
  }
  let rows = Array::makei(160, _ => event())
  let c = @mooncrossfilter.Cube::new(rows)
  c.category("area", r => r.area)
  c.number("day", r => r.day)
  c.number("cost", r => r.cost)
  let all = c.group(r => r.area, measure=r => r.cost.to_int64())
  let alt = c.group(r => r.area, measure=r => r.cost.to_int64(), ignore=["area"])
  let days = c.group(r => r.area, measure=r => r.cost.to_int64(), ignore=[
    "area", "cost",
  ])
  for step in 0..<1000 {
    if step % 29 == 0 {
      let more = [event(), event()]
      rows.append(more)
      c.append(more)
    }
    let lo = pick(36) - 3
    let hi = lo + pick(32)
    let min = pick(230) - 115
    let max = min + pick(220)
    let choices = Array::makei(pick(6), _ => keys[pick(4)])
    let any_area = pick(5) == 0
    let any_day = pick(6) == 0
    let prev = c.count()
    let change = c.apply([
      ("area", if any_area { Any } else { OneOf(choices) }),
      ("day", if any_day { Any } else { Range(lo, hi) }),
      ("cost", Range(min, max)),
    ])
    let by_day = rows.filter(r => any_day || (lo <= r.day && r.day < hi))
    let by_cost = by_day.filter(r => min <= r.cost && r.cost < max)
    let visible = by_cost.filter(r => any_area || choices.contains(r.area))
    assert_true(prev + change.entered - change.exited == visible.length())
    assert_true(visible.length() == c.count())
    assert_true(c.records().map(r => r.cost) == visible.map(r => r.cost))
    verify_bins(all, visible, keys)
    verify_bins(alt, by_cost, keys)
    verify_bins(days, by_day, keys)
  }
}
