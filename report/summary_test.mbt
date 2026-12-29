///|
test "weighted summaries use valid pairs and interpolate within partitions" {
  let f = @report.Frame::new([
    ("g", Labels(["a", "a", "a", "b"])),
    ("k", Labels(["x", "y", "y", "z"])),
    ("x", Numbers([Some(2.0), Some(4.0), None, Some(5.0)])),
    ("w", Numbers([Some(1.0), Some(3.0), Some(100.0), Some(0.0)])),
  ])
  let s = f.summarize(["g"], [
    ("size", Rows),
    ("keys", DistinctLabels("k")),
    ("valid", Observations("x")),
    ("missing", Missing("x")),
    ("sum", Total("x")),
    ("mean", Average("x")),
    ("lo", Smallest("x")),
    ("hi", Largest("x")),
    ("variance", Variance("x", true)),
    ("q", Quantile("x", 0.25)),
    ("r", Correlation("x", "w")),
    ("weighted", WeightedMean("x", "w")),
  ])
  assert_true(s.values("weighted") == [Some(3.5), None])
  assert_true(s.values("q") == [Some(2.5), Some(5.0)])
  assert_true(s.values("variance") == [Some(2.0), None])
  assert_true(s.values("keys") == [Some(2.0), Some(1.0)])
  assert_true(s.values("missing") == [Some(1.0), Some(0.0)])
  assert_true(s.values("sum") == [Some(6.0), Some(5.0)])
  let empty = f
    .page(0, 0)
    .summarize([], [
      ("n", Rows),
      ("mean", Average("x")),
      ("q", Quantile("x", 1.0)),
    ])
  assert_true(empty.values("n") == [Some(0.0)] && empty.values("q") == [None])
}

///|
test "long and wide reshape round trip nulls and fail on duplicate coordinates" {
  let f = @report.Frame::new([
    ("g", Labels(["a", "b"])),
    ("x", Numbers([Some(1.0), None])),
    ("y", Numbers([Some(2.0), Some(3.0)])),
  ])
  let long = f.longer(["g"], ["x", "y"])
  let wide = long.wider(["g"], "metric", "value")
  assert_true(wide.json() == f.json())
  let partial = f.longer(["g"], ["x", "y"], skip_missing=true)
  assert_true(partial.length() == 3)
  let spread = partial.wider(["g"], "metric", "value", domain=["y", "z"])
  assert_true(spread.values("z") == [None, None])
  let duplicate = long.stack(long.project(["value", "g", "metric"]))
  let bad = try {
    let _ = duplicate.wider(["g"], "metric", "value")
    false
  } catch {
    _ => true
  }
  assert_true(bad)
  let limited = try {
    let _ = long.wider(["g"], "metric", "value", max_cells=1)
    false
  } catch {
    _ => true
  }
  assert_true(limited)
}

///|
test "report quantile lands on observation eight of 101 at seven percent" {
  let values = Array::makei(101, i => Some(if i < 8 { 0.0 } else { 1.0e200 }))
  let frame = @report.Frame::new([("x", Numbers(values))])
  assert_eq(frame.summarize([], [("q", Quantile("x", 0.07))]).values("q"), [
    Some(0.0),
  ])
}
