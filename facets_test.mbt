///|
test "searchable facets keep missing selections removable" {
  let c = @mooncrossfilter.Cube::new([
    ("Red", 1),
    ("Red", 2),
    ("blue", 3),
    ("green", 4),
  ])
  c.category("color", r => r.0)
  c.number("n", r => r.1)
  ignore(c.apply([("color", OneOf(["gone", "gone"])), ("n", Below(4))]))
  let f = c.facets("color", hide_empty=true)
  assert_true(f.total_labels == 3 && f.available_rows == 3)
  assert_true(f.choices[0].label == "gone" && f.choices[0].selected)
  assert_true(f.choices[1].available == 2 && f.choices[1].matching == 0)
  let first = c.facets("color", search="RE", limit=1, order=Source)
  assert_true(first.total_labels == 2 && first.choices[0].label == "Red")
  let toggle = c.toggle_filter("color", "gone")
  assert_true(toggle == Any)
  ignore(c.select("color", toggle))
  assert_true(c.facets("color", order=Label, offset=1).choices.length() == 2)
  assert_true(c.facets("color", offset=100).choices.is_empty())
  assert_true(c.toggle_filter("color", "Red") == OneOf(["Red"]))
  let failed = try {
    let _ = c.facets("n")
    false
  } catch {
    _ => true
  }
  assert_true(failed)
}

///|
test "multi-tag counts differ from toggling a tag" {
  let c = @mooncrossfilter.Cube::new([["x"], ["x", "y"], [], ["y", "y"]])
  c.tags("t", x => x)
  ignore(c.select("t", AllOf(["x"])))
  let f = c.facets("t", pin=false)
  assert_true(
    f.untagged == 1 && f.choices[1].available == 2 && f.choices[1].matching == 1,
  )
  let add = c.toggle_filter("t", "y")
  assert_true(add == AllOf(["x", "y"]) && c.preview([("t", add)]).after == 1)
  ignore(c.select("t", NoneOf(["x"])))
  assert_true(c.toggle_filter("t", "x", clear_empty=false) == NoneOf([]))
}

///|
test "ordered page tie order stable after append" {
  let c = @mooncrossfilter.Cube::new([Some(3), None, Some(1), Some(3)])
  c.optional_number("n", x => x)
  c.category("cat", _ => "")
  c.append([Some(3), None])
  assert_true(
    c.ordered("n", 0, 9, descending=true).map(h => h.index) ==
    [0, 3, 4, 2, 1, 5],
  )
  assert_true(c.ordered("n", 1, 2, nulls=First).map(h => h.index) == [5, 2])
  assert_true(c.ordered("n", 0, 1, nulls=First)[0].value == None)
  assert_true(c.ordered("n", 0, 0).is_empty())
  ignore(c.select("n", Below(2)))
  assert_true(c.ordered("n", 0, 3, nulls=Omit).map(h => h.index) == [2])
  assert_true(c.ordered("n", 1, 1, ignore=["n"], descending=true)[0].index == 3)
  let failed = try {
    let _ = c.ordered("cat", 0, 2)
    false
  } catch {
    _ => true
  }
  assert_true(failed)
}
