///|
test "shrinking a source releases the old row, numeric, tag and scan buffers" {
  let c = Cube::new(Array::makei(4096, i => i))
  c.number("x", x => x)
  c.tags("t", x => [x.to_string()])
  c.category("label", x => x.to_string())
  let v = c.group(_ => "*", measure=x => x.to_int64())
  ignore(c.apply_with([("x", Below(10))], Scan))
  let cursor = v.watch(initial=false)
  c.replace([3, 6, 9])
  let patch = v.poll(cursor).unwrap()
  assert_true(patch.length() == 1 && patch[0].before.unwrap().count == 10)
  assert_true(patch[0].after.unwrap().sum == 18L && c.audit() == None)
  assert_true(c.rows.capacity() < 32 && c.masks.capacity() < 32)
  guard c.axis("t").index is Tags(_, tags) else { fail("tag axis") }
  guard c.axis("label").index is Labels(_, labels) else { fail("label axis") }
  guard c.axis("x").index is Numbers(_, ids) else { fail("numeric axis") }
  assert_true(tags.rows.capacity() < 32 && tags.postings.length() == 3)
  assert_true(labels.length() == 3 && ids.sorted.capacity() < 32)
  c.replace([])
  assert_true(c.rows.capacity() == 0 && c.masks.capacity() == 0)
  assert_true(v.bins().is_empty() && c.audit() == None)
}

///|
test "removing the last registration leaves no references to its callbacks" {
  let c = Cube::new([1, 2, 3])
  let v = c.group(_ => "*")
  let cursor = v.watch()
  let live = c.reduce(() => 0, (n, _) => n + 1, (n, _) => n - 1, x => x)
  assert_true(v.unwatch(cursor) && v.feeds.capacity() == 0)
  assert_true(c.unsubscribe(live) && c.listeners.capacity() == 0)
  assert_true(c.detach(v) && c.views.capacity() == 0)
  assert_true(live.value() == 3 && v.get("*").unwrap().count == 3)
}
