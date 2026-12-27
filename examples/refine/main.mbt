// Suggestions are based on actual blockers, then checked without changing
// the shopper's choices. Never silently relax a user constraint.

///|
fn main {
  let catalog = @cf.Cube::new([
    ("A", 35, ["blue", "cotton"]),
    ("B", 48, ["blue", "cotton", "sale"]),
    ("C", 18, ["blue", "linen"]),
    ("D", 10, ["red", "linen"]),
  ])
  catalog.number("price", r => r.1)
  catalog.tags("tags", r => r.2)
  ignore(
    catalog.apply([("price", Below(30)), ("tags", AllOf(["blue", "cotton"]))]),
  )
  assert_true(catalog.count() == 0)
  for choice in catalog.relaxations(1) {
    let name = choice.clear[0]
    let preview = catalog.preview([(name, Any)])
    assert_true(preview.after == choice.recovered)
    println("Clear \{name} to recover \{choice.recovered} items")
  }
  let next = catalog.toggle_filter("tags", "cotton")
  let narrower = catalog.scenario([("tags", next)])
  assert_true(narrower.rows().map(r => r.0) == ["C"] && catalog.count() == 0)
  ignore(catalog.select("tags", next))
  assert_true(catalog.records()[0].0 == "C")
  println("Removing cotton alone keeps blue and the budget. Match: C")
}
