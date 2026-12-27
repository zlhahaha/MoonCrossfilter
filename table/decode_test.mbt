///|
test "strict typed imports, exact amounts and diagnostics by source line" {
  let schema = @table.Schema::new(
    [
      @table.column("id", Text),
      @table.column("amount", Fixed(2)),
      @table.column("tags", Tags, nullable=true),
    ],
    strict=true,
  )
  let input =
    #|{"id":"a","amount":0.29,"tags":["A","B"]}
    #|
    #|{"id":"b","amount":"-92233720368547758.08"}
    #|{"id":"c","amount":"92233720368547758.08"}
    #|{"id":"d","amount":"1.005"}
    #|{"id":"x","amount":"0","other":1}
    #|{"id":"a","id":"b","amount":"1"}
    #|null
  let batch = schema.lines(input)
  assert_true(batch.count() == 2 && batch.source_rows() == [1, 3])
  let issues = batch.issues()
  assert_true(
    issues.length() == 5 &&
    issues[0].row == 4 &&
    issues[0].reason == InvalidAmount,
  )
  assert_true(
    issues[2].reason == UnexpectedField && issues[3].reason == Malformed,
  )
  let failed = try {
    let _ = batch.rows()
    false
  } catch {
    _ => true
  }
  assert_true(failed)
  let rows = batch.rows(partial=true)
  assert_true(rows[0].units("amount") == Some(29L))
  assert_true(rows[1].units("amount") == Some(-9223372036854775808L))
  assert_true(schema.format("amount", -1L) == "-0.01")
  let copy = schema.decode(@table.export_rows(rows)).rows()
  assert_true(copy[1].units("amount") == rows[1].units("amount"))
  rows[0].tags("tags").unwrap().clear()
  assert_true(rows[0].tags("tags") == Some(["A", "B"]))
}

///|
test "typed table retains live totals through sync and rejected updates" {
  let schema = @table.Schema::new([
    @table.column("id", Text),
    @table.column("x", Integer),
    @table.column("cost", Fixed(2)),
  ])
  let a = schema.lines(
    (
      #|{"id":"A","x":2,"cost":"2.50"}
      #|{"id":"B","x":4,"cost":"0.05"}
    ),
  )
  let table = a.bind(["id", "x"])
  let c = table.cube()
  let v = c.group(schema.label("id"), measure=schema.measure("cost"))
  ignore(c.select("x", AtLeast(3)))
  assert_true(v.get("A").unwrap().count == 0)
  let b = schema.lines(
    (
      #|{"id":"A","x":4,"cost":"2.45"}
      #|{"id":"C","x":3,"cost":"1"}
    ),
  )
  let changes = table.sync("id", b)
  assert_true(changes.deleted == ["B"] && c.count() == 2)
  assert_true(v.breakdown(1).total.sum == 345L)
  let bad = schema.lines("{}")
  let rejected = try {
    table.replace(bad)
    false
  } catch {
    _ => true
  }
  assert_true(rejected && c.count() == 2)
}
