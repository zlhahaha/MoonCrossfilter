///|
test "snapshot adapters preserve missing groups, tails and labels" {
  let c = @cf.Cube::new([("a", 1), ("b", 3), ("a", 5)])
  c.number("x", r => r.1)
  let v = c.group(r => r.0, measure=r => r.1.to_int64())
  let p = c.pivot(r => r.0, r => r.1.to_string())
  let h = c.histogram(@cf.Buckets::new([2, 4]), r => Some(r.1))
  let s = c.series(@cf.Timeline::new(0, 2, 3), r => r.1)
  let old = c.cohort()
  ignore(c.select("x", Below(3)))
  assert_true(@report.Frame::bins(v.bins()).values("mean") == [Some(1.0), None])
  assert_true(@report.Frame::pivot(p.value()).keys("column") == ["1"])
  assert_true(
    @report.Frame::histogram(h.value()).values("lower") ==
    [None, Some(2.0), Some(4.0)],
  )
  assert_true(
    @report.Frame::windows(s.value().points()).values("count") ==
    [Some(1.0), Some(0.0), Some(0.0)],
  )
  let pairs = old.compare_groups(c.cohort(), r => r.0)
  assert_true(
    @report.Frame::comparisons(pairs).values("growth") ==
    [Some(-0.5), Some(-1.0)],
  )
}

///|
fn rejects(work : () -> Unit raise @report.ReportError) -> Bool {
  try {
    work()
    false
  } catch {
    _ => true
  }
}

///|
test "invalid formulas, partitions, shapes and joins fail before returning a frame" {
  let f = @report.Frame::new([
    ("n", Numbers([Some(2.0), None, None])),
    ("g", Labels(["a", "b", "c"])),
  ])
  let infinity = 1.0 / 0.0
  assert_true(
    rejects(() => ignore(@report.Frame::new([("n", Numbers([Some(infinity)]))]))),
  )
  assert_true(
    rejects(() => {
      ignore(@report.Frame::new([("x", Labels([])), ("x", Labels([]))]))
    }),
  )
  assert_true(rejects(() => ignore(f.window(["g", "g"], []))))
  assert_true(rejects(() => ignore(f.lookup_metrics(f, [], []))))
  assert_true(rejects(() => ignore(f.derive_metric("x", Constant(infinity)))))
  assert_true(
    rejects(() => ignore(f.derive_metric("x", Bound(Field("n"), 2.0, 1.0)))),
  )
  assert_true(
    rejects(() => ignore(f.band("n", "x", [1.0], ["a"], missing="?"))),
  )
  assert_true(
    rejects(() => {
      ignore(f.band("n", "x", [1.0, 1.0], ["a", "b", "c"], missing="?"))
    }),
  )
  assert_true(rejects(() => ignore(f.rescale("n", "x", low=5.0, high=1.0))))
  assert_true(rejects(() => ignore(f.longer([], []))))
  assert_true(rejects(() => ignore(f.longer([], ["n", "n"]))))
  assert_true(rejects(() => ignore(f.wider([], "g", "n", domain=["a", "a"]))))
  assert_true(rejects(() => ignore(f.wider(["g"], "g", "n", domain=["g"]))))
  assert_true(rejects(() => ignore(f.project(["g"]).stack(f))))
  assert_true(
    rejects(() => {
      ignore(
        f.stack(@report.Frame::new([("n", Labels([])), ("g", Labels([]))])),
      )
    }),
  )
  assert_true(rejects(() => ignore(f.summarize([], []))))
  assert_true(
    rejects(() => ignore(f.summarize([], [("q", Quantile("n", 1.5))]))),
  )
  assert_true(f.rescale("n", "x").values("x")[0] == Some(0.5))
  assert_true(f.ordered([@report.sort_key("n")]).length() == 3)
  assert_true(
    f.window([], []).compute([("lag", Lag("n", 4))]).values("lag") ==
    [None, None, None],
  )
  let g = @report.Frame::new([("x", Numbers([Some(-1.0e308), Some(1.0e308)]))])
  assert_true(g.rescale("x", "y").values("y") == [Some(0.0), Some(1.0)])
  assert_true(
    g.summarize([], [("m", WeightedMean("x", "x"))]).values("m") == [None],
  )
}
