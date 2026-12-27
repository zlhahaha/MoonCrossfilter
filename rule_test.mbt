///|
test "nested OR and complements respect word boundaries" {
  for n in [0, 1, 63, 64, 65, 127, 128, 129] {
    let data = Array::makei(n, i => i)
    let c = @mooncrossfilter.Cube::new(data)
    c.number("x", x => x)
    c.category("p", x => (x % 2).to_string())
    c.tags("t", x => if x % 3 == 0 { ["a", "b"] } else { ["a"] })
    let rule : @mooncrossfilter.Rule = Every([
      Either([Matches("x", Below(8)), Matches("p", OneOf(["0"]))]),
      Except(Matches("t", OneOf(["b"]))),
    ])
    let expected = data.filter(x => (x < 8 || x % 2 == 0) && x % 3 != 0)
    assert_true(c.query(rule).rows() == expected)
    assert_true(
      c.query(Every([])).count() == n && c.query(Either([])).count() == 0,
    )
    assert_true(c.query(Except(Either([]))).count() == n)
    assert_true(
      c.query(Matches("t", AllOf(["b"]))).rows() == data.filter(i => i % 3 == 0),
    )
    ignore(c.select("x", AtLeast(64)))
    assert_true(
      c.query(rule, selected_only=true).rows() == expected.filter(i => i >= 64),
    )
    assert_true(c.count_rule(rule, ignore=["x"]) == expected.length())
    assert_true(c.query(Matches("p", Any)).count() == n)
  }
}

///|
test "segments share a denominator, do not double count intersections" {
  let c = @mooncrossfilter.Cube::new([1, 2, 3, 4, 5, 6])
  c.number("n", x => x)
  let a : @mooncrossfilter.Rule = Matches("n", Range(1, 4))
  let b : @mooncrossfilter.Rule = Matches("n", Range(2, 5))
  let none : @mooncrossfilter.Rule = Matches("n", Missing)
  let sets = c.segments([("a", a), ("b", b), ("z", none)])
  assert_true(
    sets.population() == 6 &&
    sets.covered() == 4 &&
    sets.unclassified() == [4, 5],
  )
  assert_true(sets.size("b") == Some(3) && sets.size("unknown") == None)
  assert_true(sets.multiplicity() == [2, 2, 2, 0])
  let pair = sets.association("a", "b").unwrap()
  assert_true(pair.both == 2 && pair.neither == 2 && pair.jaccard == Some(0.5))
  assert_true(sets.association("a", "z").unwrap().lift == None)
  assert_true(
    sets.association("a", "?") is None && sets.association("?", "b") is None,
  )
  assert_true(sets.pairs(minimum_overlap=1).length() == 1)
  assert_true(c.query(AtLeastOf(2, [a, b, none])).rows() == [2, 3])
  let duplicate = try {
    let _ = c.segments([("a", a), ("a", b)])
    false
  } catch {
    _ => true
  }
  assert_true(duplicate)
  let invalid = try {
    let _ = c.query(AtLeastOf(2, [a]))
    false
  } catch {
    _ => true
  }
  assert_true(invalid)
  let mut rule = a
  for _ in 0..<130 {
    rule = Except(rule)
  }
  let deep = try {
    let _ = c.query(rule)
    false
  } catch {
    _ => true
  }
  assert_true(deep)
}
