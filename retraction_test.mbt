///|
test "filtering a large outlier leaves the same trend as a fresh sample" {
  let cube = @mooncrossfilter.Cube::new([1, 2, 3, 1000000000])
  cube.number("n", x => x)
  let points = (x : Int32) => Some((x.to_double(), 2.0 * x.to_double() + 1.0))
  let stats = cube.moments(points)
  let groups = cube.group_moments(_ => "A", points)
  ignore(cube.select("n", Below(10)))
  for m in [stats.value(), groups.value()[0].result] {
    assert_true(m.variances(sample=true) == Some((1.0, 4.0)))
    assert_true(m.trend().unwrap().predict(4.0) == 9.0)
  }
}

///|
test "rebasing after repeated removals retains duplicates and omitted counts" {
  let c = @mooncrossfilter.Cube::new([1, 2, 2, 3, 1000000000, -1])
  c.number("n", i => i)
  let stats = c.moments(i => {
    if i < 0 {
      None
    } else {
      Some((i.to_double(), i.to_double()))
    }
  })
  for _ in 0..<5 {
    ignore(c.select("n", Below(4)))
    let m = stats.value()
    assert_true(m.omitted() == 1 && m.count() == 4)
    assert_true(m.means() == Some((2.0, 2.0)))
    assert_true(m.variances() == Some((0.5, 0.5)))
    ignore(c.select("n", Range(0, 0)))
    assert_true(stats.value().count() == 0 && stats.value().omitted() == 0)
    ignore(c.reset())
  }
}
