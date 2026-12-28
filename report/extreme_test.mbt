///|
test "partition shares remain finite when the partition sum overflows" {
  let f = @report.Frame::new([
    ("x", Numbers([Some(1.0e308), Some(1.0e308), None])),
  ])
  let p = f.window([], []).compute([("p", Proportion("x"))])
  assert_eq(p.values("p"), [Some(0.5), Some(0.5), None])
}

///|
test "relative changes with opposite signs use the absolute baseline" {
  let f = @report.Frame::new([
    ("x", Numbers([Some(1.0e308), Some(-1.0e308)])),
    ("y", Numbers([Some(-1.0e308), Some(1.0e308)])),
  ])
  let g = f.derive_many([("c", ChangeFrom(Field("x"), Field("y")))])
  assert_eq(g.values("c"), [Some(2.0), Some(-2.0)])
}

///|
test "weighted means survive product overflow and underflow" {
  for x in [1.0e308, 1.0e-200, 1.0e-320] {
    let f = @report.Frame::new([
      ("x", Numbers([Some(x), Some(x), Some(-1.0e308), None])),
      ("w", Numbers([Some(x), Some(x), Some(0.0), Some(1.0e308)])),
    ])
    assert_eq(f.summarize([], [("m", WeightedMean("x", "w"))]).values("m"), [
      Some(x),
    ])
  }
}

///|
test "oppositely scaled observations contribute equally to weighted totals" {
  let f = @report.Frame::new([
    ("x", Numbers([Some(0x1.0p800), Some(0x1.0p-800)])),
    ("w", Numbers([Some(0x1.0p-800), Some(0x1.0p800)])),
  ])
  assert_eq(f.summarize([], [("m", WeightedMean("x", "w"))]).values("m"), [
    Some(0x1.0p-799),
  ])
}
