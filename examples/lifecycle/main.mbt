///|
/// Keep both the live cube and a frozen chart reachable between GC samples.
#cfg(target="js")
extern "js" fn expose(run : (Int32) -> Int32) -> Unit =
  #| run => { globalThis.runLifecycle = run }

///|
#cfg(not(target="js"))
fn expose(run : (Int32) -> Int32) -> Unit {
  for n in [2048, 16, 1024, 16] {
    println(run(n))
  }
}

///|
fn main {
  let cube : @cf.Cube[(Int32, String)] = @cf.Cube::new([])
  cube.number("id", r => r.0)
  cube.category("label", r => r.1)
  cube.tags("tags", r => [r.1, "all"])
  let live = cube.group(_ => "sum", measure=r => r.0.to_int64())
  let mut frozen = cube.group(_ => "last")
  assert_true(cube.detach(frozen))
  fn cycle(n : Int32) -> Int32 raise {
    ignore(cube.reset())
    cube.replace(Array::makei(n, i => (i, "item-\{i}")))
    let chart = cube.group(_ => "last", measure=r => r.0.to_int64())
    let feed = chart.watch(initial=false)
    let count = cube.reduce(() => 0, (s, _) => s + 1, (s, _) => s - 1, s => s)
    let size = n.min(32)
    ignore(cube.apply_with([("id", Below(size))], Scan))
    assert_true(count.value() == size)
    assert_true(
      chart.poll(feed).unwrap().length() == (if n > size { 1 } else { 0 }),
    )
    assert_true(chart.unwatch(feed) && cube.unsubscribe(count))
    assert_true(cube.detach(chart))
    if n > size {
      frozen = chart
    }
    ignore(cube.reset())
    assert_true(
      live.get("sum").unwrap().sum == n.to_int64() * (n - 1).to_int64() / 2L,
    )
    assert_true(frozen.get("last").unwrap().sum == 496L)
    let inventory = cube.inventory()
    assert_true(inventory.views == 1 && inventory.reducers == 0)
    return cube.count()
  }
  expose(n => try! cycle(n))
}
