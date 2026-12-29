///|
test "typed export round trips integer boundaries, missing tags and minor units" {
  let schema = @table.Schema::new([
    @table.column("n", Integer),
    @table.column("money", Fixed(2)),
    @table.column("tags", Tags, nullable=true),
  ])
  let rows = schema
    .lines(
      (
        #|{"n":-2147483648,"money":"-92233720368547758.08"}
        #|{"n":2147483647,"money":"92233720368547758.07","tags":[]}
      ),
    )
    .rows()
  for
    batch in [
      schema.lines(@table.export_rows(rows, lines=true)),
      schema.decode(@table.export_rows(rows)),
    ] {
    let copy = batch.rows()
    assert_eq(copy[0].integer("n"), Some(-2147483648))
    assert_eq(copy[1].integer("n"), Some(2147483647))
    assert_eq(copy[0].tags("tags"), None)
    assert_eq(copy[1].tags("tags"), Some([]))
    assert_eq(copy[0].units("money"), Some(-9223372036854775808L))
    assert_eq(copy[1].units("money"), Some(9223372036854775807L))
  }
}
