///|
/// A chart renders all keys once, then toggles just the first row.
fn feed_workload() -> Unit raise {
  let n = 25000
  let cube = @cf.Cube::new(Array::makei(n, i => i))
  cube.number("id", i => i)
  let chart = cube.group(i => i.to_string())
  let cursor = chart.watch()
  assert_true(chart.poll(cursor).unwrap().length() == n)
  let edits = 500
  let samples = []
  for trial in 0..<6 {
    let start = @bench.monotonic_clock_start()
    for i in 0..<edits {
      let lo = 1 - i % 2
      let diff = cube.select("id", AtLeast(lo))
      let patch = chart.poll(cursor).unwrap()
      assert_true(diff.touched == 1 && cube.count() == n - lo)
      assert_true(patch.length() == 1 && patch[0].key == "0")
      assert_true(patch[0].after.unwrap().count == 1 - lo)
      assert_true(chart.poll(cursor).unwrap().is_empty())
    }
    let elapsed = @bench.monotonic_clock_end(start).to_int()
    if trial > 0 {
      samples.push(elapsed)
    }
  }
  samples.sort()
  println(
    "feed \{n} groups, \{edits} single-row edits and idle polls, median us/batch \{samples[2]}",
  )
  assert_true(chart.unwatch(cursor) && cube.detach(chart))
}
