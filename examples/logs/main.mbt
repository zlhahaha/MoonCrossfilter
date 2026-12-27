// Synthetic failures in minutes [10,30). The slow success and the two
// out-of-window errors should never inflate the comparison.

///|
priv struct Request {
  service : String
  minute : Int32
  status : Int32
  latency : Int32
}

///|
fn dataset() -> @cf.Cube[Request] raise @cf.FilterError {
  let rows : Array[Request] = [
    { service: "api", minute: 9, status: 500, latency: 900, },
    { service: "db", minute: 30, status: 503, latency: 950, },
    { service: "api", minute: 20, status: 200, latency: 800, },
  ]
  for i in 0..<20 {
    rows.push({ service: "api", minute: 10 + i, status: 500, latency: 50 + i, })
    rows.push({
      service: "db",
      minute: 10 + i,
      status: 503,
      latency: 100 + i * 2,
    })
  }
  let cube = @cf.Cube::new(rows)
  cube.category("service", r => r.service)
  cube.number("minute", r => r.minute)
  cube.number("status", r => r.status)
  cube
}

///|
fn main {
  let c = dataset()
  let latency = c.group(r => r.service, measure=r => r.latency.to_int64(), ignore=[
    "service",
  ])
  ignore(
    c.apply([
      ("minute", Range(10, 30)),
      ("status", Range(500, 600)),
      ("service", OneOf(["api"])),
    ]),
  )
  assert_true(c.count() == 20)
  for b in latency.bins(include_empty=false) {
    let p95 = latency.distribution(b.key).unwrap().nearest(0.95).unwrap()
    println("\{b.key} p95 \{p95} ms, max \{b.max.unwrap()} ms")
    assert_true(
      b.count == 20 && p95 == (if b.key == "api" { 68L } else { 136L }),
    )
  }
  let saved = c.bookmark().encode()
  let replay = dataset()
  ignore(replay.restore(@cf.Bookmark::decode(saved)))
  let sample = replay.distribution(r => r.latency.to_int64())
  assert_true(sample.value().nearest(0.95) == Some(68L))
  assert_true(replay.cohort().indices() == c.cohort().indices())
  assert_true(
    c.remove_if(r => r.service == "db") == 21 && latency.get("db") == None,
  )
}
