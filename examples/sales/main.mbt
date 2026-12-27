///|
fn main {
  let c = @cf.Cube::new([
    ("East", 1, 2400L),
    ("West", 2, 1800L),
    ("East", 2, -500L),
  ])
  c.number("month", r => r.1)
  let revenue = c.group(r => r.0, measure=r => r.2)
  ignore(c.select("month", Range(2, 3)))
  let saved = c.filters()
  c.append([("East", 2, 3000L), ("West", 3, 1200L)])
  for b in revenue.top(2, by=Sum) {
    println("\{b.key} net cents \{b.sum} across \{b.count} transactions")
  }
  ignore(c.reset())
  assert_true(revenue.top(1, by=Sum)[0].sum == 4900L)
  ignore(c.apply(saved))
  assert_true(revenue.top(1, by=Sum)[0].sum == 2500L)
}
