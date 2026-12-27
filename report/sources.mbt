///|
fn metrics(bins : Array[@cf.Bin]) -> Array[(String, Field)] {
  [
    ("count", Numbers(bins.map(b => Some(b.count.to_double())))),
    ("sum", Numbers(bins.map(b => Some(b.sum.to_double())))),
    ("mean", Numbers(bins.map(b => b.mean()))),
    ("min", Numbers(bins.map(b => b.min.map(x => x.to_double())))),
    ("max", Numbers(bins.map(b => b.max.map(x => x.to_double())))),
  ]
}

///|
/// Snapshot grouped results into key, count, sum, mean, min and max.
pub fn Frame::bins(bins : Array[@cf.Bin]) -> Frame raise ReportError {
  let columns : Array[(String, Field)] = [("key", Labels(bins.map(b => b.key)))]
  columns.append(metrics(bins))
  Frame::new(columns)
}

///|
/// Flatten occupied cells with separate row and column labels.
pub fn Frame::pivot(pivot : @cf.Pivot) -> Frame raise ReportError {
  let cells = pivot.entries()
  let columns : Array[(String, Field)] = [
    ("row", Labels(cells.map(c => c.row))),
    ("column", Labels(cells.map(c => c.column))),
  ]
  columns.append(metrics(cells.map(c => c.stats)))
  Frame::new(columns)
}

///|
/// Keep time boundaries numeric for chronological sorting.
pub fn Frame::windows(windows : Array[@cf.Window]) -> Frame raise ReportError {
  Frame::new([
    ("start", Numbers(windows.map(w => Some(w.start.to_double())))),
    ("stop", Numbers(windows.map(w => Some(w.stop.to_double())))),
    ("count", Numbers(windows.map(w => Some(w.count.to_double())))),
    ("sum", Numbers(windows.map(w => Some(w.sum.to_double())))),
    ("mean", Numbers(windows.map(w => w.mean()))),
  ])
}

///|
/// Convert histogram boundaries without substituting sentinel numbers for tails.
pub fn Frame::histogram(histogram : @cf.Histogram) -> Frame raise ReportError {
  let bars = histogram.bars()
  Frame::new([
    ("lower", Numbers(bars.map(b => b.lower.map(x => x.to_double())))),
    ("upper", Numbers(bars.map(b => b.upper.map(x => x.to_double())))),
    ("count", Numbers(bars.map(b => Some(b.count.to_double())))),
    ("sum", Numbers(bars.map(b => Some(b.sum.to_double())))),
    ("cumulative", Numbers(bars.map(b => Some(b.cumulative.to_double())))),
  ])
}

///|
/// Compare two grouped samples without losing newly appearing labels.
pub fn Frame::comparisons(
  pairs : Array[@cf.Comparison],
) -> Frame raise ReportError {
  Frame::new([
    ("key", Labels(pairs.map(p => p.key))),
    ("previous", Numbers(pairs.map(p => Some(p.baseline.count.to_double())))),
    ("current", Numbers(pairs.map(p => Some(p.current.count.to_double())))),
    ("growth", Numbers(pairs.map(p => p.growth()))),
    ("share_change", Numbers(pairs.map(p => p.share_change()))),
    ("mean_change", Numbers(pairs.map(p => p.mean_change()))),
  ])
}
