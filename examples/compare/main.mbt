///|
priv struct Expected {
  bins : Array[@cf.Bin]
  changed : Int32
  entered : Int32
  exited : Int32
  size : Int32
}

///|
priv struct Work {
  label : String
  windows : Array[(Int32, Int32)]
  checks : Array[Expected]
}

///|
type Row = (Int32, Int32, Int32)

// Independent source scan, outside timing. Check even empty groups and
// duplicate extrema. The engine must preserve more than the visible count.

///|
fn oracle(
  rows : Array[Row],
  before : (Int32, Int32),
  after : (Int32, Int32),
) -> Expected {
  let sums = Array::make(10, 0L)
  let counts = Array::make(10, 0)
  let lower : Array[Int64?] = Array::make(10, None)
  let upper : Array[Int64?] = Array::make(10, None)
  let mut entered = 0
  let mut exited = 0
  let mut size = 0
  for row in rows {
    let (x, g, v) = row
    let was = x >= before.0 && x < before.1
    let now = x >= after.0 && x < after.1
    if was && !now {
      exited += 1
    }
    if !now {
      continue
    }
    if !was {
      entered += 1
    }
    size += 1
    let amount = v.to_int64()
    sums[g] += amount
    counts[g] += 1
    lower[g] = Some(
      match lower[g] {
        None => amount
        Some(a) => amount.min(a)
      },
    )
    upper[g] = Some(
      match upper[g] {
        None => amount
        Some(a) => amount.max(a)
      },
    )
  }
  let bins : Array[@cf.Bin] = Array::makei(10, i => {
    key: i.to_string(),
    count: counts[i],
    sum: sums[i],
    min: lower[i],
    max: upper[i],
  })
  { bins, changed: entered + exited, entered, exited, size, }
}

///|
fn workload(
  rows : Array[Row],
  label : String,
  windows : Array[(Int32, Int32)],
) -> Work {
  let mut last = windows[windows.length() - 1]
  let checks = windows.map(next => {
    let expected = oracle(rows, last, next)
    last = next
    expected
  })
  { label, windows, checks, }
}

///|
fn measure(
  c : @cf.Cube[Row],
  view : @cf.View[Row],
  work : Work,
  policy : @cf.Strategy,
  rounds : Int32,
) -> (Int32, Int32) raise {
  let last = work.windows[work.windows.length() - 1]
  ignore(c.select("x", Range(last.0, last.1)))
  let mut scans = 0
  let start = @bench.monotonic_clock_start()
  for i in 0..<rounds {
    let j = i % work.windows.length()
    let (lo, hi) = work.windows[j]
    let expected = work.checks[j]
    let (result, used) = c.apply_with([("x", Range(lo, hi))], policy)
    if used == Scan {
      scans += 1
    }
    assert_true(
      result.entered == expected.entered && result.exited == expected.exited,
    )
    assert_true(
      result.touched == expected.changed && c.count() == expected.size,
    )
    assert_true(view.bins() == expected.bins)
  }
  (@bench.monotonic_clock_end(start).to_int(), scans)
}

///|
fn main {
  let rows = Array::makei(100000, i => (i * 7919 % 1000, i % 10, i % 37))
  let c = @cf.Cube::new(rows)
  c.number("x", r => r.0)
  let v = c.group(r => r.1.to_string(), measure=r => r.2.to_int64())
  let cases = []
  for stride in [1, 10, 25, 50, 100, 200] {
    cases.push(
      workload(rows, "step-\{stride}", [(stride, stride + 200), (0, 200)]),
    )
  }
  cases.push(workload(rows, "wide", [(0, 950), (0, 50)]))
  cases.push(
    workload(rows, "mixed", [(1, 201), (301, 501), (302, 502), (0, 200)]),
  )
  let policies : Array[@cf.Strategy] = [Indexed, Scan, Auto]
  let rounds = 20
  println("100000 rows, median microseconds/edit, 5 trials x \{rounds} edits")
  println("case indexed scan auto auto_scans")
  for work in cases {
    let samples : Array[Array[Int32]] = [[], [], []]
    let mut auto_scans = 0
    for policy in policies {
      ignore(measure(c, v, work, policy, 4))
    }
    for trial in 0..<5 {
      for i in 0..<3 {
        let k = (i + trial) % 3
        let (elapsed, scans) = measure(c, v, work, policies[k], rounds)
        samples[k].push(elapsed)
        if k == 2 {
          auto_scans = scans
        }
      }
    }
    let medians = samples.map(xs => {
      xs.sort()
      xs[2] / rounds
    })
    println(
      "\{work.label} \{medians[0]} \{medians[1]} \{medians[2]} \{auto_scans}/\{rounds}",
    )
    assert_true(c.audit() == None)
  }
  tag_workload()
  feed_workload()
}
