///|
#cfg(target="js")
extern "js" fn expose(
  query : (Int32, Int32, Int32, Int32) -> String,
  load : (String, Bool) -> String,
  download : () -> String,
) -> Unit =
  #| (query, load, download) => Object.assign(globalThis, {
  #|   querySales: (...args) => JSON.parse(query(...args)),
  #|   loadSales: (input, demo = false) => JSON.parse(load(input, demo)),
  #|   exportSales: download
  #| })

///|
#cfg(not(target="js"))
fn expose(
  query : (Int32, Int32, Int32, Int32) -> String,
  _load : (String, Bool) -> String,
  _download : () -> String,
) -> Unit {
  println(query(0, 0, 1, 30))
}

///|
fn main {
  let schema = order_schema()
  let mut current = build(demo(), schema)
  // Commit only after parsing, validation and all view registrations succeed.
  fn load(input : String, reset : Bool) -> String {
    let source = if reset {
      demo()
    } else {
      match read_orders(schema, input) {
        Err(msg) => return @json.to_json(msg).stringify()
        Ok(source) => source
      }
    }
    let board = build(source, schema) catch {
      _ => return @json.to_json("无法创建视图。").stringify()
    }
    current = board
    @json.to_json([source.regions, source.items]).stringify()
  }
  expose((a, p, l, h) => (current.query)(a, p, l, h), load, () => {
    (current.download)()
  })
}
