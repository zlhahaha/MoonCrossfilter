///|
fn main {
  let products = [("Red", 30), ("Blue", 40), ("Red", 80), ("Green", 55)]
  let c = @cf.Cube::new(products)
  c.category("color", p => p.0)
  c.number("price", p => p.1)
  let colors = c.group(p => p.0, ignore=["color"])
  let change = c.apply([("color", OneOf(["Red"])), ("price", Range(20, 60))])
  println("Selected \{c.count()} of \{c.size()} (removed \{change.exited})")
  for b in colors.bins() {
    println("\{b.key} \{b.count}")
  }
  assert_true(c.count() == 1 && colors.get("Blue").unwrap().count == 1)
}
