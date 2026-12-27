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
