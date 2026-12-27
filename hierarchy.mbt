// Each prefix stores a subtotal. Records terminating at an internal node
// count towards its subtotal without being assigned a synthetic child.

///|
priv struct Node {
  subtotal : Acc
  direct : Acc
  children : Map[String, Node]
}

///|
fn Node::empty() -> Node {
  { subtotal: Acc::empty(), direct: Acc::empty(), children: {}, }
}

///|
fn Node::edit(
  self : Node,
  path : Array[String],
  value : Int64,
  sign : Int32,
) -> Node {
  let mut node = self
  self.subtotal.adjust(value, sign)
  for name in path {
    let child = node.children.get_or_init(name, Node::empty)
    child.subtotal.adjust(value, sign)
    if child.subtotal.count == 0 {
      node.children.remove(name)
      // Descendants are now unreachable and need no individual retractions.
      return self
    }
    node = child
  }
  node.direct.adjust(value, sign)
  self
}

///|
/// One immutable node in a hierarchical result. The root has an empty key.
struct Tree {
  total : Bin
  own : Bin
  branches : Map[String, Tree]
}

///|
fn Node::freeze(self : Node) -> Tree {
  fn snapshot(node : Node, key : String) -> Tree {
    {
      total: node.subtotal.snapshot(key),
      own: node.direct.snapshot(key),
      branches: {},
    }
  }
  let root = snapshot(self, "")
  let stack = [(self, root)]
  while stack.pop() is Some(pair) {
    let (src, dst) = pair
    for key, child in src.children {
      let next = snapshot(child, key)
      dst.branches[key] = next
      stack.push((child, next))
    }
  }
  root
}

///|
/// Group by variable-depth paths such as region, store and department.
/// Empty paths contribute directly to the root.
pub fn[T] Cube::rollup(
  self : Cube[T],
  path : (T) -> Array[String],
  measure~ : (T) -> Int64 = _ => 1L,
  ignore~ : Array[String] = [],
) -> Live[Tree] raise FilterError {
  self.reduce(
    Node::empty,
    (s, r) => s.edit(path(r), measure(r), 1),
    (s, r) => s.edit(path(r), measure(r), -1),
    Node::freeze,
    ignore~,
  )
}

///|
/// Subtotal for this prefix and everything below it.
pub fn Tree::total(self : Tree) -> Bin {
  self.total
}

///|
/// Records ending exactly at this node.
pub fn Tree::direct(self : Tree) -> Bin {
  self.own
}

///|
/// Locate a prefix relative to the current node.
pub fn Tree::find(self : Tree, path : Array[String]) -> Tree? {
  let mut node = self
  for key in path {
    guard node.branches.get(key) is Some(next) else { return None }
    node = next
  }
  Some(node)
}

///|
/// Immediate children ordered by their keys.
pub fn Tree::children(self : Tree) -> Array[Bin] {
  let bins = self.branches.values().map(child => child.total).to_array()
  bins.sort_by((a, b) => a.key.compare(b.key))
  bins
}

///|
/// Visible row of a drill-down table.
pub(all) struct Branch {
  path : Array[String]
  subtotal : Bin
  direct : Bin
  expandable : Bool
}

///|
/// Iterative depth-first traversal. The callback chooses which prefixes to
/// expand. The root is always expanded and omitted from the returned table.
pub fn Tree::drill(
  self : Tree,
  expand : (Array[String], Bin) -> Bool,
) -> Array[Branch] {
  let rows = []
  let stack : Array[(Tree, Array[String])] = []
  fn enqueue(node : Tree, path : Array[String]) -> Unit {
    let children = node.children()
    let mut i = children.length()
    while i > 0 {
      i -= 1
      let key = children[i].key
      let next = path.copy()
      next.push(key)
      stack.push((node.branches[key], next))
    }
  }
  enqueue(self, [])
  while stack.pop() is Some(item) {
    let (node, path) = item
    let expandable = !node.branches.is_empty()
    rows.push({ path, subtotal: node.total, direct: node.own, expandable, })
    if expandable && expand(path.copy(), node.total) {
      enqueue(node, path)
    }
  }
  rows
}

///|
/// The direct contributions below a prefix, including the prefix itself.
/// Every observation contributes exactly once to the returned rows.
pub fn Tree::leaves(self : Tree) -> Array[Branch] {
  let rows = []
  if self.own.count > 0 {
    rows.push({
      path: [],
      subtotal: self.total,
      direct: self.own,
      expandable: !self.branches.is_empty(),
    })
  }
  for row in self.drill((_, _) => true) {
    if row.direct.count > 0 {
      rows.push(row)
    }
  }
  rows
}

///|
/// Return successive subtotals from root to target for navigation.
pub fn Tree::breadcrumb(self : Tree, path : Array[String]) -> Array[Bin]? {
  let bins = [self.total]
  let mut node = self
  for key in path {
    guard node.branches.get(key) is Some(child) else { return None }
    bins.push(child.total)
    node = child
  }
  Some(bins)
}
