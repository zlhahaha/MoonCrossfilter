///|
test "disjoint numeric windows skip their gap and include duplicate endpoints" {
  let index : Index[Int32] = Numbers(x => Some(x.to_double()), {
    sorted: [],
    missing: [],
  })
  index.ingest([5, 1, 1, 3, 4, 6], 0)
  let a : Axis[Int32] = { bit: 1UL, index, current: Range(1, 2), }
  a.validate("n", Range(5, 6))
  let ids = []
  a.delta(Range(5, 6), id => ids.push(id))
  ids.sort()
  assert_true(ids == [0, 1, 2])
}
