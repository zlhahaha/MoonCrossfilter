///|
test "monthly activity counts versions, distinct modules and self-excluded licenses" {
  let rows : Array[Release] = Array::makei(20, i => {
    name: i.to_string(),
    month: 202611,
    license: "MIT",
  })
  rows.push({ name: "0", month: 202611, license: "MIT", })
  rows.push({ name: "0", month: 202611, license: "Apache-2.0", })
  rows.push({ name: "other", month: 202610, license: "MIT", })
  let r = report(rows, 202611, "MIT")
  assert_eq((r.all.versions, r.all.modules, r.all.p95), (22, 20, Some(1)))
  assert_eq(
    (r.selected.versions, r.selected.modules, r.selected.p95),
    (21, 20, Some(1)),
  )
  assert_eq(r.licenses["Apache-2.0"], 1)
  assert_eq(r.licenses["MIT"], 21)
  guard @json.to_json(r.selected) is Object(values) else {
    fail("object expected")
  }
  assert_eq(values.get("p95"), Some(@json.to_json(1)))
  let none = report(rows, 202611, "BSD")
  assert_eq(none.selected.p95, None)
  guard @json.to_json(none.selected) is Object(fields) else {
    fail("object expected")
  }
  assert_true(fields.get("p95") is Some(Null))
  assert_eq(none.licenses, r.licenses)
  assert_eq(report(rows, 202612, "MIT").all.modules, 0)
}
