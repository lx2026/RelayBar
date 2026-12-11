import ReaderKit

/// The folder tree as rows, depth first with expanded folders opened: what the tests read to check expansion and
/// reveal. The app reads `nodes` and `expanded` directly.
@MainActor
extension RemoteFolderIndex {
  struct Row: Identifiable {
    var id: String { node.path }
    let node: Node
    let depth: Int
  }

  var rows: [Row] {
    var result: [Row] = [], stack: [(String, Int)] = [(rootPath, 0)]
    while let (path, depth) = stack.popLast() {
      guard let node = nodes[path] else { continue }
      result.append(Row(node: node, depth: depth))
      if expanded.contains(path) {
        stack.append(contentsOf: node.children.reversed().map { ($0, depth + 1) })
      }
    }
    return result
  }
}
