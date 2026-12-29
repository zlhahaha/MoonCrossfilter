///|
priv struct Order {
  region : String
  item : String
  day : Int32
  cents : Int64
}

///|
priv struct Source {
  orders : Array[Order]
  regions : Array[String]
  items : Array[String]
}

///|
fn demo() -> Source {
  let regions = ["北区", "南区", "东区", "西区"]
  let items = ["咖啡", "茶", "可可"]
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
      cents: (12 + product * 4 + random(15)).to_int64() * 100L,
    }
  })
  { orders, regions, items, }
}

///|
fn read_orders(
  schema : @table.Schema,
  input : String,
) -> Result[Source, String] {
  let batch = schema.decode(input) catch {
    _ => return Err("请提供 JSON 数组，检查语法和重复字段。")
  }
  if batch.issues() is [issue, ..] {
    let field = issue.column.unwrap_or("记录")
    let hint = match issue.reason {
      InvalidAmount => "金额需为十进制，最多两位小数"
      UnexpectedField => "未声明的字段"
      MissingRequired => "缺少必填值"
      ExpectedInteger => "日期需为整数"
      ExpectedText => "需为文本"
      _ => "需为订单对象"
    }
    return Err("第 \{issue.row} 条 · \{field} · \{hint}")
  }
  if batch.count() < 1 || batch.count() > 50000 {
    return Err("请选择含 1 至 50,000 条订单的文件。")
  }
  let regions = []
  let items = []
  let orders = []
  let rows = batch.rows() catch { _ => return Err("订单校验失败。") }
  for i, row in rows {
    let region = row.text("region").unwrap()
    let item = row.text("item").unwrap()
    let cents = row.units("amount").unwrap()
    let day = row.integer("day").unwrap()
    if day < 1 || day > 30 {
      return Err("第 \{i+1} 条 · day 需在 1 至 30 之间。")
    }
    // Keep all totals exact in both MoonBit Int64 and JS Number.
    if cents < -100000000L || cents > 100000000L {
      return Err(
        "第 \{i+1} 条 · 单笔金额绝对值上限为 100 万元。",
      )
    }
    if region.trim().is_empty() ||
      item.trim().is_empty() ||
      region.length() > 32 ||
      item.length() > 32 {
      return Err(
        "第 \{i+1} 条 · 地区和商品名需为 1 至 32 个字符。",
      )
    }
    if !regions.contains(region) {
      regions.push(region)
    }
    if !items.contains(item) {
      items.push(item)
    }
    if regions.length() > 20 || items.length() > 20 {
      return Err("演示看板的地区和商品分别最多支持 20 种。")
    }
    orders.push({ region, item, day, cents, })
  }
  Ok({ orders, regions, items, })
}

///|
#derive(@json.ToJson)
priv struct Receipt {
  region : String
  item : String
  day : Int32
  amount : String
}

///|
fn order_schema() -> @table.Schema raise @table.TableError {
  @table.Schema::new(
    [
      @table.column("region", Text),
      @table.column("item", Text),
      @table.column("day", Integer),
      @table.column("amount", Fixed(2)),
    ],
    strict=true,
  )
}
