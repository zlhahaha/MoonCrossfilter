///|
test "independent cursors coalesce changes and separate removal from zero" {
  let c = @mooncrossfilter.Cube::new([("a", 1), ("a", 2), ("b", 3)])
  c.number("n", r => r.1)
  let v = c.group(r => r.0, measure=r => r.1.to_int64())
  let other = c.group(_ => "")
  let visible = v.watch(include_empty=false)
  let all = v.watch(initial=false)
  let cache = Map([])
  let init = v.poll(visible).unwrap()
  assert_true(@mooncrossfilter.patch_bins(cache, init) && cache.length() == 2)
  assert_true(!@mooncrossfilter.patch_bins(cache, init))
  assert_true(other.poll(visible) is None && !other.unwatch(visible))
  ignore(c.select("n", Below(3)))
  let patch = v.poll(visible).unwrap()
  assert_true(patch.length() == 1 && patch[0].after == None)
  assert_true(@mooncrossfilter.patch_bins(cache, patch) && cache.length() == 1)
  assert_true(v.poll(all).unwrap()[0].after.unwrap().count == 0)
  ignore(c.reset())
  ignore(c.select("n", Below(3)))
  assert_true(v.poll(all).unwrap().is_empty())
  c.replace([("c", 1), ("a", 9)])
  let edits = v.poll(visible).unwrap()
  assert_true(@mooncrossfilter.patch_bins(cache, edits))
  assert_true(cache.length() == 1 && cache["c"].count == 1)
  assert_true(v.unwatch(visible) && v.poll(visible) is None)
  assert_true(!v.unwatch(visible))
}

///|
test "top k remainder retains weighted summaries without label collisions" {
  let c = @mooncrossfilter.Cube::new([
    ("Other", 99),
    ("a", -2),
    ("b", 3),
    ("a", 1),
  ])
  let view = c.group(r => r.0, measure=r => r.1.to_int64())
  let result = view.breakdown(1, by=Sum)
  let tail = result.remainder.unwrap()
  assert_true(result.leading[0].key == "Other" && result.total.count == 4)
  assert_true(
    tail.count == 3 &&
    tail.sum == 2L &&
    tail.max == Some(3L) &&
    tail.min == Some(-2L),
  )
  assert_true(view.breakdown(4).remainder == None)
  let cache = Map([])
  let invalid : @mooncrossfilter.Patch = {
    key: "wrong",
    before: None,
    after: Some(tail),
  }
  assert_true(
    !@mooncrossfilter.patch_bins(cache, [invalid]) && cache.is_empty(),
  )
}
