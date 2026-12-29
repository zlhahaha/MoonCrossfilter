// Source data is synthetic. A rejected line never enters the cube.

///|
fn main {
  let schema = @table.Schema::new(
    [
      @table.column("id", Text),
      @table.column("region", Text),
      @table.column("day", Integer),
      @table.column("amount", Fixed(2)),
      @table.column("tags", Tags),
      @table.column("discount", Decimal, nullable=true),
    ],
    strict=true,
  )
  let input =
    #|{"id":"A","region":"East","day":1,"amount":"25.00","tags":["sale"],"discount":0.2}
    #|{"id":"B","region":"West","day":1,"amount":"10.00","tags":["sale","web"]}
    #|{"id":"C","region":"East","day":2,"amount":"12.50","tags":["sale","web"]}
    #|{"id":"D","region":"West","day":2,"amount":"-2.00","tags":["refund"]}
    #|{"id":"E","region":"East","day":3,"amount":"1.005","tags":[]}
  let batch = schema.lines(input)
  let rejected = batch.issues()
  assert_true(rejected.length() == 1 && rejected[0].row == 5)
  println("Rejected row \{rejected[0].row} for excess precision")
  let source = batch.bind(["region", "day", "tags", "discount"], partial=true)
  let cube = source.cube()
  let region = schema.label("region")
  let amount = schema.measure("amount")
  let totals = cube.group(region, measure=amount, ignore=["region"])
  let cursor = totals.watch(initial=false)
  let baseline = @report.Frame::bins(totals.bins())
  let history = cube.history()
  ignore(
    history.apply([("region", OneOf(["East"])), ("tags", AllOf(["sale"]))]),
  )
  let patches = totals.poll(cursor).unwrap()
  assert_true(patches.length() == 1 && patches[0].key == "West")
  assert_true(cube.count() == 2 && cube.audit() == None)
  let current = @report.Frame::bins(totals.bins())
  let joined = current.lookup_metrics(baseline, ["key"], [("sum", "prior")])
  let report = joined.derive_metric(
    "growth",
    ChangeFrom(Field("sum"), Field("prior")),
  )
  let ranked = report
    .window([], [@report.sort_key("sum", descending=true)])
    .compute([("rank", Rank), ("share", Proportion("sum"))])
  for bin in totals.bins() {
    let money = schema.format("amount", bin.sum)
    println("\{bin.key} \{money}")
  }
  println(ranked.json().stringify())
  assert_true(ranked.values("growth") == [Some(0.0), Some(0.25)])
  ignore(history.undo())
  assert_true(cube.count() == 4 && totals.get("West").unwrap().sum == 800L)
  // A correction, a new refund and a cancelled order arrive together.
  // Keep C even though this delivery contains no record for it.
  let changes =
    #|{"id":"A","region":"East","day":1,"amount":"24.00","tags":["sale"]}
    #|{"id":"F","region":"East","day":3,"amount":"-1.25","tags":["refund"]}
  let applied = source.patch("id", schema.lines(changes), remove=["D"])
  assert_eq(
    (applied.updated, applied.inserted, applied.deleted),
    (["A"], ["F"], ["D"]),
  )
  assert_eq(cube.count(), 4)
  let east = totals.get("East").unwrap().sum
  assert_eq(east, 3525L)
  assert_eq(totals.get("West").unwrap().sum, 1000L)
  println("East after correction and refund: " + schema.format("amount", east))
}
