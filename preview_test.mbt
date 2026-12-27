///|
test "preview does not run reducers or change constraints" {
  let c = @mooncrossfilter.Cube::new([1, 2, 3, 4, 5])
  c.number("x", x => x)
  c.number("y", x => x)
  ignore(c.select("x", Below(4)))
  let mut calls = 0
  let count = c.reduce(
    () => 0,
    (n, _) => {
      calls += 1
      n + 1
    },
    (n, _) => {
      calls += 1
      n - 1
    },
    n => n,
  )
  let edits : Array[(String, @mooncrossfilter.Filter)] = [
    ("x", Any),
    ("y", AtLeast(3)),
  ]
  let p = c.preview(edits)
  assert_true(p.before == 3 && p.after == 3)
  assert_true(p.exited == [0, 1] && p.entered == [3, 4])
  let alt = c.preview(edits, ignore=["x"])
  assert_true(alt.before == 5 && alt.after == 3)
  assert_true(calls == 3 && count.value() == 3 && c.records() == [1, 2, 3])
  assert_true(c.apply(edits).touched == p.touched && calls == 7)
}

///|
test "relaxations include shared blockers exactly once" {
  let c = @mooncrossfilter.Cube::new([1, 2, 3, 4, 5, 6])
  c.number("a", x => x)
  c.number("b", x => x)
  c.number("c", x => x)
  ignore(c.apply([("a", Below(3)), ("b", AtLeast(5))]))
  let impacts = c.impacts()
  assert_true(
    impacts[0].rejected == 4 && impacts[1].recovered == 2 && !impacts[2].active,
  )
  assert_true(c.relaxations(0).is_empty() && c.relaxations(1).length() == 2)
  let fixes = c.relaxations(2)
  assert_true(
    fixes[2].clear == ["a", "b"] &&
    fixes[2].direct == 2 &&
    fixes[2].recovered == 6,
  )
  assert_true(c.relaxations(2, candidate_limit=1).length() == 1)
}
