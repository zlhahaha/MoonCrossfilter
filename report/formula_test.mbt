///|
test "weighted rates, zero denominators and dependent metrics" {
  let f = @report.Frame::new([
    ("sales", Numbers([Some(6.0), Some(-4.0), None])),
    ("qty", Numbers([Some(2.0), Some(0.0), Some(4.0)])),
  ])
  let g = f.derive_many([
    ("unit", Ratio(Field("sales"), Field("qty"))),
    ("filled", Fallback(Field("unit"), Constant(0.0))),
    ("diff", Minus(Field("sales"), Times(Field("qty"), Constant(2.0)))),
    ("change", ChangeFrom(Field("sales"), Field("qty"))),
    ("size", Root(Plus(Absolute(Field("sales")), Constant(3.0)))),
    ("reverse", Negative(Field("sales"))),
    ("clipped", Bound(Field("reverse"), -1.0, 1.0)),
    ("smaller", Smaller(Field("sales"), Field("qty"))),
    ("larger", Larger(Field("sales"), Field("qty"))),
  ])
  assert_true(g.values("unit") == [Some(3.0), None, None])
  assert_true(g.values("filled") == [Some(3.0), Some(0.0), Some(0.0)])
  assert_true(g.values("clipped") == [Some(-1.0), Some(1.0), None])
  assert_true(
    g.values("change")[0] == Some(2.0) && g.values("size")[0] == Some(3.0),
  )
  assert_true(f.columns().length() == 2)
  let b = f.band(
    "sales",
    "band",
    [-4.0, 5.0],
    ["low", "mid", "high"],
    missing="missing",
  )
  assert_true(b.keys("band") == ["high", "mid", "missing"])
  assert_true(
    f.rescale("sales", "r").values("r") == [Some(1.0), Some(0.0), None],
  )
}

///|
test "finite arithmetic and invalid formulas" {
  let f = @report.Frame::new([("x", Numbers([Some(-1.0), Some(1.0)]))])
  assert_true(f.derive_metric("s", Root(Field("x"))).values("s")[0] == None)
  let mut term : @report.Formula = Field("x")
  for _ in 0..<130 {
    term = Negative(term)
  }
  let invalid = try {
    let _ = f.derive_metric("bad", term)
    false
  } catch {
    _ => true
  }
  assert_true(invalid)
  let overflow = f.derive_metric(
    "huge",
    Times(Constant(1.0e300), Constant(1.0e300)),
  )
  assert_true(overflow.values("huge") == [None, None])
}
