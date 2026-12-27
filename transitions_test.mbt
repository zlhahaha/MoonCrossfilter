///|
test "dense transitions coalesce overlapping dimensions after promotion" {
  let c = @mooncrossfilter.Cube::new(Array::makei(8192, i => i))
  c.number("x", x => x)
  c.category("p", x => (x % 2).to_string())
  let edits : Array[(String, @mooncrossfilter.Filter)] = [
    ("x", Range(2048, 4096)),
    ("p", OneOf(["0"])),
  ]
  let preview = c.preview(edits)
  let expected = c.scenario(edits)
  assert_true(expected.count() == 1024 && preview.touched == 7168)
  let delta = c.apply(edits)
  assert_true(delta.touched == preview.touched && delta.exited == 7168)
  assert_true(c.audit() == None && c.records() == expected.rows())
  assert_true(c.select("x", Range(2049, 4097)).touched == 2)
  assert_true(c.reset().entered == 7168 && c.audit() == None)
}

///|
test "monotone and out of order batches merge with stable duplicates" {
  let c = @mooncrossfilter.Cube::new([Some(3), Some(4)])
  c.optional_number("x", x => x)
  c.append([Some(4), Some(5)])
  c.append([None, None])
  c.append([Some(7), Some(1), Some(3), Some(0)])
  assert_true(
    c.ordered("x", 0, 20).map(h => h.index) == [9, 7, 0, 8, 1, 2, 3, 6, 4, 5],
  )
  assert_true(c.audit() == None)
}
