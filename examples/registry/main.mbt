///|
/// The file adapter projects only these fields from non-yanked versions.
#derive(@json.FromJson)
priv struct Release {
  name : String
  month : Int32
  license : String
}

///|
priv struct Activity {
  versions : Int32
  modules : Int32
  p95 : Int32?
}

///|
/// Keep the same columns for empty months. No observations means a null rank.
impl @json.ToJson for Activity with fn to_json(self) {
  {
    "versions": @json.to_json(self.versions),
    "modules": @json.to_json(self.modules),
    "p95": match self.p95 {
      Some(n) => @json.to_json(n)
      None => @json.null
    },
  }
}

///|
#derive(@json.ToJson)
priv struct Report {
  all : Activity
  selected : Activity
  licenses : Map[String, Int32]
}

///|
/// Number of versions per active module, including modules with one release.
fn activity(
  cube : @cf.Cube[Release],
  by_module : @cf.View[Release],
) -> Activity raise {
  let counts = by_module.bins(include_empty=false).map(b => b.count)
  let distribution = @cf.Cube::new(counts).distribution(x => x.to_int64())
  {
    versions: cube.count(),
    modules: counts.length(),
    p95: distribution.value().nearest(0.95).map(n => n.to_int()),
  }
}

///|
/// Keep all license alternatives visible after selecting a single license.
fn report(
  rows : Array[Release],
  month : Int32,
  license : String,
) -> Report raise {
  let cube = @cf.Cube::new(rows)
  cube.number("month", r => r.month)
  cube.category("license", r => r.license)
  let by_module = cube.group(r => r.name)
  let by_license = cube.group(r => r.license, ignore=["license"])
  ignore(cube.select("month", Range(month, month + 1)))
  let all = activity(cube, by_module)
  ignore(cube.select("license", OneOf([license])))
  let selected = activity(cube, by_module)
  let licenses = Map([])
  for bin in by_license.bins(include_empty=false) {
    licenses[bin.key] = bin.count
  }
  { all, selected, licenses, }
}

///|
#cfg(target="js")
extern "js" fn expose(f : (String, Int32, String) -> String) -> Unit =
  #| f => { globalThis.registryActivity = f }

///|
#cfg(target="js")
fn main {
  expose_benchmark(input => {
    let query = try {
      let rows : Array[(Int32, String)] = @json.from_json(@json.parse(input[:]))
      prepare_query(rows)
    } catch {
      _ => return (_, _, _) => "null"
    }
    query
  })
  expose((input, month, license) => {
    let result = try {
      let rows : Array[Release] = @json.from_json(@json.parse(input[:]))
      report(rows, month, license)
    } catch {
      _ => return "null"
    }
    @json.to_json(result).stringify()
  })
}

///|
#cfg(not(target="js"))
fn main {
  let sample =
    #|[{"name":"demo/a","month":202611,"license":"MIT"},
    #| {"name":"demo/a","month":202611,"license":"MIT"},
    #| {"name":"demo/b","month":202611,"license":"Apache-2.0"}]
  let rows : Array[Release] = @json.from_json(@json.parse(sample[:]))
  println(@json.to_json(report(rows, 202611, "MIT")).stringify())
}
