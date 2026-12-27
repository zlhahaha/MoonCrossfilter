///|
test "null, one-sided ranges and overlapping unions" {
  let c = @mooncrossfilter.Cube::new([
    None,
    Some(-5),
    Some(1),
    Some(0),
    Some(1),
    Some(8),
  ])
  c.optional_number("n", x => x)
  assert_true(c.select("n", Missing).exited == 5)
  assert_true(c.select("n", Present).touched == 6)
  let ranges = [(8, 9), (0, 1), (0, 2), (2, 2)]
  ignore(c.select("n", Windows(ranges)))
  ranges.clear()
  c.append([Some(8), None])
  assert_true(c.count() == 5)
  assert_true(c.select("n", Windows([(0, 2), (1, 9)])).touched == 0)
  assert_true(c.select("n", AtLeast(1)).exited == 1)
  assert_true(c.select("n", Below(0)).touched == 5)
  c.replace([None, Some(-1), Some(0)])
  assert_true(c.records() == [Some(-1)])
  let invalid = try {
    ignore(c.select("n", Windows([(2, 1)])))
    false
  } catch {
    _ => true
  }
  assert_true(invalid && c.count() == 1)
}
