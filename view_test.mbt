///|
test "linked charts can ignore one or multiple filters" {
  let c = @mooncrossfilter.Cube::new([("A", 1), ("B", 2), ("A", 3)])
  c.category("city", r => r.0)
  c.number("day", r => r.1)
  let cities = c.group(r => r.0, measure=r => r.1.to_int64(), ignore=["city"])
  ignore(c.apply([("city", OneOf(["B"])), ("day", Range(2, 4))]))
  let selected = c.group(r => r.0)
  let all = c.group(_ => "*", ignore=["day", "city"])
  assert_true(cities.get("A").unwrap().sum == 3L)
  assert_true(selected.get("A").unwrap().count == 0)
  assert_true(selected.get("?") == None)
  assert_true(selected.bins(include_empty=false).length() == 1)
  let snapshot = cities.bins()
  ignore(c.reset())
  assert_true(snapshot[0].sum == 3L && cities.bins()[0].sum == 4L)
  assert_true(all.get("*").unwrap().count == 3)
}
