import Foundation
import XCTest

/// A view observes each part of the store it reads. The store no longer passes its parts' change notices on, so a
/// view that reads a part's state, directly (`store.scans.isScanning`) or through a member of the store or of another
/// part that reads it (`store.hasAvailableSelection`, `store.mutations.canDelete`), redraws only if it observes that
/// part itself. The check works out what each member of the store and of each part reads, through every member it
/// calls, and fails for a view that reads a part it does not observe.
final class ViewObservationTests: XCTestCase {
  /// The parts, by the name the store holds them under, and their types.
  static let parts = ["transfers": "Transfers", "mutations": "FileMutations", "searchState": "LibrarySearchState",
                      "scans": "LibraryScans", "fileWork": "FileWork"]
  /// What a part calls the parts it links to.
  static let links = ["work": "fileWork", "exportState": "transfers", "scanState": "scans", "deletionState": "mutations"]
  /// Types that hold a store and read it only when asked, never to draw: the menus validate an item as it opens, the
  /// key monitor reads the store as a key arrives, the interface check waits by asking again, the shutdown asks once
  /// as the window closes.
  static let readOnDemand: Set<String> = ["ReaderMenus", "MediaKeyboardShortcuts", "InterfaceCheckDriver", "ReaderShutdown"]

  private static var sources: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources").standardizedFileURL
  }
  private static func files(in folder: String) -> [URL] {
    let root = sources.appendingPathComponent(folder)
    let found = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
    return found.filter { $0.pathExtension == "swift" }.sorted { $0.path < $1.path }
  }

  func testEveryViewObservesThePartsItReads() throws {
    let model = try Self.model()
    var missing: [String] = [], views = 0
    for file in Self.files(in: "ReaderViews") + Self.files(in: "RelayBar") {
      let text = try String(contentsOf: file, encoding: .utf8)
      for (name, block) in Self.types(in: text) where !Self.readOnDemand.contains(name) {
        let needed = Self.partsRead(by: block, model: model)
        guard !needed.isEmpty else { continue }
        views += 1
        let lacking = needed.subtracting(Self.observedParts(in: block))
        if !lacking.isEmpty { missing.append("\(file.lastPathComponent) \(name): \(lacking.sorted().joined(separator: ", "))") }
      }
    }
    XCTAssertGreaterThan(views, 20, "the views that read the store's parts were found")
    XCTAssertEqual(missing, [], "Views that read a part without observing it")
  }

  /// What reading each member costs, worked out from the sources.
  func testTheModelFollowsAMemberThroughTheMembersItCalls() throws {
    let model = try Self.model()
    XCTAssertTrue(model["store.hasAvailableSelection"]?.isSuperset(of: ["store", "scans", "fileWork", "searchState"]) == true,
                  "the selected file can be a search result: \(model["store.hasAvailableSelection"] ?? [])")
    XCTAssertTrue(model["mutations.canDelete"]?.isSuperset(of: ["mutations", "scans", "fileWork", "transfers"]) == true,
                  "\(model["mutations.canDelete"] ?? [])")
    XCTAssertEqual(model["fileWork.isFileOperation"], ["fileWork"])
  }

  // MARK: The check checks itself

  func testItFindsAPartReadDirectlyAndThroughAMember() {
    let model: [String: Set<String>] = ["store.busy": ["store", "fileWork"], "scans.isScanning": ["scans"],
                                        "mutations.canDelete": ["mutations", "scans"]]
    let view = """
      @ObservedObject var store: LibraryStore
      var body: some View {
        if store.busy { Text("x") }
        Button("Delete", action: store.mutations.deleteSelected).disabled(!store.mutations.canDelete)
      }
      """
    XCTAssertEqual(Self.partsRead(by: view, model: model), ["fileWork", "mutations", "scans"])
    XCTAssertEqual(Self.observedParts(in: view), [])
    let observing = view + "\n@ObservedObject var mutations: FileMutations\n@EnvironmentObject private var work: FileWork"
    XCTAssertEqual(Self.observedParts(in: observing), ["mutations", "fileWork"])
    XCTAssertEqual(Self.partsRead(by: "@ObservedObject var reader: LibraryStore\n var body: some View { Text(reader.fileWork.isFileOperation ? \"a\" : \"b\") }",
                                  model: model), ["fileWork"])
    XCTAssertEqual(Self.partsRead(by: "@ObservedObject var reader: LibraryStore\n var body: some View { Busy(work: reader.fileWork) }",
                                  model: model), [], "handing a part on is not reading it")
    XCTAssertEqual(Self.partsRead(by: "let scans: LibraryScans\n var body: some View { Text(scans.isScanning ? \"a\" : \"b\") }",
                                  model: model), ["scans"])
  }

  func testItSeparatesNestedTypesAndJoinsExtensions() {
    let file = """
      struct Outer: View {
        @ObservedObject var store: LibraryStore
        var body: some View { Inner(store: store) }
        struct Inner: View {
          @ObservedObject var store: LibraryStore
          var body: some View { Text(store.scans.title) }
        }
      }
      extension Outer {
        var more: some View { Text(store.transfers.title) }
      }
      """
    let types = Dictionary(Self.types(in: file), uniquingKeysWith: +)
    XCTAssertEqual(Set(types.keys), ["Outer", "Inner"])
    XCTAssertFalse(types["Outer"]!.contains("scans"))
    XCTAssertTrue(types["Outer"]!.contains("transfers"))
    XCTAssertTrue(types["Inner"]!.contains("scans"))
    let representable = Dictionary(Self.types(in: """
      struct Tree: NSViewRepresentable {
        @ObservedObject var store: LibraryStore
        final class Coordinator { func reload() { _ = store.scans.isScanning } }
      }
      """), uniquingKeysWith: +)
    XCTAssertEqual(Set(representable.keys), ["Tree"])
    XCTAssertTrue(representable["Tree"]!.contains("scans"))
  }

  // MARK: The check

  /// For every member of the store (`store.name`) and of each part (`scans.name`), the parts its value can change
  /// with, and `store` for the store's own state.
  static func model() throws -> [String: Set<String>] {
    var bodies: [String: String] = [:]
    for file in files(in: "ReaderKit") {
      let text = try String(contentsOf: file, encoding: .utf8)
      for block in StoreForwardingTests.storeDeclarations(in: text) {
        for (name, body) in members(in: block) { bodies["store." + name, default: ""] += body + "\n" }
      }
      for (part, type) in parts {
        for block in declarations(of: type, in: text) {
          for (name, body) in members(in: block) { bodies[part + "." + name, default: ""] += body + "\n" }
        }
      }
    }
    let storeNames = Set(bodies.keys.filter { $0.hasPrefix("store.") }.map { String($0.dropFirst(6)) })
    var direct: [String: Set<String>] = [:], calls: [String: Set<String>] = [:]
    for (key, body) in bodies {
      let owner = String(key.prefix { $0 != "." })
      var reads: Set<String> = [owner], called: Set<String> = []
      let ownNames = Set(bodies.keys.filter { $0.hasPrefix(owner + ".") }.map { String($0.dropFirst(owner.count + 1)) })
      for token in identifiers(in: body) where ownNames.contains(token) { called.insert(owner + "." + token) }
      if owner == "store" {
        for (part, member, _) in chains(in: body, roots: Set(parts.keys)) {
          reads.insert(part)
          if bodies[part + "." + member] != nil { called.insert(part + "." + member) }
        }
      } else {
        for (link, member, _) in chains(in: body, roots: Set(links.keys)) {
          let part = links[link]!
          reads.insert(part)
          if bodies[part + "." + member] != nil { called.insert(part + "." + member) }
        }
        for (_, member, _) in chains(in: body, roots: ["host", "context"]) {
          reads.insert("store")
          if storeNames.contains(member) { called.insert("store." + member) }
        }
      }
      direct[key] = reads; calls[key] = called
    }
    var result = direct, changed = true
    while changed {
      changed = false
      for (key, called) in calls {
        let before = result[key]!.count
        for other in called { result[key]!.formUnion(result[other] ?? []) }
        if result[key]!.count != before { changed = true }
      }
    }
    return result
  }

  /// The parts a type's code reads through a store it holds or a part it holds.
  static func partsRead(by block: String, model: [String: Set<String>]) -> Set<String> {
    let text = withoutComments(block)
    var stores: Set<String> = [], held: [String: String] = [:]
    let property = try! NSRegularExpression(pattern: #"\b(?:var|let)\s+(\w+)\s*:\s*(\w+)\??"#)
    let ns = text as NSString
    for match in property.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
      let name = ns.substring(with: match.range(at: 1)), type = ns.substring(with: match.range(at: 2))
      if type == "LibraryStore" { stores.insert(name) }
      if let part = parts.first(where: { $0.value == type })?.key { held[name] = part }
    }
    var needed: Set<String> = []
    if !stores.isEmpty {
      for (_, first, member) in chains(in: text, roots: stores.union(stores.map { "$" + $0 })) {
        if parts[first] != nil {
          // `store.scans` alone hands the part on to a view that observes it; reading begins with its members.
          guard let member else { continue }
          needed.insert(first)
          needed.formUnion(model[first + "." + member] ?? [])
        } else {
          needed.formUnion(model["store." + first] ?? [])
        }
      }
    }
    for (name, part) in held {
      for (_, member, _) in chains(in: text, roots: [name]) {
        needed.insert(part)
        needed.formUnion(model[part + "." + member] ?? [])
      }
    }
    needed.remove("store")
    return needed
  }

  /// The parts a type observes: a property of a part's type marked `@ObservedObject`, `@StateObject` or
  /// `@EnvironmentObject`.
  static func observedParts(in block: String) -> Set<String> {
    let pattern = try! NSRegularExpression(pattern: #"@(?:ObservedObject|StateObject|EnvironmentObject)\s+(?:private\s+|fileprivate\s+)?(?:var|let)\s+\w+\s*:\s*(\w+)"#)
    let text = withoutComments(block), ns = text as NSString
    return Set(pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
      let type = ns.substring(with: match.range(at: 1))
      return parts.first { $0.value == type }?.key
    })
  }

  /// Each `root.first.second` in `text`: which of `roots`, the member after it, and the member after that if any.
  static func chains(in text: String, roots: Set<String>) -> [(String, String, String?)] {
    let names = roots.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
    let pattern = try! NSRegularExpression(pattern: #"(?<![\w.])(?:self\.)?("# + names + #")\??\.(\w+)(?:\??\.(\w+))?"#)
    let ns = text as NSString
    return pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
      let root = ns.substring(with: match.range(at: 1)), first = ns.substring(with: match.range(at: 2))
      let second = match.range(at: 3).location != NSNotFound ? ns.substring(with: match.range(at: 3)) : nil
      return (root, first, second)
    }
  }

  /// Each member of a declaration, by name, with its body; a stored property with a value counts its value.
  static func members(in block: String) -> [(String, String)] {
    let text = withoutComments(block), ns = text as NSString
    let declaration = try! NSRegularExpression(pattern: #"\b(?:(?:var|let|func)\s+([A-Za-z_]\w*)|(subscript)\s*(?=[(<]))"#)
    var found: [(String, String)] = []
    for match in declaration.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
      let named = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
      let name = ns.substring(with: named)
      var index = match.range.location + match.range.length, depth = 0, start: Int?
      while index < ns.length {
        let c = ns.character(at: index)
        if c == 40 || c == 91 { depth += 1 } else if c == 41 || c == 93 { depth -= 1 }
        else if depth == 0, c == 10 || c == 61 { break }
        else if depth == 0, c == 123 { start = index; break }
        index += 1
      }
      guard let open = start, let close = closing(ns, from: open) else { found.append((name, "")); continue }
      found.append((name, ns.substring(with: NSRange(location: open, length: close - open + 1))))
    }
    return found
  }

  /// The blocks of `class/struct/actor/enum Name` and of `extension Name` in `text`.
  static func declarations(of name: String, in source: String) -> [String] {
    let text = withoutComments(source), ns = text as NSString
    let opening = try! NSRegularExpression(pattern: #"\b(?:class|struct|enum|extension)\s+"# + name + #"\b"#)
    return opening.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
      var index = match.range.location + match.range.length
      while index < ns.length, ns.character(at: index) != 123 { index += 1 }
      guard index < ns.length, let close = closing(ns, from: index) else { return nil }
      return ns.substring(with: NSRange(location: index, length: close - index + 1))
    }
  }

  /// Every struct and class in `source` with its own code: the code of a type nested in it belongs to the nested type,
  /// and an `extension` of a type belongs to it. A representable's `Coordinator` belongs to the representable, which
  /// hands it the store's state each time the representable is updated.
  static func types(in source: String) -> [(String, String)] {
    let text = withoutComments(source), ns = text as NSString
    let opening = try! NSRegularExpression(pattern: #"\b(struct|class|extension)\s+([A-Z]\w*)"#)
    var spans: [(name: String, open: Int, close: Int)] = []
    for match in opening.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
      var index = match.range.location + match.range.length
      while index < ns.length, ns.character(at: index) != 123 {
        if ns.character(at: index) == 10, ns.substring(with: NSRange(location: match.range.location, length: index - match.range.location)).contains("=") { break }
        index += 1
      }
      guard index < ns.length, ns.character(at: index) == 123, let close = closing(ns, from: index) else { continue }
      let name = ns.substring(with: match.range(at: 2))
      if name != "Coordinator" { spans.append((name, index, close)) }
    }
    return spans.map { span in
      var own = "", cursor = span.open
      let inner = spans.filter { $0.open > span.open && $0.close < span.close }
        .filter { candidate in !spans.contains { $0.open > span.open && $0.open < candidate.open && $0.close > candidate.close } }
      for nested in inner.sorted(by: { $0.open < $1.open }) {
        own += ns.substring(with: NSRange(location: cursor, length: nested.open - cursor))
        cursor = nested.close + 1
      }
      own += ns.substring(with: NSRange(location: cursor, length: span.close + 1 - cursor))
      return (span.name, own)
    }
  }

  private static func closing(_ ns: NSString, from open: Int) -> Int? {
    var level = 0, index = open
    while index < ns.length {
      let c = ns.character(at: index)
      if c == 123 { level += 1 } else if c == 125 { level -= 1; if level == 0 { return index } }
      index += 1
    }
    return nil
  }

  private static func identifiers(in text: String) -> Set<String> {
    let pattern = try! NSRegularExpression(pattern: #"(?<![\w.])[A-Za-z_]\w*"#)
    let ns = text as NSString
    return Set(pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) })
  }

  /// The text without line comments; a `//` inside a string, as in a URL, stays.
  static func withoutComments(_ text: String) -> String {
    text.components(separatedBy: "\n").map { line -> String in
      var inString = false, escaped = false, previous: Character = " "
      for (offset, c) in line.enumerated() {
        if escaped { escaped = false } else if c == "\\" { escaped = true }
        else if c == "\"" { inString.toggle() }
        else if !inString, c == "/", previous == "/" { return String(line.prefix(offset - 1)) }
        previous = c
      }
      return line
    }.joined(separator: "\n")
  }
}
