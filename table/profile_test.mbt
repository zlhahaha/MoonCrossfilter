///|
test "profile honors missing values, repeated tags and exact bounds" {
  let schema = @table.Schema::new([
    @table.column("id", Text),
    @table.column("active", Flag),
    @table.column("n", Integer),
    @table.column("v", Decimal),
    @table.column("tags", Tags, nullable=true),
    @table.column("price", Fixed(2)),
  ])
  let input =
    #|{"id":"x","active":true,"n":1,"v":0.5,"tags":["a","a","b"],"price":"-0.05"}
    #|{"id":"y","active":false,"n":2,"v":0,"tags":[],"price":"123.4"}
    #|{"id":"z","active":true,"n":2,"v":1.25,"price":"10"}
    #|{"id":"a","active":true,"n":1.00000000000000001}
    #|{"id":"b","active":true,"n":"2"}
  let batch = schema.lines(input)
  let exported = @table.export_rows(batch.rows(partial=true))
  assert_true(schema.decode(exported).count() == 3)
  let p = batch.profile()
  assert_true(p[0].candidate_key() && p[1].max_frequency == 2)
  assert_true(p[2].maximum == Some("2") && p[3].maximum == Some("1.25"))
  assert_true(
    p[4].occurrences == 2 && p[4].missing == 1 && p[4].empty_lists == 1,
  )
  assert_true(p[4].completeness() == Some(2.0 / 3.0))
  assert_true(p[5].minimum == Some("-0.05") && p[5].maximum == Some("123.40"))
  let errors = batch.diagnostics()
  assert_true(
    errors.length() == 1 && errors[0].first_row == 4 && errors[0].count == 2,
  )
  let table = batch.bind(["active", "tags", "v"], partial=true)
  let cube = table.cube()
  ignore(cube.select("active", OneOf(["true"])))
  assert_true(cube.count() == 2 && cube.audit() == None)
  assert_true(schema.lines("").profile()[0].completeness() == None)
}
