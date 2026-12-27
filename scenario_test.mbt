// A separate scan oracle exercises operations which interact: missing values,
// repeated tags, a disjoint brush, page order, feed replacement and replay.

///|
priv struct Sample {
  x : Int32?
  tags : Array[String]
  amount : Int32
}

///|
test "500 mixed transactions keep snapshots, patches and membership in sync" {
  let mut random = 71
  fn rnd(n : Int32) -> Int32 {
    random = random * 16807 % 65521
    random % n
  }
  let labels = ["", "A", "B", "C", "a:b"]
  fn next_row() -> Sample {
    let x = if rnd(6) == 0 { None } else { Some(rnd(30) - 15) }
    let tags = Array::makei(rnd(5), _ => labels[rnd(labels.length())])
    { x, tags, amount: rnd(500) - 250, }
  }
  let rows = Array::makei(90, _ => next_row())
  let cube = @mooncrossfilter.Cube::new(rows)
  cube.optional_number("x", r => r.x)
  cube.tags("t", r => r.tags)
  let view = cube.group(r => (r.amount % 7).to_string(), measure=r => {
    r.amount.to_int64()
  })
  let feed = view.watch(include_empty=false)
  let cache = Map([])
  for step in 0..<500 {
    if step % 41 == 0 {
      let batch = Array::makei(4, _ => next_row())
      cube.append(batch)
      rows.append(batch)
    }
    if step % 67 == 0 {
      ignore(cube.remove_if(r => r.amount < -210))
      let retained = rows.filter(r => r.amount >= -210)
      rows.clear()
      rows.append(retained)
    }
    let windows = Array::makei(rnd(6), _ => {
      let lo = rnd(40) - 20
      (lo, lo + rnd(20))
    })
    let choice = Array::makei(rnd(5), _ => labels[rnd(labels.length())])
    let variant = rnd(3)
    let tags : @mooncrossfilter.Filter = match variant {
      0 => OneOf(choice)
      1 => AllOf(choice)
      _ => NoneOf(choice)
    }
    let edits : Array[(String, @mooncrossfilter.Filter)] = [
      ("x", Windows(windows)),
      ("t", tags),
    ]
    let expected = []
    for i, row in rows {
      let ok = match variant {
        0 => row.tags.any(k => choice.contains(k))
        1 => choice.every(k => row.tags.contains(k))
        _ => row.tags.every(k => !choice.contains(k))
      }
      if ok && row.x is Some(x) && windows.any(w => x >= w.0 && x < w.1) {
        expected.push(i)
      }
    }
    let preview = cube.preview(edits)
    assert_true(preview.after == expected.length())
    assert_true(cube.scenario(edits).indices() == expected)
    let rule : @mooncrossfilter.Rule = Every([
      Matches("t", tags),
      Matches("x", Windows(windows)),
    ])
    assert_true(cube.query(rule).indices() == expected)
    let committed = cube.apply(edits)
    assert_true(
      committed.entered == preview.entered.length() &&
      committed.exited == preview.exited.length(),
    )
    assert_true(cube.audit() == None && cube.cohort().indices() == expected)
    if step % 5 == 0 {
      assert_true(@mooncrossfilter.patch_bins(cache, view.poll(feed).unwrap()))
      let active = view.bins(include_empty=false)
      assert_true(cache.length() == active.length())
      for bin in active {
        assert_true(cache[bin.key] == bin)
      }
    }
    if step % 23 == 0 {
      let saved = @mooncrossfilter.Bookmark::decode(cube.bookmark().encode())
      ignore(cube.reset())
      ignore(cube.restore(saved))
      assert_true(cube.cohort().indices() == expected)
    }
  }
}
