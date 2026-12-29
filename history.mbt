///|
/// Bounded filter history attached to one cube. Data changes do not rewind.
struct History[T] {
  owner : Cube[T]
  mut current : Bookmark
  back : Array[Bookmark]
  forward : Array[Bookmark]
  limit : Int32
}

///|
/// Start a history at the current state. A zero capacity disables undo.
pub fn[T] Cube::history(self : Cube[T], capacity~ : Int32 = 32) -> History[T] {
  {
    owner: self,
    current: self.bookmark(),
    back: [],
    forward: [],
    limit: capacity.max(0),
  }
}

///|
/// Number of retained previous states.
pub fn[T] History::undo_count(self : History[T]) -> Int32 {
  self.back.length()
}

///|
/// Number of available redo steps.
pub fn[T] History::redo_count(self : History[T]) -> Int32 {
  self.forward.length()
}

///|
/// Direct constraint changes outside this history require a new baseline.
pub fn[T] History::in_sync(self : History[T]) -> Bool {
  self.current == self.owner.bookmark()
}

///|
/// Accept the current filters and discard both stacks.
pub fn[T] History::rebase(self : History[T]) -> Unit {
  self.current = self.owner.bookmark()
  reset_buffer(self.back, 0)
  reset_buffer(self.forward, 0)
}

///|
fn[T] History::remember(self : History[T]) -> Unit {
  let next = self.owner.bookmark()
  if next == self.current {
    return
  }
  if self.limit > 0 {
    if self.back.length() == self.limit {
      let _ = self.back.remove(0)
    }
    self.back.push(self.current)
  }
  reset_buffer(self.forward, 0)
  self.current = next
}

///|
/// Add a single undo step for a validated batch, ignoring structural no-ops.
pub fn[T] History::apply(
  self : History[T],
  edits : Array[(String, Filter)],
) -> Change raise FilterError {
  if !self.in_sync() {
    raise HistoryConflict
  }
  let result = self.owner.apply(edits)
  self.remember()
  result
}

///|
/// Navigate to a saved preset as an undoable action.
pub fn[T] History::load(
  self : History[T],
  saved : Bookmark,
) -> Change raise FilterError {
  if !self.in_sync() {
    raise HistoryConflict
  }
  let result = self.owner.restore(saved)
  self.remember()
  result
}

///|
fn[T] History::move_to(
  self : History[T],
  source : Array[Bookmark],
  destination : Array[Bookmark],
) -> Change? raise FilterError {
  if !self.in_sync() {
    raise HistoryConflict
  }
  if source.is_empty() {
    return None
  }
  let target = source[source.length() - 1]
  let result = self.owner.restore(target)
  let _ = source.pop()
  destination.push(self.current)
  self.current = target
  Some(result)
}

///|
/// Reapply the previous filters to today's records.
pub fn[T] History::undo(self : History[T]) -> Change? raise FilterError {
  self.move_to(self.back, self.forward)
}

///|
/// Replay one undone change, if still available.
pub fn[T] History::redo(self : History[T]) -> Change? raise FilterError {
  self.move_to(self.forward, self.back)
}
