///|
/// Column-level quality summary. Distinct counts refer to non-null scalar
/// values or unique tags. For tags, occurrences count distinct row/tag pairs.
pub(all) struct Profile {
  column : Column
  present : Int32
  missing : Int32
  distinct : Int32
  occurrences : Int32
  empty_lists : Int32
  max_frequency : Int32
  minimum : String?
  maximum : String?
}

///|
/// Fraction of accepted rows containing a non-null value.
pub fn Profile::completeness(self : Profile) -> Double? {
  let n = self.present + self.missing
  if n == 0 {
    return None
  }
  Some(self.present.to_double() / n.to_double())
}

///|
/// Check whether a column can serve as a unique non-null textual key for
/// this batch. An empty batch provides no evidence of uniqueness.
pub fn Profile::candidate_key(self : Profile) -> Bool {
  self.column.kind == Text &&
  self.present > 0 &&
  self.missing == 0 &&
  self.distinct == self.present
}

///|
priv struct Scan {
  frequencies : Map[String, Int32]
  mut occurrences : Int32
  mut missing : Int32
  mut max_frequency : Int32
  mut empty_lists : Int32
  mut min_int : Int64?
  mut max_int : Int64?
  mut min_real : Double?
  mut max_real : Double?
}

///|
fn Scan::new() -> Scan {
  {
    frequencies: {},
    occurrences: 0,
    missing: 0,
    max_frequency: 0,
    empty_lists: 0,
    min_int: None,
    max_int: None,
    min_real: None,
    max_real: None,
  }
}

///|
fn Scan::add(self : Scan, label : String) -> Unit {
  let n = self.frequencies.get_or_default(label, 0) + 1
  self.frequencies[label] = n
  self.occurrences += 1
  self.max_frequency = self.max_frequency.max(n)
}

///|
fn Scan::whole(self : Scan, n : Int64) -> Unit {
  self.add(n.to_string())
  self.min_int = Some(
    match self.min_int {
      None => n
      Some(prev) => n.min(prev)
    },
  )
  self.max_int = Some(
    match self.max_int {
      None => n
      Some(prev) => n.max(prev)
    },
  )
}

///|
fn Scan::observe(self : Scan, value : Value) -> Unit {
  match value {
    Absent => self.missing += 1
    Whole(n) => self.whole(n.to_int64())
    Units(n) => self.whole(n)
    Label(s) => self.add(s)
    Boolean(flag) => self.add(flag.to_string())
    Real(x) => {
      self.add(if x == 0.0 { "0" } else { x.to_string() })
      self.min_real = Some(
        match self.min_real {
          None => x
          Some(prev) => x.min(prev)
        },
      )
      self.max_real = Some(
        match self.max_real {
          None => x
          Some(prev) => x.max(prev)
        },
      )
    }
    List(tags) => {
      if tags.is_empty() {
        self.empty_lists += 1
      }
      let distinct = Map([])
      for tag in tags {
        if !distinct.contains(tag) {
          self.add(tag)
          distinct[tag] = true
        }
      }
    }
  }
}

///|
fn Scan::finish(self : Scan, col : Column, count : Int32) -> Profile {
  let scale = match col.kind {
    Fixed(n) => n
    _ => 0
  }
  fn boundary(integer : Int64?, real : Double?) -> String? {
    match integer {
      Some(n) => Some(format_units(n, scale))
      None => real.map(x => x.to_string())
    }
  }
  {
    column: col,
    present: count - self.missing,
    missing: self.missing,
    occurrences: self.occurrences,
    distinct: self.frequencies.length(),
    max_frequency: self.max_frequency,
    empty_lists: self.empty_lists,
    minimum: boundary(self.min_int, self.min_real),
    maximum: boundary(self.max_int, self.max_real),
  }
}

///|
/// Scan only accepted records. One temporary frequency map is retained at a
/// time, so auxiliary memory follows the largest individual cardinality.
pub fn Batch::profile(self : Batch) -> Array[Profile] {
  let results = []
  for i, col in self.schema.columns {
    let scan = Scan::new()
    for row in self.records {
      scan.observe(row.values[i])
    }
    results.push(scan.finish(col, self.records.length()))
  }
  results
}

///|
/// Summarize import failures by column and reason with the first source row.
pub(all) struct IssueGroup {
  column : String?
  reason : Reason
  first_row : Int32
  count : Int32
}

///|
/// Aggregate diagnostics in first-seen order without retaining raw input.
pub fn Batch::diagnostics(self : Batch) -> Array[IssueGroup] {
  let groups : Array[IssueGroup] = []
  let candidates = Map([])
  for issue in self.problems {
    let indices : Array[Int32] = candidates.get_or_init(issue.column, () => [])
    let mut found = false
    for i in indices {
      let group = groups[i]
      if group.reason == issue.reason {
        groups[i] = { ..group, count: group.count + 1, }
        found = true
        break
      }
    }
    if !found {
      indices.push(groups.length())
      groups.push({
        column: issue.column,
        reason: issue.reason,
        first_row: issue.row,
        count: 1,
      })
    }
  }
  groups
}
