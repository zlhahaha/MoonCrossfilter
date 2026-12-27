///|
test "partitioned top k, ties and explicit null placement" {
  let f = @report.Frame::new([
    ("g", Labels(["a", "b", "a", "a", "b"])),
    ("v", Numbers([Some(1.0), None, Some(3.0), Some(3.0), Some(2.0)])),
  ])
  let order = [@report.sort_key("v", descending=true)]
  assert_true(
    f.ordered(order).values("v") ==
    [Some(3.0), Some(3.0), Some(2.0), Some(1.0), None],
  )
  assert_true(
    f.ordered([@report.sort_key("v", nulls_first=true)]).values("v")[0] == None,
  )
  assert_true(f.top_each(["g"], order, 1, include_ties=true).length() == 3)
  assert_true(f.top_each(["g"], order, 0).length() == 0)
  assert_true(f.unique(["g"], order~).values("v") == [Some(3.0), Some(2.0)])
  let bad = try {
    let _ = f.unique([])
    false
  } catch {
    _ => true
  }
  assert_true(bad)
}

///|
test "composite joins preserve delimiter-bearing keys and reject duplicate targets" {
  let f = @report.Frame::new([
    ("a", Labels(["a:b", "a", "a", "other"])),
    ("b", Labels(["c", "b:c", "b:c", ""])),
    ("v", Numbers([Some(1.0), Some(2.0), Some(3.0), None])),
  ])
  let bad = try {
    let _ = f.lookup_metrics(f, ["a", "b"], [("v", "base")])
    false
  } catch {
    _ => true
  }
  assert_true(bad)
  let joined = f.lookup_metrics(f.page(0, 2), ["a", "b"], [("v", "base")])
  assert_true(joined.values("base") == [Some(1.0), Some(2.0), Some(2.0), None])
  assert_true(
    joined.ordered([@report.sort_key("a"), @report.sort_key("b")]).length() == 4,
  )
}
