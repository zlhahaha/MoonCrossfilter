///|
test "sliding totals recover after overflowing values have left the window" {
  let frame = @report.Frame::new([
    ("x", Numbers([Some(1.0e308), Some(1.0e308), Some(3.0), Some(4.0)])),
  ])
  let xs = frame
    .window([], [])
    .compute([("sum", MovingTotal("x", 2, 1))])
    .values("sum")
  let means = frame
    .window([], [])
    .compute([("m", MovingMean("x", 2, 1))])
    .values("m")
  assert_true(means[1] == Some(1.0e308) && means[3] == Some(3.5))
  assert_true(xs[1] == None && xs[3] == Some(7.0))
}
