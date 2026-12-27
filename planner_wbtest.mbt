///|
test "numeric change estimates equal actual visits for nullable overlapping spans" {
  let data : NumericIndex = { sorted: [], missing: [], }
  let rows : Array[Double?] = [
    None,
    Some(0.25),
    Some(1.0),
    Some(1.0),
    Some(4.0),
    Some(-2.0),
  ]
  data.ingest(rows, 0, x => x)
  let cases : Array[Filter] = [
    Any,
    Missing,
    Present,
    Interval(None, Some(0.25)),
    Interval(Some(0.5), None),
    Windows([]),
    Windows([(1, 2), (-2, 1), (-2, 2), (4, 5)]),
    Range(0, 0),
    Below(1),
    AtLeast(2),
    Windows([(-2, -1), (1, 2)]),
  ]
  for a in cases {
    for b in cases {
      let expected = rows
        .filter(x => a.accepts_number(x) != b.accepts_number(x))
        .length()
      assert_true(data.changed_count(a, b) == expected)
    }
  }
}

///|
test "empty projections have zero cost" {
  let data : TagIndex = { rows: [], postings: {}, }
  assert_true(data.estimated_changes(Any, OneOf(["x"])) == 0)
  assert_true(label_changes({}, 0, Any, Any) == 0)
}
