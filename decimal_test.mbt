///|
test "fractional endpoints and non-finite measurements" {
  let zero = 0.0
  let c = @mooncrossfilter.Cube::new([
    0.25,
    0.5,
    1.0,
    1.25,
    -3.0,
    zero / zero,
    1.0 / zero,
  ])
  c.decimal("x", x => Some(x))
  ignore(c.select("x", Interval(Some(0.25), Some(1.25))))
  assert_true(c.records() == [0.25, 0.5, 1.0])
  let saved = @mooncrossfilter.Bookmark::decode(c.bookmark().encode())
  ignore(c.select("x", Interval(None, Some(0.5))))
  assert_true(c.ordered("x", 0, 1)[0].value == Some(-3.0))
  ignore(c.select("x", Interval(Some(1.0), None)))
  c.append([0.5, 1.75, 2.5])
  assert_true(c.count() == 4 && c.audit() == None)
  ignore(c.restore(saved))
  c.append([1.25])
  assert_true(c.count() == 4)
  ignore(c.select("x", Missing))
  assert_true(c.count() == 2)
  for bounds in [(3.0, 2.0), (zero / zero, 0.0)] {
    let failed = try {
      let _ = c.select("x", Interval(Some(bounds.0), Some(bounds.1)))
      false
    } catch {
      _ => true
    }
    assert_true(failed && c.count() == 2)
  }
}
