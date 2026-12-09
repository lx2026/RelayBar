import Foundation
import XCTest

/// The store in parts holds no member that only hands a call or a read to a part: views, menus, features and tests talk
/// to the part that owns the state. A member that does more, choosing between parts or combining them with the
/// workspace's own state, is not a forward.
final class StoreForwardingTests: XCTestCase {
  /// The parts the store holds. The workspace and the viewer stage join this list when they leave the store.
  static let parts = ["transfers", "mutations", "searchState", "scans"]

  private static var storeFiles: [URL] {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../../Sources/ReaderKit/Store").standardizedFileURL
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    return names.filter { $0.hasPrefix("LibraryStore") && $0.hasSuffix(".swift") }.sorted().map(folder.appendingPathComponent)
  }

  func testTheStoreDeclaresNoMemberThatOnlyForwardsToAPart() throws {
    let files = Self.storeFiles
    XCTAssertGreaterThanOrEqual(files.count, 2, "the store's files were found")
    var found: [String] = []
    for file in files {
      let text = try String(contentsOf: file, encoding: .utf8)
      found += Self.forwards(in: text, parts: Self.parts).map { "\(file.lastPathComponent): \($0)" }
    }
    XCTAssertEqual(found, [], "Members of LibraryStore that only forward to a part")
  }

  // MARK: The check checks itself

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
        !isClosing && selectedPhoto != nil && !scans.isScanning && !mutations.isFileOperation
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
    let call = chain + #"(?:\((?:[^()]|\([^()]*\))*\))?"#
    let single = try! NSRegularExpression(pattern: #"^(?:return\s+)?(?:try\s+)?(?:await\s+)?"# + call + #"$"#)
    let accessors = try! NSRegularExpression(pattern: #"^get\s*\{\s*(?:return\s+)?"# + chain + #"\s*\}\s*set\s*\{\s*"# + chain
                                             + #"\s*=\s*newValue\s*\}$"#)
    let declaration = try! NSRegularExpression(pattern: #"\b(var|func)\s+([A-Za-z_]\w*)"#)
    var names: [String] = []
    let ns = text as NSString
    for match in declaration.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
      let name = ns.substring(with: match.range(at: 2))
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
      let flat = ns.substring(with: NSRange(location: open + 1, length: end - open - 1))
        .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespaces)
      let range = NSRange(location: 0, length: (flat as NSString).length)
      if single.firstMatch(in: flat, range: range) != nil || accessors.firstMatch(in: flat, range: range) != nil {
        names.append(name)
      }
    }
    return names
  }

  private static func withoutComments(_ text: String) -> String {
    text.components(separatedBy: "\n").map { line -> String in
      guard let range = line.range(of: "//") else { return line }
      return String(line[..<range.lowerBound])
    }.joined(separator: "\n")
  }
}
