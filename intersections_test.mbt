///|
test "exact membership patterns include empty rows and avoid label collisions" {
  let c = @mooncrossfilter.Cube::new([0, 1, 2, 3, 4, 5, 6, 7])
  c.number("x", x => x)
  let groups = c.segments([
    ("a", Matches("x", Below(5))),
    ("b", Matches("x", Range(2, 6))),
    ("c", Matches("x", Range(3, 7))),
  ])
  let patterns = groups.intersections()
  assert_true(patterns.length() == 6 && patterns[0].members == ["a"])
  assert_true(
    patterns[1].members == ["a", "b", "c"] && patterns[1].fraction == 0.25,
  )
  assert_true(groups.intersections(minimum=2).length() == 2)
  assert_true(groups.intersections(include_empty=false).length() == 5)
  let ordered = groups.allocate(["a", "b", "c"])
  assert_true(
    ordered.map(p => p.claimed) == [5, 1, 1] && ordered[2].remaining == 1,
  )
  for invalid in [["a", "a"], ["missing"]] {
    let bad = try {
      let _ = groups.allocate(invalid)
      false
    } catch {
      _ => true
    }
    assert_true(bad)
  }
  let many : Array[(String, @mooncrossfilter.Rule)] = Array::makei(80, i => {
    (i.to_string(), Every([]))
  })
  assert_true(c.segments(many).intersections()[0].members.length() == 80)
  c.replace([])
  assert_true(c.segments(many).intersections().is_empty())
}
