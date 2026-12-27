///|
test "audit identifies corrupted mask, cached total and multiplicity" {
  let c = Cube::new([1, 2])
  c.number("n", x => x)
  let view = c.group(_ => "all", measure=x => x.to_int64())
  c.masks[0] = 1UL
  assert_true(c.audit() == Some(VisibilityMismatch(0)))
  c.reindex()
  c.selected = 0
  assert_true(c.audit() == Some(CountMismatch(2, 0)))
  c.reindex()
  view.groups["all"].sum = 7L
  assert_true(c.audit() == Some(SummaryMismatch(0, "all")))
  c.reindex()
  view.groups["all"].weights[1L] = 5
  assert_true(c.audit() == Some(SummaryMismatch(0, "all")))
  c.reindex()
  assert_true(c.audit() == None)
}

///|
test "externally decoded invalid schema cannot change a live selection" {
  let c = Cube::new([1, 2, 3])
  c.number("x", x => x)
  let spec : SavedAxis = { name: "x", family: Numeric, filter: Below(3), }
  let duplicate : Bookmark = { version: 1, axes: [spec, spec], }
  let huge : Bookmark = { version: 1, axes: Array::make(65, spec), }
  for value in [duplicate, huge] {
    let rejected = try {
      let _ = Bookmark::decode(value.encode())
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
  let incompatible : Bookmark = { version: 2, axes: [spec], }
  let failed = try {
    let _ = c.restore(incompatible)
    false
  } catch {
    _ => true
  }
  assert_true(failed && c.count() == 3)
}

///|
test "history rejects stale writers across all entry points" {
  let c = Cube::new([1, 2, 3])
  let h = c.history()
  let initial = c.bookmark()
  c.number("n", x => x)
  let stale = try {
    let _ = h.load(initial)
    false
  } catch {
    _ => true
  }
  let conflict = try {
    let _ = h.apply([])
    false
  } catch {
    _ => true
  }
  let wrong = try {
    let _ = c.toggle_filter("n", "x")
    false
  } catch {
    _ => true
  }
  assert_true(stale && conflict && wrong)
}

///|
test "skewed blockers rank by direct recovery" {
  let c = Cube::new([None, Some(1), Some(1), Some(1), Some(3)])
  c.optional_number("n", x => x)
  c.category("x", x => if x == Some(1) { "a" } else { "b" })
  let d = c.distribution(r => {
    (match r {
      None => 0
      Some(n) => n
    }).to_int64()
  })
  assert_true(d.value().rank(-1L) == 0)
  assert_true(c.query(Matches("n", Missing)).count() == 1)
  ignore(c.apply([("x", OneOf(["b"])), ("n", Below(3))]))
  assert_true(c.relaxations(1, candidate_limit=1)[0].direct == 3)
}
