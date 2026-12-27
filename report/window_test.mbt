///|
test "window sort preserves row positions and isolates partition edges" {
  let f = @report.Frame::new([
    ("g", Labels(["a", "b", "a", "a", "b"])),
    ("t", Numbers([Some(3.0), Some(2.0), Some(1.0), Some(2.0), Some(1.0)])),
    ("v", Numbers([Some(6.0), None, Some(2.0), None, Some(9.0)])),
  ])
  let w = f.window(["g"], [@report.sort_key("t")])
  let r = w.compute([
    ("prev", Lag("v", 1)),
    ("next", Lead("v", 1)),
    ("mean", MovingMean("v", 3, 2)),
    ("sum", MovingTotal("v", 2, 1)),
    ("n", MovingCount("v", 1)),
    ("cum", RunningTotal("v")),
    ("pct", Proportion("v")),
    ("z", StandardScore("v")),
    ("ff", ForwardFill("v")),
    ("bf", BackwardFill("v")),
    ("mid", Interpolate("v")),
  ])
  assert_true(r.values("prev") == [None, Some(9.0), None, Some(2.0), None])
  assert_true(r.values("next")[3] == Some(6.0))
  assert_true(r.values("mean") == [Some(4.0), None, None, None, None])
  assert_true(
    r.values("sum")[0] == Some(6.0) && r.values("cum")[0] == Some(8.0),
  )
  assert_true(
    r.values("pct")[0] == Some(0.75) && r.values("z")[2] == Some(-1.0),
  )
  assert_true(r.values("ff")[3] == Some(2.0) && r.values("bf")[3] == Some(6.0))
  assert_true(r.values("mid")[3] == Some(4.0) && r.values("mid")[1] == None)
  assert_true(r.values("n")[1] == Some(0.0))
}

///|
test "ranking considers peer groups and singleton partitions" {
  let f = @report.Frame::new([
    ("g", Labels(["a", "a", "a", "b"])),
    ("v", Numbers([Some(1.0), Some(1.0), Some(2.0), Some(0.0)])),
  ])
  let w = f.window(["g"], [@report.sort_key("v")])
  let r = w.compute([
    ("i", RowNumber),
    ("r", Rank),
    ("d", DenseRank),
    ("p", PercentRank),
    ("c", CumulativeFraction),
    ("s", Proportion("v")),
  ])
  assert_true(r.values("i")[1] == Some(2.0) && r.values("r")[1] == Some(1.0))
  assert_true(r.values("r")[2] == Some(3.0) && r.values("d")[2] == Some(2.0))
  assert_true(
    r.values("p")[3] == Some(0.0) && r.values("c")[1] == Some(2.0 / 3.0),
  )
  assert_true(r.values("s")[3] == None)
  let bad : Array[@report.Analytic] = [
    Lag("v", -1),
    MovingTotal("v", 2, 3),
    MovingCount("v", 0),
  ]
  for op in bad {
    let failed = try {
      let _ = w.compute([("x", op)])
      false
    } catch {
      _ => true
    }
    assert_true(failed)
  }
}
