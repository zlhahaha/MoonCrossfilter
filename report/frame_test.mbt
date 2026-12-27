///|
test "source isolation and post-filtering remain rectangular" {
  let keys = ["a", "b", "c"]
  let values = [Some(3.0), None, Some(9.0)]
  let f = @report.Frame::new([("name", Labels(keys)), ("n", Numbers(values))])
  keys.clear()
  values.clear()
  let copy = f.keys("name")
  copy.clear()
  assert_true(f.length() == 3 && f.keys("name")[1] == "b")
  let g = f.having("n", x => x is Some(_)).where_in("name", ["c", "a"])
  assert_true(g.values("n") == [Some(3.0), Some(9.0)])
  assert_true(g.page(1, 5).keys("name") == ["c"])
  assert_true(g.project(["n", "name"]).columns() == ["n", "name"])
  assert_true(g.add("ok", Labels(["Y", "Y"])).columns().length() == 3)
  assert_true(f.json().stringify().contains("null"))
}

///|
test "reject invalid frame construction and lookup" {
  let f = @report.Frame::new([("a", Labels(["k"]))])
  let a = try {
    let _ = f.values("a")
    false
  } catch {
    _ => true
  }
  let b = try {
    let _ = f.keys("missing")
    false
  } catch {
    _ => true
  }
  let c = try {
    let _ = f.add("b", Labels([]))
    false
  } catch {
    _ => true
  }
  let d = try {
    let _ = f.add("a", Labels(["v"]))
    false
  } catch {
    _ => true
  }
  let e = try {
    let _ = f.project(["a", "a"])
    false
  } catch {
    _ => true
  }
  assert_true(a && b && c && d && e)
}
