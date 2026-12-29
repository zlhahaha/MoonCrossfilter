///|
fn tag_workload() -> Unit raise {
  // Half the catalog carries a popular tag. Each rare tag has 100 rows.
  let rows = Array::makei(100000, i => i)
  let cube = @cf.Cube::new(rows)
  cube.tags("labels", i => {
    let keys = if i % 2 == 0 { ["popular"] } else { [] }
    if i % 1000 < 2 {
      keys.push("new")
    }
    if i % 1000 >= 2 && i % 1000 < 4 {
      keys.push("sale")
    }
    keys
  })
  let view = cube.group(_ => "total", measure=i => (i % 1000).to_int64())
  for intersection in [false, true] {
    let cases : Array[@cf.Filter] = ["new", "sale"].map(key => {
      if intersection {
        AllOf(["popular", key])
      } else {
        OneOf(["popular", key])
      }
    })
    let label = if intersection { "all" } else { "any" }
    let checks = [0, 1].map(j => {
      let subset = rows.filter(i => {
        let popular = i % 2 == 0
        let rare = i % 1000 / 2 == j
        if intersection {
          popular && rare
        } else {
          popular || rare
        }
      })
      (
        subset.length(),
        subset.fold(init=0L, (total, i) => total + (i % 1000).to_int64()),
      )
    })
    ignore(cube.select("labels", cases[1]))
    let timings = []
    for trial in 0..<6 {
      let start = @bench.monotonic_clock_start()
      for i in 0..<20 {
        let k = i % 2
        let (diff, _) = cube.apply_with([("labels", cases[k])], Auto)
        let bin = view.get("total").unwrap()
        assert_true(
          diff.touched == 200 && diff.entered == 100 && diff.exited == 100,
        )
        assert_true(
          (bin.count, bin.sum) == checks[k] && cube.count() == bin.count,
        )
      }
      let elapsed = @bench.monotonic_clock_end(start).to_int()
      if trial > 0 {
        timings.push(elapsed)
      }
    }
    timings.sort()
    println("tags-\{label} auto us/edit \{timings[2] / 20}")
    assert_true(cube.audit() == None)
  }
}
