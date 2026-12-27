///|
test "histogram tails, nulls and brush filters agree" {
  let c = @mooncrossfilter.Cube::new([
    None,
    Some(-2),
    Some(0),
    Some(9),
    Some(10),
    Some(20),
  ])
  c.optional_number("x", x => x)
  let cuts = @mooncrossfilter.Buckets::regular(0, 10, 2)
  let hist = c.histogram(cuts, x => x)
  let before = hist.value()
  assert_true(before.count() == 5 && before.missing() == 1)
  assert_true(before.at(9).sum == 9L && before.at(20).count == 1)
  assert_true(before.at(10).cumulative == 4)
  assert_true(before.distance(before) == Some(0.0))
  for i, bar in before.bars() {
    ignore(c.select("x", cuts.filter(i).unwrap()))
    assert_true(c.count() == bar.count)
    assert_true(hist.value().count() == bar.count)
  }
  let last = hist.value()
  ignore(c.select("x", Below(0)))
  assert_true(hist.value().distance(last) == Some(1.0))
  ignore(c.select("x", Missing))
  assert_true(hist.value().distance(last) == None)
  let one = @mooncrossfilter.Buckets::new([])
  ignore(c.select("x", one.filter(0).unwrap()))
  assert_true(c.count() == 5 && cuts.filter(4) is None)
}

///|
test "reject duplicate cuts, width errors and overflow" {
  let duplicate = try {
    let _ = @mooncrossfilter.Buckets::new([3, 3])
    false
  } catch {
    _ => true
  }
  assert_true(duplicate)
  for p in [(0, 0, 1), (0, 1, 1000001), (2147483647, 1, 2)] {
    let failed = try {
      let _ = @mooncrossfilter.Buckets::regular(p.0, p.1, p.2)
      false
    } catch {
      _ => true
    }
    assert_true(failed)
  }
}
