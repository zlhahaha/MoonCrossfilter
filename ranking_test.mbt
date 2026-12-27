///|
test "bounded ranks with ties, empty keys and negative totals" {
  let c = @mooncrossfilter.Cube::new([
    ("z", 7),
    ("b", -1),
    ("a", -1),
    ("b", -2),
    ("x", 2),
  ])
  c.number("n", r => r.1)
  let v = c.group(r => r.0, measure=r => r.1.to_int64())
  assert_true(v.top(2).map(b => b.key) == ["b", "a"])
  assert_true(v.top(1, by=Maximum)[0].key == "z")
  assert_true(v.top(1, by=Minimum, ascending=true)[0].key == "b")
  ignore(c.select("n", Range(-5, 0)))
  assert_true(v.top(10, by=Sum).map(b => b.key) == ["a", "b"])
  assert_true(v.top(0).is_empty())
}
