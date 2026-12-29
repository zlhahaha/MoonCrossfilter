///|
test "duplicate-aware quantile conventions and Tukey fences" {
  let c = @mooncrossfilter.Cube::new([-100, 1, 2, 2, 2, 3, 3, 3, 4, 100])
  c.number("n", x => x)
  let tracked = c.distribution(x => x.to_int64())
  let v = c.group(_ => "all", measure=x => x.to_int64())
  let d = tracked.value()
  assert_true(d.count() == 10 && d.distinct() == 6)
  assert_true(d.between(2L, 4L) == 6 && d.between(4L, 2L) == 0)
  assert_true(d.nth(-1) == None && d.nth(10) == None)
  assert_true(d.rank(2L) == 2 && d.frequency(2L) == 3)
  assert_true(d.modes() == [2L, 3L] && d.cdf(2L) == Some(0.5))
  assert_true(d.quantile(0.5) == Some(2.5) && d.nearest(0.5) == Some(2L))
  assert_true(d.nearest(0.0) == Some(-100L) && d.nearest(1.1) == None)
  assert_true(d.quantile(-0.1) == None && d.quantile(1.0) == Some(100.0))
  let box = d.box_plot().unwrap()
  assert_true(box.low == 1L && box.high == 4L && box.median == 2.5)
  assert_true(box.lower_outliers == 1 && box.upper_outliers == 1)
  assert_true(d.trimmed_mean(0.3) == Some(2.5) && d.trimmed_mean(0.5) == None)
  ignore(c.select("n", Range(1, 4)))
  assert_true(v.distribution("all").unwrap().count() == 7)
  assert_true(tracked.value().count() == 7 && d.count() == 10)
  c.replace([])
  let e = tracked.value()
  assert_true(
    e.cdf(0L) == None && e.box_plot() is None && e.quantile(0.0) == None,
  )
}

///|
test "nearest rank inverts the empirical CDF at every observed boundary" {
  let rows = Array::makei(100, i => i + 1)
  let d = @mooncrossfilter.Cube::new(rows)
    .distribution(x => x.to_int64())
    .value()
  assert_eq(d.nearest(0.07), Some(7L))
  assert_eq(d.nearest(0.07000000000000002), Some(8L))
  for x in rows {
    let value = x.to_int64()
    assert_eq(d.nearest(d.cdf(value).unwrap()), Some(value))
  }
}

///|
test "type seven hits exact knots before a large jump" {
  let rows = Array::makei(101, i => if i < 8 { 0L } else { 1000000000000000L })
  let d = @mooncrossfilter.Cube::new(rows).distribution(x => x).value()
  assert_eq(d.quantile(0.07), Some(0.0))
}

///|
test "trim exactly 29 observations instead of leaking a tail into the mean" {
  let rows = Array::makei(100, i => if i < 29 { -1000L } else { 0L })
  let d = @mooncrossfilter.Cube::new(rows).distribution(x => x).value()
  assert_eq(d.trimmed_mean(0.29), Some(0.0))
  assert_true(d.trimmed_mean(0.2899999999999999).unwrap() < 0.0)
}

///|
test "box plot distinguishes adjacent integer amounts beyond double precision" {
  let x = 9007199254740992L
  let rows = [x, x, x, x, x + 1L]
  let d = @mooncrossfilter.Cube::new(rows).distribution(x => x).value()
  let box = d.box_plot().unwrap()
  assert_eq(box.upper_outliers, 1)
  assert_eq(box.high, x)
}

///|
test "integer central estimates retain the residual of opposite large values" {
  let rows = [-9007199254740992L, 9007199254740993L]
  let d = @mooncrossfilter.Cube::new(rows).distribution(x => x).value()
  assert_eq(d.quantile(0.5), Some(0.5))
  assert_eq(d.box_plot().unwrap().median, 0.5)
  assert_eq(d.trimmed_mean(0.0), Some(0.5))
}

///|
test "both Tukey fences include exact ties and count observations outside" {
  let xs = [-4L, -3L, 0L, 0L, 1L, 2L, 2L, 5L, 6L]
  let d = @mooncrossfilter.Cube::new(xs).distribution(x => x).value()
  let b = d.box_plot().unwrap()
  assert_eq((b.low, b.high), (-3L, 5L))
  assert_eq((b.lower_outliers, b.upper_outliers), (1, 1))
  let single = @mooncrossfilter.Cube::new([7L]).distribution(x => x).value()
  assert_eq(single.quantile(0.13), Some(7.0))
  assert_eq(single.box_plot().unwrap().high, 7L)
  let ties = @mooncrossfilter.Cube::new([7L, 7L]).distribution(x => x).value()
  assert_eq(ties.quantile(0.13), Some(7.0))
}

///|
test "all inverse CDF boundaries including ties after each filter" {
  let cube = @mooncrossfilter.Cube::new(Array::makei(257, i => i))
  cube.number("id", i => i)
  let live = cube.distribution(i => (i / 3).to_int64())
  for n in 1..<=257 {
    ignore(cube.select("id", Below(n)))
    let d = live.value()
    for i in 0..<n {
      let key = (i / 3).to_int64()
      let p = (i + 1).to_double() / n.to_double()
      assert_eq(d.nearest(p), Some(key))
      if n > 1 {
        assert_eq(
          d.quantile(i.to_double() / (n - 1).to_double()),
          Some(key.to_double()),
        )
      }
    }
  }
}
