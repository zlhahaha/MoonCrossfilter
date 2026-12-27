///|
test "sparse margins and zero-sum groups are distinct from missing cells" {
  let c = @mooncrossfilter.Cube::new([
    ("a", "x", 2),
    ("a", "y", -2),
    ("b", "x", 1),
    ("b", "x", 3),
  ])
  c.number("amount", r => r.2)
  let table = c.pivot(r => r.0, r => r.1, measure=r => r.2.to_int64())
  let p = table.value()
  assert_true(p.entries().length() == 3 && p.total().sum == 4L)
  assert_true(p.row_keys() == ["a", "b"] && p.column_keys() == ["x", "y"])
  assert_true(p.cell("b", "y") == None && p.cell("c", "x") == None)
  assert_true(p.share("b", "y", ByRow) == Some(0.0))
  assert_true(p.share("a", "y", ByColumn) == Some(1.0))
  assert_true(p.share("b", "x", Overall) == Some(0.5))
  assert_true(p.share("c", "x", ByRow) == None)
  assert_true(p.sum_share("a", "y", ByRow) == None)
  assert_true(p.sum_share("b", "y", Overall) == Some(0.0))
  assert_true(p.sum_share("a", "y", Overall) == Some(-0.5))
  assert_true(p.expected("b", "y") == Some(0.5))
  assert_true(p.lift("b", "y") == Some(0.0) && p.lift("a", "y") == Some(2.0))
  assert_true(p.lift("c", "x") == None && p.expected("a", "z") == None)
  ignore(c.select("amount", AtLeast(3)))
  assert_true(
    table.value().entries().length() == 1 && p.entries().length() == 3,
  )
  ignore(c.select("amount", Missing))
  assert_true(table.value().share("a", "x", Overall) == None)
  c.replace([("a:b", "c", 1), ("a", "b:c", 2)])
  ignore(c.reset())
  assert_true(table.value().entries().length() == 2)
}
