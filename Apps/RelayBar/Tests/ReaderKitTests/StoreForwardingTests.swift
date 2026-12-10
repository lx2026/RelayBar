import Foundation
import XCTest

/// The store in parts holds no member that only hands a call or a read to a part: views, menus, features and tests talk
/// to the part that owns the state. A member that does more, choosing between parts or combining them with the
/// workspace's own state, is not a forward. Every declaration of the store is read, wherever it is: the class and each
/// `extension LibraryStore` in any source file of the app.
final class StoreForwardingTests: XCTestCase {
  /// The parts the store holds, and the busy state two of them share. The workspace and the viewer stage join this
  /// list when they leave the store.
  static let parts = ["transfers", "mutations", "searchState", "scans", "fileWork"]

  /// Every Swift file of the app's sources: the reader's kit, its views and the app.
  private static var sourceFiles: [URL] {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../../Sources").standardizedFileURL
    let found = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
    return found.filter { $0.pathExtension == "swift" }.sorted { $0.path < $1.path }
  }

  func testTheStoreDeclaresNoMemberThatOnlyForwardsToAPart() throws {
    var found: [String] = [], blocks = 0, places: Set<String> = []
    for file in Self.sourceFiles {
      let text = try String(contentsOf: file, encoding: .utf8)
      for block in Self.storeDeclarations(in: text) {
        blocks += 1; places.insert(file.lastPathComponent)
        found += Self.forwards(in: block, parts: Self.parts).map { "\(file.lastPathComponent): \($0)" }
      }
    }
    XCTAssertGreaterThanOrEqual(blocks, 10, "the class and its extensions were found")
    XCTAssertTrue(places.isSuperset(of: ["LibraryStore.swift", "QuickOpen.swift", "StartPage.swift"]), "\(places.sorted())")
    XCTAssertEqual(found, [], "Members of LibraryStore that only forward to a part")
  }

  func testItFindsEveryDeclarationOfTheStoreAndNothingElse() {
    let file = """
      public final class LibraryStore: ObservableObject {
        var a: Int { scans.a }
      }
      extension LibraryStore {
        func b() { mutations.b() }
      }
      extension LibrarySearchState {
        func c() { scans.c() }
      }
      extension LibraryStore: SomeContext where Self: AnyObject {
        var d: Bool { !transfers.d }
      }
      """
    let blocks = Self.storeDeclarations(in: file)
    XCTAssertEqual(blocks.count, 3)
    XCTAssertEqual(blocks.flatMap { Self.forwards(in: $0, parts: Self.parts) }, ["a", "b", "d"])
  }

  func testItFindsASubscriptAndATriviallyChangedForward() {
    XCTAssertEqual(Self.forwards(in: "  subscript(id: String) -> PhotoItem? { scans.files[id] }", parts: Self.parts),
                   ["subscript"])
    XCTAssertEqual(Self.forwards(in: "  public var canWork: Bool { !fileWork.isFileOperation }", parts: Self.parts), ["canWork"])
    XCTAssertEqual(Self.forwards(in: "  var shown: Int { scans.scannedFolderCount ?? 0 }", parts: Self.parts), ["shown"])
    XCTAssertEqual(Self.forwards(in: "  var none: Bool { searchState.searchQuery == \"\" }", parts: Self.parts), ["none"])
    XCTAssertEqual(Self.forwards(in: "  var gone: Bool { transfers.transfer != nil }", parts: Self.parts), ["gone"])
    XCTAssertEqual(Self.forwards(in: "  var count: Int { searchState.searchResults.count }", parts: Self.parts), ["count"])
    XCTAssertEqual(Self.forwards(in: "  var title: String? { mutations.undoTitle?.uppercased() }", parts: Self.parts), ["title"])
  }

  // MARK: The check checks itself

  /// The ways round the check found in review, each caught.
  func testItFindsAForwardDressedUpToLookLikeMore() {
    XCTAssertEqual(Self.forwards(in: "  var a: Int { let x = scans.a; return x }", parts: Self.parts), ["a"])
    XCTAssertEqual(Self.forwards(in: "  var a: Int {\n    let x = scans.a\n    return x\n  }", parts: Self.parts), ["a"])
    XCTAssertEqual(Self.forwards(in: "  var b: Bool { let y: Bool = !mutations.b\n y }", parts: Self.parts), ["b"])
    XCTAssertEqual(Self.forwards(in: "  var n: Bool { scans.n > 0 }", parts: Self.parts), ["n"])
    XCTAssertEqual(Self.forwards(in: "  var n: Bool { scans.n >= 1 }", parts: Self.parts), ["n"])
    XCTAssertEqual(Self.forwards(in: "  var a: Bool { scans.a || false }", parts: Self.parts), ["a"])
    XCTAssertEqual(Self.forwards(in: "  var a: Bool { (scans.a && true) }", parts: Self.parts), ["a"])
    XCTAssertEqual(Self.forwards(in: "  var n: Int { scans.n + 0 }", parts: Self.parts), ["n"])
    XCTAssertEqual(Self.forwards(in: "  var n: Int { scans.n ?? 0 + 0 }", parts: Self.parts), ["n"])
    XCTAssertEqual(Self.copies(in: """
        @Published var a = 0
        func attach() { scans.$a.sink { [weak self] in self?.a = $0 }.store(in: &bag) }
      """, parts: Self.parts), ["a"])
    XCTAssertEqual(Self.copies(in: "  @Published var b = false\n  init() { mutations.$b.assign(to: &$b) }", parts: Self.parts), ["b"])
    XCTAssertEqual(Self.copies(in: """
        @Published var c = 0
        func attach() { scans.$a.sink { [weak self] value in self?.c = value * 2 }.store(in: &bag) }
      """, parts: Self.parts), ["c"], "a copy worked out from a part's value is a copy all the same")
    XCTAssertEqual(Self.copies(in: "  func attach() { scans.$a.sink { [weak self] _ in self?.reload() } }", parts: Self.parts), [])
  }

  /// No store property is a copy of a part's state kept in step by a subscription.
  func testTheStoreKeepsNoCopyOfAPartsState() throws {
    var found: [String] = []
    for file in Self.sourceFiles {
      let text = try String(contentsOf: file, encoding: .utf8)
      for block in Self.storeDeclarations(in: text) {
        found += Self.copies(in: block, parts: Self.parts).map { "\(file.lastPathComponent): \($0)" }
      }
    }
    XCTAssertEqual(found, [], "Store properties kept in step with a part by a subscription")
  }

  func testItFindsAForwardingComputedProperty() {
    XCTAssertEqual(Self.forwards(in: "  public var isScanning: Bool { scans.isScanning }", parts: Self.parts), ["isScanning"])
    XCTAssertEqual(Self.forwards(in: "  var transfer: FileTransfer? {\n    return self.transfers.transfer\n  }", parts: Self.parts),
                   ["transfer"])
    XCTAssertEqual(Self.forwards(in: """
        public var searchFocusRequests: Int {
          get { searchState.searchFocusRequests }
          set { searchState.searchFocusRequests = newValue }
        }
      """, parts: Self.parts), ["searchFocusRequests"])
  }

  func testItFindsAForwardingMethod() {
    XCTAssertEqual(Self.forwards(in: "  public func deleteSelected() { mutations.deleteSelected() }", parts: Self.parts),
                   ["deleteSelected"])
    XCTAssertEqual(Self.forwards(in: """
        public func setIncludesSubfolders(_ value: Bool) async {
          await scans.setIncludesSubfolders(value)
        }
      """, parts: Self.parts), ["setIncludesSubfolders"])
    XCTAssertEqual(Self.forwards(in: "  func export(_ p: PhotoItem) async throws -> Bool { return try await transfers.export(p) }",
                                 parts: Self.parts), ["export"])
  }

  func testItLeavesAMemberThatDoesMoreThanForward() {
    let kept = """
      public var hasAvailableSelection: Bool {
        !isClosing && selectedPhoto != nil && !scans.isScanning && !fileWork.isFileOperation
      }
      public func performNoticeAction() {
        if mutations.canUndoPendingDeletion { mutations.undoPendingDeletion() }
        else if let url = notice?.reveal { transfers.revealInFinder(url) }
      }
      public var isReadingFolder: Bool {
        if scans.isScanning { return true }
        return folderIndex?.isLoading(selectedFolderPath) == true
      }
      let scans = LibraryScans()
      var rootName = ""
      func clearSelection() { selectionID = nil }
      public var shownName: String { workspaceName.uppercased() }
      """
    XCTAssertEqual(Self.forwards(in: kept, parts: Self.parts), [])
  }

  // MARK: The check

  /// The names of members whose whole body reads, sets or calls a member of one of `parts` and nothing else.
  static func forwards(in source: String, parts: [String]) -> [String] {
    let text = withoutComments(source)
    let partPattern = parts.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
    let chain = #"(?:self\.)?(?:"# + partPattern + #")\.[A-Za-z_][\w.]*"#
    // A chain with its calls and subscripts, then any further members: `scans.files[id]`, `mutations.undoTitle?.uppercased()`.
    let arguments = #"(?:\((?:[^()]|\([^()]*\))*\)|\[(?:[^\[\]]|\[[^\[\]]*\])*\])"#
    let call = chain + "(?:" + arguments + #"|\??\.[A-Za-z_]\w*)*"#
    // A forward changed only trivially: negated, defaulted, compared with a literal, or joined to one by an operator
    // (`scans.n > 0`, `scans.a || false`, `scans.n + 0`), any number of times.
    let literal = #"(?:nil|true|false|-?\d+(?:\.\d+)?|"[^"]*"|\[\]|\[:\]|\.[A-Za-z_]\w*)"#
    let operation = #"(?:\?\?|==|!=|>=|<=|>|<|\|\||&&|\+|-|\*|/|%)"#
    let single = try! NSRegularExpression(pattern: #"^(?:return\s+)?(?:try\s+)?(?:await\s+)?!?\s*\(?\s*"# + call
                                          + #"\s*\)?(?:\s*"# + operation + #"\s*"# + literal + #")*\s*\)?$"#)
    // A forward through a name: `let x = scans.a; return x`, with or without the `return`.
    let named = try! NSRegularExpression(pattern: #"^(?:let|var)\s+([A-Za-z_]\w*)(?:\s*:\s*[^=]+)?\s*=\s*(.+?)\s*;?\s*(?:return\s+)?\1$"#)
    let accessors = try! NSRegularExpression(pattern: #"^get\s*\{\s*(?:return\s+)?"# + chain + #"\s*\}\s*set\s*\{\s*"# + chain
                                             + #"\s*=\s*newValue\s*\}$"#)
    let declaration = try! NSRegularExpression(pattern: #"\b(?:(?:var|func)\s+([A-Za-z_]\w*)|(subscript)\s*(?=[(<]))"#)
    var names: [String] = []
    let ns = text as NSString
    for match in declaration.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
      let nameRange = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
      let name = ns.substring(with: nameRange)
      // The body: the first brace after the declaration outside its parentheses, unless a `=` (a stored property's
      // value) or the end of the line (a declaration without a body) comes first.
      var index = match.range.location + match.range.length, depth = 0, start: Int?
      while index < ns.length {
        let c = ns.character(at: index)
        if c == 40 { depth += 1 } else if c == 41 { depth -= 1 }
        else if depth == 0, c == 61 || c == 10 { break }
        else if depth == 0, c == 123 { start = index; break }
        index += 1
      }
      guard let open = start else { continue }
      var level = 0, end = open
      while end < ns.length {
        let c = ns.character(at: end)
        if c == 123 { level += 1 } else if c == 125 { level -= 1; if level == 0 { break } }
        end += 1
      }
      guard end < ns.length else { continue }
      var flat = ns.substring(with: NSRange(location: open + 1, length: end - open - 1))
        .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespaces)
      if let through = named.firstMatch(in: flat, range: NSRange(location: 0, length: (flat as NSString).length)) {
        flat = (flat as NSString).substring(with: through.range(at: 2))
      }
      let range = NSRange(location: 0, length: (flat as NSString).length)
      if single.firstMatch(in: flat, range: range) != nil || accessors.firstMatch(in: flat, range: range) != nil {
        names.append(name)
      }
    }
    return names
  }

  /// The store's own properties a subscription to a part's publisher writes: `scans.$a.sink { self?.b = … }` or
  /// `mutations.$a.assign(to: &$b)`. The store holding them would be a copy of the part's state.
  static func copies(in source: String, parts: [String]) -> [String] {
    let text = withoutComments(source), ns = text as NSString
    let partPattern = parts.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
    let subscription = try! NSRegularExpression(pattern: #"(?:self\.)?(?:"# + partPattern + #")\.\$\w+"#)
    let assign = try! NSRegularExpression(pattern: #"\.assign\s*\(\s*to:\s*&(?:self\.)?\$(\w+)"#)
    let write = try! NSRegularExpression(pattern: #"\bself\??\.(\w+)\s*=(?!=)"#)
    var names: [String] = []
    for match in subscription.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
      // The rest of the statement: up to the end of its line, or of the closure that follows on later lines.
      var index = match.range.location + match.range.length, level = 0
      while index < ns.length {
        let c = ns.character(at: index)
        if c == 123 || c == 40 { level += 1 } else if c == 125 || c == 41 { level -= 1; if level < 0 { break } }
        else if c == 10, level == 0 { break }
        index += 1
      }
      let statement = ns.substring(with: NSRange(location: match.range.location, length: index - match.range.location))
      let range = NSRange(location: 0, length: (statement as NSString).length)
      for found in assign.matches(in: statement, range: range) + write.matches(in: statement, range: range) {
        names.append((statement as NSString).substring(with: found.range(at: 1)))
      }
    }
    return names
  }

  /// The bodies of the store's class and of every `extension LibraryStore` in `source`, braces included.
  static func storeDeclarations(in source: String) -> [String] {
    let text = withoutComments(source), ns = text as NSString
    let opening = try! NSRegularExpression(pattern: #"(?m)^\s*(?:@\w+\s+)*(?:public\s+|internal\s+)?(?:final\s+)?(?:class\s+LibraryStore\b|extension\s+LibraryStore\b)"#)
    var blocks: [String] = []
    for match in opening.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
      var index = match.range.location + match.range.length
      while index < ns.length, ns.character(at: index) != 123 { index += 1 }
      var level = 0, end = index
      while end < ns.length {
        let c = ns.character(at: end)
        if c == 123 { level += 1 } else if c == 125 { level -= 1; if level == 0 { break } }
        end += 1
      }
      guard end < ns.length else { continue }
      blocks.append(ns.substring(with: NSRange(location: index, length: end - index + 1)))
    }
    return blocks
  }

  private static func withoutComments(_ text: String) -> String {
    text.components(separatedBy: "\n").map { line -> String in
      guard let range = line.range(of: "//") else { return line }
      return String(line[..<range.lowerBound])
    }.joined(separator: "\n")
  }
}
