///|
test "patch retains unmentioned orders and updates active filters and chart feeds" {
  let schema = @table.Schema::new([
    @table.column("id", Text),
    @table.column("region", Text),
    @table.column("total", Fixed(2)),
  ])
  let initial =
    #|{"id":"A","region":"east","total":"10.00"}
    #|{"id":"B","region":"west","total":"20.00"}
    #|{"id":"C","region":"east","total":"5.00"}
  let orders = schema.lines(initial).bind(["region"])
  let cube = orders.cube()
  let view = cube.group(
    schema.label("region"),
    measure=schema.measure("total"),
    ignore=["region"],
  )
  ignore(cube.select("region", OneOf(["east"])))
  let feed = view.watch(initial=false)
  let delta =
    #|{"id":"A","region":"west","total":"12.00"}
    #|{"id":"D","region":"east","total":"3.00"}
  let result = orders.patch("id", schema.lines(delta), remove=["B"])
  assert_eq(
    (result.inserted, result.updated, result.deleted),
    (["D"], ["A"], ["B"]),
  )
  assert_eq((result.selected_before, result.selected_after), (2, 2))
  assert_eq(cube.records().map(r => r.text("id").unwrap()), ["C", "D"])
  let changes = view.poll(feed).unwrap()
  assert_eq(
    changes.map(p => (p.key, p.before.unwrap().sum, p.after.unwrap().sum)),
    [("east", 1500L, 800L), ("west", 2000L, 1200L)],
  )
  assert_true(cube.audit() == None)
  let empty = schema.lines("")
  assert_false(orders.patch("id", empty).rebuilt)
  assert_eq(orders.patch("id", empty, remove=["C"]).deleted, ["C"])
  assert_eq(cube.count(), 1)
  assert_eq(orders.sync("id", empty).deleted, ["A", "D"])
  assert_eq(cube.size(), 0)
}

///|
test "patch validates all edits before changing either data or subscriptions" {
  let s = @table.Schema::new([
    @table.column("id", Text),
    @table.column("n", Integer),
  ])
  let initial = s.lines("{\"id\":\"a\",\"n\":2}")
  let source = initial.bind(["n"])
  let cube = source.cube()
  let v = cube.group(s.label("id"), measure=s.measure("n"))
  let f = v.watch(initial=false)
  let one = "{\"id\":\"b\",\"n\":4}"
  for
    (batch, ids, expected) in [
      (s.lines(one), ["missing"], "missing:missing"),
      (s.lines(one), ["b"], "duplicate:b"),
      (s.lines(one + "\n" + one), ["a"], "duplicate:b"),
      (s.lines(one + "\n{}"), ["a"], "row:2"),
      (s.lines(""), ["a", "a"], "duplicate:a"),
    ] {
    let problem = try {
      ignore(source.patch("id", batch, remove=ids))
      ""
    } catch {
      @table.MissingRow(id) => "missing:" + id
      @table.DuplicateKey(id) => "duplicate:" + id
      @table.RowRejected(issue) => "row:" + issue.row.to_string()
      _ => "unexpected"
    }
    assert_eq(problem, expected)
    assert_eq(
      @table.export_rows(cube.records()),
      @table.export_rows(initial.rows()),
    )
    assert_eq(v.get("a").unwrap().sum, 2L)
    assert_true(v.poll(f).unwrap().is_empty() && cube.audit() == None)
  }
  let added = source.patch("id", s.lines(one))
  assert_true(!added.rebuilt && added.inserted == ["b"])
  assert_eq(v.poll(f).unwrap().length(), 1)
}
