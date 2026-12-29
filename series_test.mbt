///|
test "fixed-grid series distinguishes gaps, empty tails and cancellations" {
  let grid = @mooncrossfilter.Timeline::new(-10, 10, 6)
  let c = @mooncrossfilter.Cube::new([
    (-20, 1),
    (-10, 5),
    (0, 2),
    (2, -2),
    (30, 10),
    (50, 7),
  ])
  c.number("time", r => r.0)
  let line = c.series(grid, r => r.0, measure=r => r.1.to_int64())
  let context = c.series(grid, r => r.0, ignore=["time"])
  let s = line.value()
  assert_true(
    s.outside() == (1, 1) &&
    s.points().map(w => w.sum) == [5L, 0L, 0L, 0L, 10L, 0L],
  )
  assert_true(s.cumulative()[4].sum == 15L)
  assert_true(s.gaps().length() == 2 && s.gaps(minimum=2)[0].start == 10)
  assert_true(s.window(1, 2).unwrap().mean() == Some(0.0))
  assert_true(s.window(2, 3).unwrap().mean() == None && s.window(-1, 2) is None)
  assert_true(s.rolling(2).map(w => w.count) == [3, 2, 0, 1, 1])
  assert_true(
    s.rolling(2, partial=true).length() == 6 && s.rolling(0).is_empty(),
  )
  assert_true(s.resample(4).map(w => w.sum) == [5L, 10L])
  assert_true(
    s.resample(4, keep_tail=false).length() == 1 && s.resample(0).is_empty(),
  )
  assert_true(s.compare_periods(1, 4)[0].growth() == Some(1.0))
  assert_true(
    s.compare_periods(1, 1)[1].growth() == None &&
    s.compare_periods(4, 4).is_empty(),
  )
  assert_true(grid.brush(2, 8) is None)
  ignore(c.select("time", grid.brush(1, 2).unwrap()))
  assert_true(
    line.value().outside() == (0, 0) && line.value().points()[0].count == 0,
  )
  assert_true(context.value().points()[0].count == 1)
  c.append([(3, 5)])
  assert_true(line.value().points()[1].sum == 5L && s.points()[1].sum == 0L)
}

///|
test "wide grids avoid Int32 subtraction overflow" {
  let grid = @mooncrossfilter.Timeline::new(-2000000000, 1000000000, 4)
  assert_true(grid.period(1900000000) == Some(3))
  assert_true(grid.period(2000000000) == None)
  for p in [(0, 0, 2), (0, 2, 1000001), (2147483647, 1, 3)] {
    let bad = try {
      let _ = @mooncrossfilter.Timeline::new(p.0, p.1, p.2)
      false
    } catch {
      _ => true
    }
    assert_true(bad)
  }
}

///|
test "growth preserves single minor units and handles opposite Int64 extremes" {
  let grid = @mooncrossfilter.Timeline::new(0, 1, 2)
  fn change(a : Int64, b : Int64) -> Double? raise {
    let c = @mooncrossfilter.Cube::new([(0, a), (1, b)])
    c.series(grid, r => r.0, measure=r => r.1).value().compare_periods(1, 1)[0].growth()
  }
  let base = 9007199254740992L
  assert_eq(change(base, base + 1L), Some(1.0 / base.to_double()))
  assert_eq(change(-base, -base - 1L), Some(-1.0 / base.to_double()))
  assert_eq(change(-9223372036854775808L, 9223372036854775807L), Some(2.0))
  assert_eq(change(9223372036854775807L, -9223372036854775808L), Some(-2.0))
}
