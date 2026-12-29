///|
test "sparse dates and refunds round trip through a filtered export" {
  let schema = order_schema()
  let input =
    #|[
    #|  {"region":"A","item":"tea","day":1,"amount":"12.50"},
    #|  {"region":"B","item":"water","day":30,"amount":"13.15"},
    #|  {"region":"A","item":"tea","day":1,"amount":"-2.51"}
    #|]
  guard read_orders(schema, input) is Ok(source) else { fail("import failed") }
  let board = build(source, schema)
  ignore((board.query)(1, 0, 1, 1))
  let exported = (board.download)()
  guard read_orders(schema, exported) is Ok(restored) else {
    fail("export failed")
  }
  assert_eq(restored.orders.map(o => o.cents), [1250L, -251L])
  assert_eq(restored.regions, ["A"])
  ignore((board.query)(1, 2, 1, 1))
  assert_eq((board.download)(), "[]")
}

///|
test "reject an entire input if one field or its domain is invalid" {
  let schema = order_schema()
  for
    invalid in [
      "not JSON",
      "[]",
      (
        #|[{"region":"A","item":"B","day":0,"amount":"1.00"}]
      ),
      (
        #|[{"region":"A","item":"B","day":31,"amount":"1.00"}]
      ),
      (
        #|[{"region":"A","item":"B","day":1,"amount":"1.001"}]
      ),
      (
        #|[{"region":"A","item":"B","day":1,"amount":"-1000000.01"}]
      ),
      (
        #|[{"region":" ","item":"B","day":1,"amount":"0"}]
      ),
    ] {
    assert_true(read_orders(schema, invalid) is Err(_))
  }
  let labels = Array::makei(21, i => {
    (
      $|{"region":"\{i}","item":"B","day":1,"amount":"0"}
    )
  })
  assert_true(read_orders(schema, "[" + labels.join(",") + "]") is Err(_))
  ignore(labels.pop())
  assert_true(read_orders(schema, "[" + labels.join(",") + "]") is Ok(_))
}
