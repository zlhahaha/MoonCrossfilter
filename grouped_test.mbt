///|
test "grouped reducers release empty groups and reinitialize" {
  let c = @mooncrossfilter.Cube::new([
    ("a", "u", 1, 1),
    ("a", "u", 1, 9),
    ("b", "v", 0, 0),
  ])
  c.number("n", r => r.3)
  let visitors = c.group_distinct(r => r.0, r => r.1)
  let rate = c.group_rate(r => r.0, r => (r.2.to_int64(), r.3.to_int64()))
  let pairs = c.group_moments(r => r.0, r => {
    Some((r.2.to_double(), r.3.to_double()))
  })
  let saved = rate.value()
  assert_true(
    saved[0].result.value() == Some(0.2) && saved[1].result.value() == None,
  )
  assert_true(visitors.value()[0].count == 2 && visitors.value()[0].result == 1)
  ignore(c.select("n", AtLeast(9)))
  assert_true(
    rate.value().length() == 1 && pairs.value()[0].result.count() == 1,
  )
  assert_true(visitors.value()[0].result == 1)
  ignore(c.reset())
  assert_true(saved[0].result.value() == rate.value()[0].result.value())
  assert_true(pairs.value()[0].result.means() == Some((1.0, 5.0)))
}

///|
test "competition and dense ranks keep complete ties" {
  let c = @mooncrossfilter.Cube::new(["c", "b", "a", "a", "b"])
  let freq = c.group_reduce(x => x, () => 0, (s, _) => s + 1, (s, _) => s - 1, s =>
    s)
  let groups = freq.value()
  let desc = (a : Int32, b : Int32) => b.compare(a)
  let ranks = @mooncrossfilter.rank_groups(groups, desc)
  assert_true(ranks[2].rank == 3 && ranks[2].dense_rank == 2)
  assert_true(
    @mooncrossfilter.rank_groups(groups, desc, limit=1, include_ties=true).length() ==
    2,
  )
  assert_true(@mooncrossfilter.rank_groups(groups, desc, limit=0).is_empty())
}
