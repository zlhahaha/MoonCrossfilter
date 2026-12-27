///|
test "cohorts compare source positions, not equal row values" {
  let c = @mooncrossfilter.Cube::new([1, 2, 2, 3])
  c.number("n", x => x)
  let a = c.scenario([("n", Below(3))])
  assert_true(
    c.count() == 4 && a.contains(1) && !a.contains(3) && !a.contains(-1),
  )
  c.append([4])
  ignore(c.select("n", AtLeast(2)))
  let b = c.cohort()
  assert_true(a.combine(b, Union).indices() == [0, 1, 2, 3, 4])
  assert_true(a.combine(b, Exclusive).rows() == [1, 3, 4])
  assert_true(a.combine(b, Difference).rows() == [1])
  assert_true(b.combine(a, Difference).rows() == [3, 4])
  let stats = a.overlap(b)
  assert_true(
    stats.retained == 2 &&
    stats.lost == 1 &&
    stats.gained == 2 &&
    stats.jaccard == Some(0.4),
  )
  assert_true(a.is_current())
  c.replace([1, 2])
  assert_true(!a.is_current() && a.combine(b, Intersection).rows() == [2, 2])
  let failed = try {
    let _ = a.combine(c.cohort(), Union)
    false
  } catch {
    _ => true
  }
  assert_true(failed)
}

///|
test "group comparison supports different datasets and absent groups" {
  let a = @mooncrossfilter.Cube::new([("A", 2), ("B", 4)]).cohort()
  let b = @mooncrossfilter.Cube::new([("B", 5), ("B", 7), ("C", 1)]).cohort()
  let diff = a.compare_groups(b, x => x.0, measure=x => x.1.to_int64())
  assert_true(diff[0].growth() == Some(-1.0) && diff[0].mean_change() == None)
  assert_true(
    diff[1].growth() == Some(1.0) && diff[1].mean_change() == Some(2.0),
  )
  assert_true(
    diff[2].growth() == None && diff[2].share_change() == Some(1.0 / 3.0),
  )
  let c = @mooncrossfilter.Cube::new([("X", 1)])
  c.replace([])
  let empty = c.cohort()
  assert_true(empty.overlap(empty).jaccard == None)
  assert_true(a.compare_groups(empty, x => x.0)[0].share_change() == None)
}
