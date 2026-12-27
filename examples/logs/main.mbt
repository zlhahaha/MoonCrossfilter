///|
fn main {
  let c = @cf.Cube::new([
    ("api", 200, 20),
    ("db", 503, 90),
    ("api", 500, 80),
    ("api", 502, 50),
  ])
  c.category("service", r => r.0)
  c.number("status", r => r.1)
  let latency = c.group(r => r.0, measure=r => r.2.to_int64(), ignore=[
    "service",
  ])
  ignore(c.apply([("status", Range(500, 600)), ("service", OneOf(["api"]))]))
  for b in latency.bins(include_empty=false) {
    println("\{b.key} max \{b.max.unwrap()} ms")
  }
  assert_true(c.count() == 2 && c.excluded_by(1) == Some(["service"]))
  assert_true(c.remove_if(r => r.2 >= 90) == 1)
  assert_true(latency.get("db") == None)
}
