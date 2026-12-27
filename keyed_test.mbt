///|
test "keyed batch validates before touching rows, indexes or views" {
  let c = @mooncrossfilter.Cube::new([("a", 1), ("b", 2)])
  c.number("n", r => r.1)
  ignore(c.select("n", AtLeast(2)))
  let total = c.group(_ => "*", measure=r => r.1.to_int64())
  let first = c.cohort()
  let cases : Array[Array[@mooncrossfilter.Mutation[(String, Int32)]]] = [
    [Put(("c", 9)), Delete("missing")],
    [Insert(("a", 5))],
    [Update(("c", 2))],
    [Delete("a"), Put(("a", 4))],
  ]
  for batch in cases {
    let rejected = try {
      let _ = c.mutate(x => x.0, batch)
      false
    } catch {
      _ => true
    }
    assert_true(rejected && c.size() == 2 && first.is_current())
    assert_true(total.bins()[0].sum == 2L)
  }
  let added = c.mutate(x => x.0, [Insert(("d", 5)), Put(("e", -1))])
  assert_true(
    !added.rebuilt && first.is_current() && added.inserted == ["d", "e"],
  )
  let delta = c.mutate(x => x.0, [Update(("a", 8)), Put(("d", 4)), Delete("b")])
  assert_true(
    delta.rebuilt && delta.updated == ["a", "d"] && delta.deleted == ["b"],
  )
  assert_true(
    delta.selected_before == 2 &&
    delta.selected_after == 2 &&
    !first.is_current(),
  )
  assert_true(total.bins()[0].sum == 12L && c.records() == [("a", 8), ("d", 4)])
}

///|
test "snapshot sync preserves existing ordering and reports key-based diff" {
  let c = @mooncrossfilter.Cube::new([("a", 1), ("b", 2), ("c", 3)])
  let before = c.cohort()
  let incoming = [("d", 9), ("b", 4), ("a", 1)]
  let r = c.sync(x => x.0, incoming, (x, y) => x == y)
  assert_true(r.deleted == ["c"] && r.inserted == ["d"] && r.updated == ["b"])
  assert_true(c.records() == [("a", 1), ("b", 4), ("d", 9)])
  let diff = before.diff_rows(c.cohort(), r => r.0, (x, y) => x == y)
  assert_true(diff.unchanged == 1 && diff.inserted == [("d", 9)])
  assert_true(
    diff.removed == [("c", 3)] && diff.updated == [(("b", 2), ("b", 4))],
  )
  let second = c.sync(x => x.0, incoming, (x, y) => x == y)
  assert_true(!second.rebuilt && second.updated.is_empty())
}

///|
test "ambiguous business identities rejected on either side" {
  let a = @mooncrossfilter.Cube::new(["x", "x"])
  let b = @mooncrossfilter.Cube::new(["x"])
  let bad = try {
    let _ = a.mutate(x => x, [])
    false
  } catch {
    _ => true
  }
  assert_true(bad)
  let res = try {
    let _ = b.sync(x => x, ["a", "a"], (x, y) => x == y)
    false
  } catch {
    _ => true
  }
  assert_true(res && b.records() == ["x"])
  for pair in [(a, b), (b, a)] {
    let failed = try {
      let _ = pair.0
        .cohort()
        .diff_rows(pair.1.cohort(), x => x, (x, y) => x == y)
      false
    } catch {
      _ => true
    }
    assert_true(failed)
  }
}
