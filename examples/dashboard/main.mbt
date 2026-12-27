///|
priv struct Order {
  region : String
  item : String
  day : Int32
  amount : Int32
}

///|
#cfg(target="js")
extern "js" fn expose(f : (Int32, Int32, Int32, Int32) -> String) -> Unit =
  #|f => { globalThis.querySales = f }

///|
fn main {
  let regions = ["North", "South", "East", "West"]
  let items = ["Coffee", "Tea", "Cocoa"]
  let mut seed = 42
  fn random(n : Int32) -> Int32 {
    seed = seed * 48271 % 32749
    seed % n
  }
  let orders : Array[Order] = Array::makei(12000, _ => {
    let day = random(30) + 1
    let r = random(4)
    let product = if random(4) == 0 { (r + day / 10) % 3 } else { random(3) }
    {
      region: regions[r],
      item: items[product],
      day,
      amount: 12 + product * 4 + random(15),
    }
  })
  let c = @cf.Cube::new(orders)
  c.category("area", r => r.region)
  c.category("item", r => r.item)
  c.number("day", r => r.day)
  let area = c.group(r => r.region, ignore=["area"])
  let product = c.group(r => r.item, ignore=["item"])
  let trend = c.group(r => r.day.to_string(), ignore=["day"])
  let total = c.group(_ => "*", measure=r => r.amount.to_int64())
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
    let diff = c.apply([
      ("area", selection(regions, a)),
      ("item", selection(items, p)),
      ("day", Range(lo, hi + 1)),
    ]) catch {
      _ => return ""
    }
    let values = [
      c.count().to_string(),
      total.bins()[0].sum.to_string(),
      diff.touched.to_string(),
    ]
    for key in regions {
      values.push(area.get(key).unwrap().count.to_string())
    }
    for key in items {
      values.push(product.get(key).unwrap().count.to_string())
    }
    for day in 1..<31 {
      values.push(trend.get(day.to_string()).unwrap().count.to_string())
    }
    values.join(",")
  }
  expose(query)
}

///|
#cfg(not(target="js"))
fn expose(f : (Int32, Int32, Int32, Int32) -> String) -> Unit {
  println(f(0, 0, 1, 30))
}
