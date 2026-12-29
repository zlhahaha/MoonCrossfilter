///|
#cfg(target="js")
extern "js" fn expose_benchmark(
  build : (String) -> (Int32, Int32, Int32) -> String,
) -> Unit =
  #| build => { globalThis.createReleaseQuery = build }

///|
/// Index the UTC day once and reuse the same live license view for every edit.
#cfg(target="js")
fn prepare_query(
  rows : Array[(Int32, String)],
) -> ((Int32, Int32, Int32) -> String) raise {
  let cube = @cf.Cube::new(rows)
  cube.number("day", row => row.0)
  let licenses = cube.group(row => row.1)
  (start, end, mode) => {
    let strategy : @cf.Strategy = match mode {
      0 => Indexed
      1 => Scan
      2 => Auto
      _ => return "null"
    }
    let (_, used) = cube.apply_with([("day", Range(start, end))], strategy) catch {
      _ => return "null"
    }
    let bins = Map([])
    for bin in licenses.bins(include_empty=false) {
      bins[bin.key] = bin.count
    }
    let output : Json = {
      "scan": @json.to_json(used == Scan),
      "bins": @json.to_json(bins),
    }
    output.stringify()
  }
}
