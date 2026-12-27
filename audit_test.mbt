///|
priv struct MutableRow {
  mut label : String
  mut x : Int32?
  mut tags : Array[String]
  mut weight : Int64
  mut group : String
}

///|
test "detect external mutation of projected fields and rebuild" {
  let row : MutableRow = {
    label: "A",
    x: None,
    tags: ["a", "b"],
    weight: 1L,
    group: "g",
  }
  let c = @mooncrossfilter.Cube::new([row])
  c.category("label", r => r.label)
  c.optional_number("x", r => r.x)
  c.tags("tags", r => r.tags)
  let v = c.group(r => r.group, measure=r => r.weight)
  let unique = c.distinct(r => r.label)
  assert_true(c.audit() == None)
  row.label = "B"
  assert_true(c.audit() == Some(LabelMismatch("label", 0)))
  c.reindex()
  row.x = Some(2)
  assert_true(c.audit() == Some(NumberMismatch("x", 0)))
  c.reindex()
  row.x = Some(3)
  assert_true(c.audit() == Some(NumberMismatch("x", 0)))
  c.reindex()
  row.tags = ["c", "b"]
  assert_true(c.audit() == Some(TagsMismatch("tags", 0)))
  c.reindex()
  row.weight = 5L
  assert_true(c.audit() == Some(MeasureMismatch(0, 0)))
  c.reindex()
  row.group = "new"
  assert_true(c.audit() == Some(GroupMismatch(0, 0)))
  c.reindex()
  assert_true(
    c.audit() == None && unique.value() == 1 && v.get("new").unwrap().sum == 5L,
  )
  let report = c.inventory()
  assert_true(
    report.views == 1 && report.reducers == 1 && report.indexes.length() == 3,
  )
}

///|
test "inventory separates nulls and duplicate tags from distinct postings" {
  let c = @mooncrossfilter.Cube::new([1, 2, 2, 3])
  c.tags("t", x => if x == 1 { [] } else { ["a", "a", "b"] })
  c.optional_number("x", x => if x == 1 { None } else { Some(x) })
  c.category("z", x => x.to_string())
  let _ = c.group(_ => "*", measure=x => x.to_int64())
  let report = c.inventory()
  assert_true(report.indexes[0].entries == 6 && report.indexes[0].missing == 1)
  assert_true(
    report.indexes[1].distinct == 2 && report.indexes[1].largest_bucket == 2,
  )
  assert_true(report.groups == 1 && report.weight_entries == 3)
  let cases : Array[@mooncrossfilter.Filter] = [
    OneOf(["a"]),
    AllOf(["b"]),
    NoneOf(["c"]),
  ]
  for filter in cases {
    ignore(c.apply([("t", filter), ("x", Below(3)), ("z", OneOf(["2"]))]))
    assert_true(c.audit() == None)
  }
}
