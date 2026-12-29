///|
test "standard scores use the same centered observations as report variance" {
  let f = @report.Frame::new([
    ("v", Numbers([Some(1.0e16), None, Some(1.0e16 + 2.0)])),
  ])
  let s = f.summarize([], [("v", Variance("v", false))])
  assert_eq(s.values("v"), [Some(1.0)])
  let z = f.window([], []).compute([("z", StandardScore("v"))])
  assert_eq(z.values("z"), [Some(-1.0), None, Some(1.0)])
}

///|
test "rescaling either axis keeps standard scores and correlation" {
  let f = @report.Frame::new([
    ("x", Numbers([Some(-1.0e300), Some(1.0e300)])),
    ("y", Numbers([Some(1.0e-300), Some(-1.0e-300)])),
  ])
  let z = f
    .window([], [])
    .compute([("a", StandardScore("x")), ("b", StandardScore("y"))])
  assert_eq(z.values("a"), [Some(-1.0), Some(1.0)])
  assert_eq(z.values("b"), [Some(1.0), Some(-1.0)])
  let s = f.summarize([], [("r", Correlation("x", "y"))])
  assert_true((s.values("r")[0].unwrap() + 1.0).abs() < 1.0e-12)
}
