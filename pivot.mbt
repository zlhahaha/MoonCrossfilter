///|
priv struct Grid {
  rows : Map[String, Acc]
  columns : Map[String, Acc]
  cells : Map[String, Map[String, Acc]]
  total : Acc
}

///|
fn Grid::new() -> Grid {
  { rows: {}, columns: {}, cells: {}, total: Acc::empty(), }
}

///|
fn adjust_key(
  groups : Map[String, Acc],
  key : String,
  value : Int64,
  sign : Int32,
) -> Unit {
  let acc = groups.get_or_init(key, Acc::empty)
  acc.adjust(value, sign)
  if acc.count == 0 {
    groups.remove(key)
  }
}

///|
fn Grid::edit(
  self : Grid,
  row : String,
  column : String,
  weight : Int64,
  sign : Int32,
) -> Grid {
  let bucket = self.cells.get_or_init(row, () => Map([]))
  adjust_key(bucket, column, weight, sign)
  if bucket.is_empty() {
    self.cells.remove(row)
  }
  adjust_key(self.rows, row, weight, sign)
  adjust_key(self.columns, column, weight, sign)
  self.total.adjust(weight, sign)
  self
}

///|
/// An immutable sparse cross-tabulation with independent row and column totals.
struct Pivot {
  rows : Map[String, Bin]
  columns : Map[String, Bin]
  cells : Map[String, Map[String, Bin]]
  overall : Bin
}

///|
/// A single observation in a sparse pivot result.
pub(all) struct Cell {
  row : String
  column : String
  stats : Bin
}

///|
fn freeze_groups(groups : Map[String, Acc]) -> Map[String, Bin] {
  let result = Map([])
  for key, a in groups {
    result[key] = a.snapshot(key)
  }
  result
}

///|
fn Grid::freeze(self : Grid) -> Pivot {
  let cells = Map([])
  for row, bucket in self.cells {
    cells[row] = freeze_groups(bucket)
  }
  {
    rows: freeze_groups(self.rows),
    columns: freeze_groups(self.columns),
    cells,
    overall: self.total.snapshot(""),
  }
}

///|
/// Track a sparse two-dimensional table. Row and column keys are stored
/// independently and may contain arbitrary separator characters.
pub fn[T] Cube::pivot(
  self : Cube[T],
  row : (T) -> String,
  column : (T) -> String,
  measure~ : (T) -> Int64 = _ => 1L,
  ignore~ : Array[String] = [],
) -> Live[Pivot] raise FilterError {
  self.reduce(
    Grid::new,
    (s, r) => s.edit(row(r), column(r), measure(r), 1),
    (s, r) => s.edit(row(r), column(r), measure(r), -1),
    Grid::freeze,
    ignore~,
  )
}

///|
fn sorted_labels(groups : Map[String, Bin]) -> Array[String] {
  let labels = groups.keys().to_array()
  labels.sort()
  labels
}

///|
/// Sorted labels of nonempty rows.
pub fn Pivot::row_keys(self : Pivot) -> Array[String] {
  sorted_labels(self.rows)
}

///|
/// Sorted labels of nonempty columns.
pub fn Pivot::column_keys(self : Pivot) -> Array[String] {
  sorted_labels(self.columns)
}

///|
/// Overall totals. The key is empty.
pub fn Pivot::total(self : Pivot) -> Bin {
  self.overall
}

///|
/// A row subtotal, absent for an unknown or empty row.
pub fn Pivot::row_total(self : Pivot, row : String) -> Bin? {
  self.rows.get(row)
}

///|
/// A column subtotal, absent for an unknown or empty column.
pub fn Pivot::column_total(self : Pivot, column : String) -> Bin? {
  self.columns.get(column)
}

///|
/// Occupied cell. The bin's key is the column label.
pub fn Pivot::cell(self : Pivot, row : String, column : String) -> Bin? {
  match self.cells.get(row) {
    Some(bucket) => bucket.get(column)
    None => None
  }
}

///|
/// Materialize occupied cells in row-major order without a Cartesian product.
pub fn Pivot::entries(self : Pivot) -> Array[Cell] {
  let cells = []
  for row in self.row_keys() {
    let bucket = self.cells[row]
    for column in sorted_labels(bucket) {
      cells.push({ row, column, stats: bucket[column], })
    }
  }
  cells
}

///|
/// Select the denominator for a comparison across a contingency table.
pub(all) enum Margin {
  ByRow
  ByColumn
  Overall
}

///|
fn Pivot::denominator(
  self : Pivot,
  row : String,
  column : String,
  margin : Margin,
) -> Bin? {
  match margin {
    ByRow => self.row_total(row)
    ByColumn => self.column_total(column)
    Overall => Some(self.overall)
  }
}

///|
/// Fraction of records, including zero for empty cells in a known margin.
pub fn Pivot::share(
  self : Pivot,
  row : String,
  column : String,
  margin : Margin,
) -> Double? {
  guard self.denominator(row, column, margin) is Some(d) else { return None }
  if d.count == 0 {
    return None
  }
  let numerator = match self.cell(row, column) {
    None => 0
    Some(bin) => bin.count
  }
  Some(numerator.to_double() / d.count.to_double())
}

///|
/// Ratio of sums. Negative inputs can produce values outside [0,1].
pub fn Pivot::sum_share(
  self : Pivot,
  row : String,
  column : String,
  margin : Margin,
) -> Double? {
  guard self.denominator(row, column, margin) is Some(d) else { return None }
  if d.sum == 0L {
    return None
  }
  let numerator = match self.cell(row, column) {
    None => 0L
    Some(bin) => bin.sum
  }
  Some(numerator.to_double() / d.sum.to_double())
}

///|
/// Expected count under independent row and column membership.
pub fn Pivot::expected(self : Pivot, row : String, column : String) -> Double? {
  guard self.row_total(row) is Some(r) else { return None }
  guard self.column_total(column) is Some(c) else { return None }
  Some(
    r.count.to_double() * c.count.to_double() / self.overall.count.to_double(),
  )
}

///|
/// Observed divided by expected frequency. Unknown margins have no lift.
pub fn Pivot::lift(self : Pivot, row : String, column : String) -> Double? {
  guard self.expected(row, column) is Some(expected) else { return None }
  match self.cell(row, column) {
    None => Some(0.0)
    Some(b) => Some(b.count.to_double() / expected)
  }
}
