///|
test "bookmark JSON preserves types and arbitrary labels" {
  let c = @mooncrossfilter.Cube::new([1, 2, 3])
  c.number("x", x => x)
  c.tags("labels", x => [x.to_string(), "北"])
  c.category("cat", x => x.to_string())
  let before = c.bookmark()
  ignore(
    c.apply([
      ("x", Windows([(1, 2), (3, 4)])),
      ("labels", AllOf(["北"])),
      ("cat", OneOf(["3"])),
    ]),
  )
  let b = c.bookmark()
  let copy = @mooncrossfilter.Bookmark::decode(b.encode())
  assert_true(b == copy && b.diff(before).length() == 3)
  ignore(c.reset())
  ignore(c.restore(copy))
  assert_true(c.records() == [3])
  let other = @mooncrossfilter.Cube::new([1])
  other.number("cat", x => x)
  let invalid = try {
    let _ = other.restore(copy)
    false
  } catch {
    _ => true
  }
  assert_true(invalid && other.count() == 1)
  c.number("extra", x => x)
  let mismatch = try {
    let _ = c.restore(copy)
    false
  } catch {
    _ => true
  }
  assert_true(mismatch && c.bookmark().diff(copy) == ["extra"])
  for bad in ["{", "{}", "{\"version\":9,\"axes\":[]}"] {
    let rejected = try {
      let _ = @mooncrossfilter.Bookmark::decode(bad)
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
}

///|
test "bounded undo redo tracks filter branches but preserves appended data" {
  let c = @mooncrossfilter.Cube::new([1, 2, 3])
  c.number("x", x => x)
  let h = c.history(capacity=2)
  let initial = c.bookmark()
  ignore(h.apply([("x", AtLeast(2))]))
  ignore(h.apply([("x", AtLeast(2))]))
  assert_true(h.undo_count() == 1)
  ignore(h.apply([("x", AtLeast(3))]))
  ignore(h.apply([("x", AtLeast(4))]))
  c.append([4, 5])
  ignore(h.undo())
  assert_true(c.records() == [3, 4, 5])
  ignore(h.undo())
  assert_true(h.undo() is None && h.redo_count() == 2)
  ignore(h.redo())
  assert_true(c.count() == 3)
  ignore(h.load(initial))
  assert_true(h.redo() is None && c.count() == 5)
  ignore(c.select("x", Below(2)))
  let conflict = try {
    let _ = h.undo()
    false
  } catch {
    _ => true
  }
  assert_true(conflict && !h.in_sync())
  h.rebase()
  assert_true(h.in_sync() && h.undo_count() == 0)
}
