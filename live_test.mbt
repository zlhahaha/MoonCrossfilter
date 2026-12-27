///|
test "custom reduction sees final membership once per batch" {
  let c = @mooncrossfilter.Cube::new([1, 2, 3])
  c.number("a", x => x)
  c.number("b", x => x)
  let mut calls = 0
  let squares = c.reduce(
    () => 0,
    (s, x) => {
      calls += 1
      s + x * x
    },
    (s, x) => {
      calls += 1
      s - x * x
    },
    s => s,
  )
  assert_true(squares.value() == 14 && calls == 3)
  ignore(c.apply([("a", Below(3)), ("b", AtLeast(2))]))
  assert_true(squares.value() == 4 && calls == 5)
  ignore(c.apply([("a", AtLeast(2)), ("b", Below(3))]))
  assert_true(calls == 5)
  c.replace([2, 2, 3])
  assert_true(squares.value() == 8 && squares.active())
  let other = @mooncrossfilter.Cube::new([1])
  assert_true(!other.unsubscribe(squares))
  assert_true(c.unsubscribe(squares) && !squares.active())
  ignore(c.reset())
  assert_true(squares.value() == 8)
}

///|
test "exact tag and distinct counts survive retraction" {
  let c = @mooncrossfilter.Cube::new([["x", "x"], ["x", "y"], ["z"]])
  c.tags("t", x => x)
  let distinct = c.distinct(x => x[0])
  let freq = c.tag_counts(x => x)
  let saved = freq.value()
  assert_true(saved["x"] == 2 && distinct.value() == 2)
  ignore(c.select("t", OneOf(["y"])))
  assert_true(freq.value()["x"] == 1 && distinct.value() == 1)
  assert_true(!freq.value().contains("z") && saved.contains("z"))
  ignore(c.reset())
  assert_true(distinct.value() == 2 && c.unsubscribe(freq))
}
