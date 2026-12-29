///|
test "timestamp offsets preserve population variance even between representable means" {
  let t = 10000000000000000.0
  let a = @mooncrossfilter.Moments::empty().push(t, 0.0)
  let b = @mooncrossfilter.Moments::empty().push(t + 2.0, 2.0)
  for m in [a.push(t + 2.0, 2.0), b.push(t, 0.0), a.merge(b), b.merge(a)] {
    assert_eq(m.variances(), Some((1.0, 1.0)))
    assert_eq(m.covariance(), Some(1.0))
    assert_eq(m.trend().unwrap().slope, 1.0)
  }
}

///|
test "a finite population variance may have a nonrepresentable unnormalized sum" {
  let m = @mooncrossfilter.Moments::empty()
    .push(-1.0e154, 1.0)
    .push(1.0e154, -1.0)
  assert_eq(m.variances().unwrap().0, 1.0e308)
  assert_eq(m.deviations().unwrap().0, 1.0e154)
  assert_true((m.correlation().unwrap() + 1.0).abs() < 1.0e-12)
}

///|
test "paired statistics remain dimensionless across opposite measurement scales" {
  let e = @mooncrossfilter.Moments::empty()
  let a = e.push(-1.0e300, 1.0e-300)
  let b = e.push(1.0e300, -1.0e-300)
  for m in [a.merge(b), a.push(1.0e300, -1.0e-300)] {
    assert_eq(m.deviations(), Some((1.0e300, 1.0e-300)))
    assert_true((m.covariance().unwrap() + 1.0).abs() < 1.0e-12)
    assert_true((m.correlation().unwrap() + 1.0).abs() < 1.0e-12)
  }
}

///|
test "two opposite finite readings have a finite mean even if their difference overflows" {
  let m = @mooncrossfilter.Moments::empty()
    .push(-1.0e308, 1.0e308)
    .push(1.0e308, -1.0e308)
  assert_eq(m.means(), Some((0.0, 0.0)))
  assert_eq(m.deviations(), Some((1.0e308, 1.0e308)))
  assert_true((m.trend().unwrap().slope + 1.0).abs() < 1.0e-12)
}

///|
test "changing scale on live views restores all pairs after an outlier leaves" {
  let c = @mooncrossfilter.Cube::new([0, 1, 2, 3])
  c.number("i", x => x)
  let points = (i : Int32) => {
    match i {
      0 => Some((-1.0e-300, 1.0e-300))
      1 => Some((1.0e-300, -1.0e-300))
      2 => Some((1.0e300, 1.0e300))
      _ => None
    }
  }
  let live = c.moments(points)
  let grouped = c.group_moments(_ => "x", points)
  for _ in 0..<3 {
    ignore(c.select("i", Below(2)))
    for state in [live.value(), grouped.value()[0].result] {
      assert_eq(state.deviations(), Some((1.0e-300, 1.0e-300)))
      assert_true((state.correlation().unwrap() + 1.0).abs() < 1.0e-12)
    }
    ignore(c.reset())
    assert_eq(live.value().omitted(), 1)
  }
}

///|
test "push and partition merge agree for linear readings from subnormal to large scales" {
  for
    unit in [
      0x1.0p-1050, 0x1.0p-401, 0x1.0p-400, 1.0, 0x1.0p399, 0x1.0p401, 0x1.0p1000,
    ] {
    let mut left = @mooncrossfilter.Moments::empty()
    let mut right = @mooncrossfilter.Moments::empty()
    let mut direct = @mooncrossfilter.Moments::empty()
    for i in 0..<9 {
      let x = (i - 4).to_double() * unit
      direct = direct.push(x, -x)
      if i < 5 {
        left = left.push(x, -x)
      } else {
        right = right.push(x, -x)
      }
    }
    for m in [direct, left.merge(right), right.merge(left)] {
      assert_true((m.means().unwrap().0 / unit).abs() < 1.0e-12)
      assert_true((m.correlation().unwrap() + 1.0).abs() < 1.0e-12)
      assert_true((m.trend().unwrap().slope + 1.0).abs() < 1.0e-12)
    }
  }
}
