///|
test "overlapping tags, duplicates and untagged records" {
  let c = @mooncrossfilter.Cube::new([["a", "b", "b"], ["a"], ["b"], [], ["c"]])
  c.tags("tags", x => x)
  assert_true(c.select("tags", OneOf(["b", "a"])).exited == 2)
  assert_true(c.select("tags", AllOf(["a", "b"])).exited == 2)
  assert_true(c.count() == 1)
  let both = c.filters()
  assert_true(c.select("tags", NoneOf(["a", "b"])).touched == 3)
  c.append([[], ["a", "b"]])
  assert_true(c.count() == 3)
  let neither = c.filters()
  ignore(c.apply(both))
  assert_true(c.count() == 2)
  ignore(c.apply(neither))
  assert_true(c.count() == 3)
  assert_true(c.select("tags", NoneOf(["a"])).entered == 1)
  c.replace([["a"], [], ["a", "b"]])
  assert_true(c.count() == 1)
  assert_true(c.select("tags", AllOf([])).entered == 2)
  assert_true(c.select("tags", OneOf([])).exited == 3)
  assert_true(c.reset().entered == 3)
}

///|
test "all tag transitions agree with a direct predicate on every subset" {
  let keys = ["a", "b", "c", "d"]
  let sets = Array::makei(16, bits => {
    let row = []
    for j, key in keys {
      if (bits & (1 << j)) != 0 {
        row.push(key)
      }
    }
    row
  })
  let cube = @mooncrossfilter.Cube::new(sets)
  cube.tags("t", row => row)
  let filters : Array[@mooncrossfilter.Filter] = [Any]
  for
    labels in sets +
    [["a", "a", "b"], ["a", "absent"], ["absent"], ["d", "c", "b", "a"]] {
    filters.push(OneOf(labels))
    filters.push(NoneOf(labels))
    filters.push(AllOf(labels))
  }
  let expected = filters.map(f => {
    sets.filter(tags => {
      match f {
        OneOf(xs) => xs.any(x => tags.contains(x))
        NoneOf(xs) => !xs.any(x => tags.contains(x))
        AllOf(xs) => xs.every(x => tags.contains(x))
        _ => true
      }
    })
  })
  for i, old in filters {
    for j, next in filters {
      ignore(cube.select("t", old))
      let (change, _) = cube.apply_with([("t", next)], Indexed)
      let common = expected[i].filter(row => expected[j].contains(row)).length()
      assert_true(cube.records() == expected[j])
      assert_true(change.entered == expected[j].length() - common)
      assert_true(change.exited == expected[i].length() - common)
      assert_true(change.touched == change.entered + change.exited)
    }
  }
}
