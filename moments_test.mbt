///|
test "paired statistics track missing rows and constant axes" {
  let c = @mooncrossfilter.Cube::new([0, 1, 2, 3])
  c.number("x", x => x)
  let stats = c.moments(i => {
    if i == 0 {
      None
    } else {
      Some((i.to_double(), (7 - 2 * i).to_double()))
    }
  })
  let m = stats.value()
  assert_true(m.count() == 3 && m.omitted() == 1)
  assert_true(m.means() == Some((2.0, 3.0)))
  assert_true(m.variances(sample=true) == Some((1.0, 4.0)))
  assert_true(m.deviations(sample=true) == Some((1.0, 2.0)))
  assert_true(m.covariance(sample=true) == Some(-2.0))
  assert_true((m.correlation().unwrap() + 1.0).abs() < 0.000001)
  let line = m.trend().unwrap()
  assert_true(line.predict(4.0) == -1.0 && line.residual_error() == Some(0.0))
  ignore(c.select("x", AtLeast(2)))
  assert_true(
    stats.value().omitted() == 0 &&
    stats.value().trend().unwrap().residual_error() == None,
  )
  ignore(c.select("x", AtLeast(3)))
  assert_true(
    stats.value().trend() is None &&
    stats.value().covariance(sample=true) == None &&
    stats.value().deviations(sample=true) == None,
  )
  ignore(c.select("x", AtLeast(4)))
  let e = stats.value()
  assert_true(
    e.means() == None && e.correlation() == None && e.variances() == None,
  )
  ignore(c.reset())
  assert_true(stats.value().means() == m.means())
}

///|
test "parallel merge remains stable with large offsets" {
  let e = @mooncrossfilter.Moments::empty()
  let a = e.push(1000000001.0, 4.0).push(1000000002.0, 4.0)
  let b = e.push(1000000003.0, 4.0)
  let m = e.merge(a).merge(b).merge(e)
  assert_true(m.variances(sample=true) == Some((1.0, 0.0)))
  assert_true(m.trend().unwrap().r_squared == None)
  assert_true(m.covariance() == Some(0.0))
}
