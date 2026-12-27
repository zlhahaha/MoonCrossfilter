///|
test "switch dimensions in one transaction" {
  let c = @mooncrossfilter.Cube::new([1, 2, 3, 4])
  c.number("x", x => x)
  c.category("p", x => if x % 2 == 0 { "even" } else { "odd" })
  let first = c.select("x", Range(2, 4))
  assert_true(first.exited == 2 && c.count() == 2)
  let d = c.apply([("x", Any), ("p", OneOf(["even", "even"]))])
  assert_true(d.touched == 3 && d.entered == 1 && d.exited == 1)
  assert_true(c.records() == [2, 4])
  assert_true(c.records(ignore=["p"]) == [1, 2, 3, 4])
  assert_true(c.reset().entered == 2)
}
