///|
test "selection uses membership changes, not selected count or range width" {
  let c = @mooncrossfilter.Cube::new(Array::makei(10000, i => i))
  c.number("x", x => x)
  let (_, first) = c.apply_with([("x", Range(0, 5000))], Auto)
  let (tiny, slide) = c.apply_with([("x", Range(1, 5001))], Auto)
  let (big, jump) = c.apply_with([("x", Range(5000, 10000))], Auto)
  assert_true(first == Scan && slide == Indexed && jump == Scan)
  assert_true(tiny.touched == 2 && big.touched == 9998 && c.count() == 5000)
  let (idle, again) = c.apply_with([("x", Range(5000, 10000))], Auto)
  assert_true(again == Indexed && idle.touched == 0)
  let (_, union) = c.apply_with(
    [("x", Windows([(0, 2), (2, 5), (5, 7), (7, 9), (9, 11)]))],
    Auto,
  )
  assert_true(union == Indexed && c.count() == 11)
  let (_, clear) = c.apply_with([("x", Any)], Auto)
  assert_true(clear == Scan && c.count() == 10000)
}

///|
test "automatic label and tag planning handles duplicates and no matches" {
  let c = @mooncrossfilter.Cube::new(Array::makei(512, i => i))
  c.category("parity", x => if x % 2 == 0 { "even" } else { "odd" })
  c.tags("labels", x => if x % 2 == 0 { ["a", "a"] } else { ["b"] })
  let (_, labels) = c.apply_with([("parity", OneOf(["odd", "odd"]))], Auto)
  assert_true(labels == Scan && c.count() == 256)
  let (_, tags) = c.apply_with([("labels", AllOf(["a"]))], Auto)
  assert_true(tags == Scan && c.count() == 0)
  let (_, swap) = c.apply_with([("parity", OneOf(["even", "absent"]))], Auto)
  assert_true(swap == Scan && c.count() == 256)
  let (_, reset) = c.apply_with([("parity", Any), ("labels", Any)], Auto)
  assert_true(reset == Scan && c.count() == 512 && c.audit() == None)
}

///|
test "forced paths agree across multi-axis edits, refresh, feeds and reducers" {
  let data = Array::makei(700, i => i - 350)
  let c = @mooncrossfilter.Cube::new(data)
  let ref_cube = @mooncrossfilter.Cube::new(data)
  for cube in [c, ref_cube] {
    cube.optional_number("x", x => if x % 7 == 0 { None } else { Some(x) })
    cube.category("group", x => (x % 5).to_string())
    cube.tags("tag", x => if x < 0 { ["negative", "any"] } else { ["any"] })
  }
  let view = c.group(
    x => (x % 5).to_string(),
    measure=x => (x % 11).to_int64(),
    ignore=["group"],
  )
  let other = ref_cube.group(
    x => (x % 5).to_string(),
    measure=x => (x % 11).to_int64(),
    ignore=["group"],
  )
  let feed = view.watch()
  let cache = Map([])
  let mut calls = 0
  let sums = c.reduce(
    () => 0,
    (s, x) => {
      calls += 1
      s + x
    },
    (s, x) => {
      calls += 1
      s - x
    },
    s => s,
  )
  let cases : Array[Array[(String, @mooncrossfilter.Filter)]] = [
    [
      ("x", Windows([(2, 90), (-200, 3), (-20, 33)])),
      ("tag", AllOf(["negative"])),
    ],
    [("group", OneOf(["0", "2"])), ("x", Missing)],
    [("tag", NoneOf(["negative"])), ("x", Present)],
    [("tag", Any), ("group", Any), ("x", Interval(Some(-9.5), None))],
    [("x", Range(1, 1))],
    [("x", Any)],
    [],
  ]
  for step in 0..<60 {
    if step == 10 {
      for cube in [c, ref_cube] {
        cube.append([-8, 4, 1000])
      }
    }
    if step == 30 {
      for cube in [c, ref_cube] {
        cube.replace([0, 1, 1, -1, 2, 2, 3, 4])
      }
    }
    let edits = cases[step % cases.length()]
    let preview = c.preview(edits)
    let before = calls
    let (actual, _) = c.apply_with(
      edits,
      if step % 3 == 0 {
        Auto
      } else {
        Scan
      },
    )
    let (expected, _) = ref_cube.apply_with(edits, Indexed)
    assert_true(
      actual.touched == expected.touched && actual.touched == preview.touched,
    )
    assert_true(
      actual.entered == expected.entered && actual.exited == expected.exited,
    )
    assert_true(calls - before == actual.entered + actual.exited)
    assert_true(c.records() == ref_cube.records() && c.audit() == None)
    let mut sum = 0
    for x in ref_cube.records() {
      sum += x
    }
    assert_true(sums.value() == sum && view.bins() == other.bins())
    assert_true(@mooncrossfilter.patch_bins(cache, view.poll(feed).unwrap()))
    assert_true(cache.length() == other.bins().length())
    for b in other.bins() {
      assert_true(cache[b.key] == b)
    }
  }
}

///|
test "rejected scan batch has no effects and high cardinality stays exact" {
  let c = @mooncrossfilter.Cube::new(Array::makei(5500, i => i))
  c.number("n", x => x)
  let v = c.group(_ => "all", measure=x => x.to_int64())
  let f = v.watch(initial=false)
  let bad = try {
    ignore(c.apply_with([("n", Below(3)), ("n", Any)], Scan))
    false
  } catch {
    _ => true
  }
  assert_true(bad && c.count() == 5500 && v.poll(f).unwrap().is_empty())
  ignore(c.select("n", AtLeast(4500)))
  assert_true(v.bins()[0].min == Some(4500L))
  c.append([5000, 5000])
  ignore(c.reset())
  assert_true(
    v.distribution("all").unwrap().frequency(5000L) == 3 && c.audit() == None,
  )
}
