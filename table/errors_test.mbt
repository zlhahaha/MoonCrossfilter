///|
fn rejects(work : () -> Unit raise @table.TableError) -> Bool {
  try {
    work()
    false
  } catch {
    _ => true
  }
}

///|
test "fixed precision parser rejects malformed amounts and out of range padding" {
  let s = @table.Schema::new([@table.column("p", Fixed(2))])
  for
    text in [
      "", "11.", "-", "1a", "1.00.2", "99999999999999999999999", "999999999999999999",
    ] {
    let batch = s.lines("{\"p\":\"" + text + "\"}")
    assert_true(batch.issues()[0].reason == InvalidAmount)
  }
  assert_true(rejects(() => ignore(s.decode("{}"))))
  let invalid : Array[(@table.Kind, String)] = [
    (Text, "1"),
    (Fixed(0), "true"),
    (Tags, "[3]"),
    (Tags, "true"),
    (Decimal, "false"),
    (Flag, "0"),
  ]
  for p in invalid {
    let schema = @table.Schema::new([@table.column("x", p.0)])
    assert_true(schema.lines("{\"x\":" + p.1 + "}").issues().length() == 1)
  }
}

///|
test "schema binding errors and null defaults" {
  let col = @table.column("a", Text)
  assert_true(rejects(() => ignore(@table.Schema::new([]))))
  assert_true(rejects(() => ignore(@table.Schema::new([col, col]))))
  assert_true(
    rejects(() => ignore(@table.Schema::new([@table.column("bad", Fixed(19))]))),
  )
  let s = @table.Schema::new([
    col,
    @table.column("b", Flag),
    @table.column("c", Text, nullable=true),
    @table.column("n", Integer, nullable=true),
    @table.column("z", Fixed(2)),
  ])
  assert_true(s.get("a") == Some(col) && s.columns().length() == 5)
  let batch = s.lines(
    (
      #|{"a":"K","b":false,"z":"0.05"}
      #|{"a":"Q","b":true,"n":2,"c":"","z":1}
    ),
  )
  let rows = batch.rows()
  assert_true(rows[0].text("c") == None && rows[0].integer("n") == None)
  assert_true(rows[0].number("n") == None && rows[1].number("n") == Some(2.0))
  assert_true(
    s.measure("n", missing=7L)(rows[0]) == 7L && rows[1].units("n") == Some(2L),
  )
  assert_true(
    s.label("b")(rows[0]) == "false" &&
    s.label("c", missing="?")(rows[0]) == "?",
  )
  assert_true(s.format("n", 3L) == "3")
  assert_true(s.lines(@table.export_rows(rows, lines=true)).count() == 2)
  assert_true(rejects(() => ignore(s.measure("n"))))
  assert_true(rejects(() => ignore(s.measure("a"))))
  assert_true(rejects(() => ignore(s.label("c"))))
  assert_true(rejects(() => ignore(s.label("n", missing="?"))))
  assert_true(rejects(() => ignore(s.format("a", 3L))))
  for names in [["missing"], ["a", "a"], ["z"], Array::make(65, "a")] {
    assert_true(rejects(() => ignore(batch.bind(names))))
  }
  let table = batch.bind(["c", "b"])
  assert_true(table.cube().facets("c").untagged == 1)
  assert_true(table.append(batch) == 2 && table.cube().count() == 4)
  assert_true(rejects(() => ignore(table.sync("a", batch))))
  assert_true(rejects(() => ignore(table.sync("b", batch))))
  assert_true(
    rejects(() => ignore(table.append(@table.Schema::new([col]).lines("")))),
  )
  table.replace(batch)
  assert_true(table.cube().count() == 2)
}
