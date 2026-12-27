///|
test "duplicate extremes, negative weights and empty groups" {
  let a = Acc::empty()
  for x in [-9L, 3L, 3L] {
    a.adjust(x, 1)
  }
  assert_true(a.snapshot("").mean() == Some(-1.0))
  a.adjust(3L, -1)
  assert_true(a.snapshot("").max == Some(3L))
  a.adjust(3L, -1)
  assert_true(a.snapshot("").max == Some(-9L))
  a.adjust(-9L, -1)
  let b = a.snapshot("")
  assert_true(b.mean() == None && b.min == None && b.sum == 0L)
}
