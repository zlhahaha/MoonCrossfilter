///|
#derive(@json.ToJson)
priv struct Snapshot {
  count : Int32
  cents : Int64
  touched : Int32
  entered : Int32
  exited : Int32
  scan : Bool
  regions : Array[Int32]
  items : Array[Int32]
  days : Array[Int32]
  recovery : Array[(Array[String], Int32)]
}

///|
priv struct Dashboard {
  query : (Int32, Int32, Int32, Int32) -> String
  download : () -> String
}

///|
fn build(source : Source, schema : @table.Schema) -> Dashboard raise {
  let c = @cf.Cube::new(source.orders)
  c.category("area", r => r.region)
  c.category("item", r => r.item)
  c.number("day", r => r.day)
  let area = c.group(r => r.region, ignore=["area"])
  let product = c.group(r => r.item, ignore=["item"])
  let trend = c.group(r => r.day.to_string(), ignore=["day"])
  let total = c.group(_ => "*", measure=r => r.cents)
  fn selection(keys : Array[String], bits : Int32) -> @cf.Filter {
    if bits == 0 {
      return Any
    }
    let active = []
    for i, key in keys {
      if (bits & (1 << i)) != 0 {
        active.push(key)
      }
    }
    OneOf(active)
  }
  fn query(a : Int32, p : Int32, lo : Int32, hi : Int32) -> String {
    let (diff, strategy) = c.apply_with(
      [
        ("area", selection(source.regions, a)),
        ("item", selection(source.items, p)),
        ("day", Range(lo, hi + 1)),
      ],
      Auto,
    ) catch {
      _ => return "null"
    }
    let result : Snapshot = {
      recovery: if c.count() == 0 {
        c.relaxations(3).map(r => (r.clear, r.recovered))
      } else {
        []
      },
      count: c.count(),
      cents: total.get("*").unwrap().sum,
      touched: diff.touched,
      entered: diff.entered,
      exited: diff.exited,
      scan: strategy == Scan,
      regions: source.regions.map(k => area.get(k).unwrap().count),
      items: source.items.map(k => product.get(k).unwrap().count),
      days: Array::makei(30, i => {
        match trend.get((i + 1).to_string()) {
          Some(bin) => bin.count
          None => 0
        }
      }),
    }
    @json.to_json(result).stringify()
  }
  fn download() -> String {
    let rows : Array[Receipt] = (try! c.records()).map(r => {
      let amount = try! schema.format("amount", r.cents)
      { region: r.region, item: r.item, day: r.day, amount, }
    })
    @json.to_json(rows).stringify()
  }
  { query, download, }
}
