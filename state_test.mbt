///|
test "input and saved selections do not alias mutable arrays" {
  let data = ["a", "b", "c", "a"]
  let c = @mooncrossfilter.Cube::new(data)
  data.clear()
  c.category("x", x => x)
  let keys = ["a"]
  ignore(c.select("x", OneOf(keys)))
  keys.clear()
  let saved = c.filters()
  ignore(c.reset())
  ignore(c.apply(saved))
  if saved[0].1 is OneOf(xs) {
    xs.clear()
  }
  c.append(["a"])
  assert_true(c.count() == 3 && c.page(1, 8) == ["a", "a"])
  assert_true(c.page(-1, 2, ignore=["x"]) == ["a", "b"])
  assert_true(c.page(0, 0).is_empty() && c.page(3, 1).is_empty())
  assert_true(c.excluded_by(1) == Some(["x"]) && c.excluded_by(5) == None)
  assert_true(c.reset().entered == 2)
}

///|
test "failed batch leaves all previous constraints intact" {
  let c = @mooncrossfilter.Cube::new([1, 2])
  c.number("a", x => x)
  c.number("b", x => x)
  ignore(c.select("a", Range(2, 3)))
  let cases : Array[Array[(String, @mooncrossfilter.Filter)]] = [
    [("a", Any), ("b", Range(7, 0))],
    [("a", Any), ("b", OneOf([]))],
    [("a", Any), ("a", Any)],
    [("a", Any), ("?", Any)],
  ]
  for edits in cases {
    let result = Ok(c.apply(edits)) catch { e => Err(e) }
    assert_true(result is Err(_))
    assert_true(c.records() == [2] && c.count() == 1)
  }
  assert_true((Ok(c.category("a", _ => "")) catch { e => Err(e) }) is Err(_))
  assert_true(
    (Ok(c.group(_ => "", ignore=["bad"])) catch { e => Err(e) }) is Err(_),
  )
}

///|
test "all 64 bits are independent" {
  let c = @mooncrossfilter.Cube::new([0])
  for i in 0..<64 {
    c.number(i.to_string(), x => x)
  }
  assert_true(
    (Ok(c.number("overflow", x => x)) catch { e => Err(e) }) is Err(_),
  )
  ignore(c.apply([("0", Range(1, 1)), ("63", Range(1, 1))]))
  assert_true(c.excluded_by(0) == Some(["0", "63"]))
  assert_true(c.records(ignore=["0"]).is_empty())
  assert_true(c.records(ignore=["63", "0"]) == [0])
}

///|
test "restore range and unconstrained axis after exploring alternatives" {
  let c = @mooncrossfilter.Cube::new([1, 2, 3, 4])
  c.number("b", x => x)
  c.category("a", x => x.to_string())
  ignore(c.select("b", Range(2, 4)))
  let state = c.filters()
  assert_true(state[0].0 == "a" && state[0].1 is Any)
  ignore(c.apply([("b", Any), ("a", OneOf([]))]))
  assert_true(c.count() == 0)
  ignore(c.apply(state))
  assert_true(c.records() == [2, 3])
}
