///|
test "ragged rollup keeps direct records separate from children" {
  let c = @mooncrossfilter.Cube::new([
    ([], 1),
    (["a"], 2),
    (["a", "x"], 3),
    (["a", "y"], 4),
    (["b", "x"], 5),
  ])
  c.number("n", r => r.1)
  let tree = c.rollup(r => r.0, measure=r => r.1.to_int64())
  let old = tree.value()
  assert_true(old.direct().count == 1 && old.total().sum == 15L)
  let a = old.find(["a"]).unwrap()
  assert_true(a.direct().sum == 2L && a.total().sum == 9L)
  assert_true(a.children().map(x => x.key) == ["x", "y"])
  assert_true(
    old.drill((p, _) => p == ["a"]).map(r => r.path) ==
    [["a"], ["a", "x"], ["a", "y"], ["b"]],
  )
  let chain = old.breadcrumb(["a", "x"]).unwrap()
  assert_true(chain.map(b => b.sum) == [15L, 9L, 3L])
  assert_true(old.breadcrumb(["a", "z"]) is None)
  ignore(c.select("n", Below(4)))
  assert_true(tree.value().find(["b"]) is None)
  assert_true(tree.value().find(["a", "y"]) is None)
  assert_true(old.leaves().length() == 5)
  c.replace([([""], 4), (["", ""], 2)])
  assert_true(tree.value().leaves().length() == 1)
  ignore(c.reset())
  assert_true(tree.value().total().sum == 6L)
}
