// Same 100,000 rows, fixed 200-key window, 10 aggregate bins.
// Measure steady state separately from index construction.

///|
fn main {
  let rows = Array::makei(100000, i => (i * 7919 % 1000, i % 10, i % 37))
  let start = @bench.monotonic_clock_start()
  let c = @cf.Cube::new(rows)
  c.number("x", r => r.0)
  let v = c.group(r => r.1.to_string(), measure=r => r.2.to_int64())
  ignore(c.select("x", Range(0, 200)))
  println("setup_us=\{@bench.monotonic_clock_end(start).to_int()}")
  for stride in [1, 300] {
    let rounds = if stride == 1 { 300 } else { 30 }
    let expected = []
    let scan = @bench.monotonic_clock_start()
    for step in 1..<=rounds {
      let lo = step * stride % 600
      let sums = Array::make(10, 0L)
      let counts = Array::make(10, 0)
      for r in rows {
        if r.0 >= lo && r.0 < lo + 200 {
          sums[r.1] += r.2.to_int64()
          counts[r.1] += 1
        }
      }
      expected.push((sums, counts))
    }
    let full = @bench.monotonic_clock_end(scan).to_int()
    ignore(c.select("x", Range(0, 200)))
    let mut changed = 0
    let indexed = @bench.monotonic_clock_start()
    for step in 1..<=rounds {
      let lo = step * stride % 600
      changed += c.select("x", Range(lo, lo + 200)).touched
      let (sums, counts) = expected[step - 1]
      for i, b in v.bins() {
        assert_true(b.sum == sums[i] && b.count == counts[i])
      }
    }
    let elapsed = @bench.monotonic_clock_end(indexed).to_int()
    println(
      "stride=\{stride} rounds=\{rounds} rows/step=\{changed/rounds} scan_us=\{full} indexed_us=\{elapsed}",
    )
  }
}
