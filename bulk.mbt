// Rows sharing a group and measurement contribute to the same multiplicity.
// Accumulate signed counts during a scan and edit the ordered tree once per
// changed value. Custom reducers still receive one event per visible row.

///|
priv struct Contribution {
  acc : Acc
  key : String
  value : Int64
  mut net : Int32
  mut queued : Bool
}

///|
fn[T] Binding::stage(
  self : Binding[T],
  i : Int32,
  old : UInt64,
  now : UInt64,
) -> Unit {
  let was = (old & self.skip) == old
  let visible = (now & self.skip) == now
  if was == visible {
    return
  }
  let cell = self.cells[i]
  if !cell.queued {
    self.pending.push(cell)
    cell.queued = true
  }
  cell.net += if visible { 1 } else { -1 }
}

///|
fn[T] Binding::flush(self : Binding[T]) -> Unit {
  for cell in self.pending {
    if cell.net != 0 {
      self.output.touch(cell.key)
      cell.acc.adjust(cell.value, cell.net)
      cell.net = 0
    }
    cell.queued = false
  }
  self.pending.clear()
}
