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
  static let links = ["work": "fileWork", "scanState": "scans", "deletionState": "mutations"]
  /// Types that hold a store and read it only when asked, never to draw: the menus validate an item as it opens, the
  /// key monitor reads the store as a key arrives, the interface check waits by asking again, the shutdown asks once
  /// as the window closes.
  static let readOnDemand: Set<String> = ["ReaderMenus", "MediaKeyboardShortcuts", "InterfaceCheckDriver", "ReaderShutdown"]

  private static var sources: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources").standardizedFileURL
  }
  /// Every Swift file of the app's sources, in every folder.
  static func allFiles() -> [URL] {
    let found = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
    return found.filter { $0.pathExtension == "swift" }.sorted { $0.path < $1.path }
  }

  /// The types the check reads in a file: every type of the reader's views and of the app, and anywhere else every type
  /// that draws (a SwiftUI view or an AppKit-backed one), so a view kept beside the store's code is read too.
  static func checkedTypes(in source: String, file: URL) -> [(String, String)] {
    let found = types(in: source)
    let folder = file.path.components(separatedBy: "/Sources/").last?.components(separatedBy: "/").first ?? ""
    if ["ReaderViews", "RelayBar"].contains(folder) { return found }
    let drawing = drawingTypes(in: source)
    return found.filter { drawing.contains($0.0) }
  }

  /// The names of the types in `source` declared as a SwiftUI view or an AppKit view representable.
  static func drawingTypes(in source: String) -> Set<String> {
    let text = withoutComments(source), ns = text as NSString
    let pattern = try! NSRegularExpression(
      pattern: #"\b(?:struct|class|extension)\s+([A-Z]\w*)[^{]*?:\s*[^{]*?\b(?:View|NSViewRepresentable|NSViewControllerRepresentable)\b[^{]*\{"#)
    return Set(pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) })
  }

  private static func files(in folder: String) -> [URL] {
    let root = sources.appendingPathComponent(folder)
    let found = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
    return found.filter { $0.pathExtension == "swift" }.sorted { $0.path < $1.path }
  }

  func testEveryViewObservesThePartsItReads() throws {
    let model = try Self.model(), actions = try Self.actionsRead(model: model)
    var missing: [String] = [], views = 0
    for file in Self.allFiles() {
      let text = try String(contentsOf: file, encoding: .utf8)
      for (name, block) in Self.checkedTypes(in: text, file: file) where !Self.readOnDemand.contains(name) {
        let needed = Self.partsRead(by: block, model: model, actions: actions)
        guard !needed.isEmpty else { continue }
        views += 1
        let lacking = needed.subtracting(Self.observedParts(in: block))
        if !lacking.isEmpty { missing.append("\(file.lastPathComponent) \(name): \(lacking.sorted().joined(separator: ", "))") }
      }
    }
    XCTAssertGreaterThan(views, 20, "the views that read the store's parts were found")
    XCTAssertEqual(missing, [], "Views that read a part without observing it")
  }

  /// A view observes only the parts whose state it draws, so a change to another part does not redraw it. The store's
  /// parts reach every view in the environment; a view declares only those it reads.
  func testNoViewObservesAPartItDoesNotRead() throws {
    let model = try Self.model(), actions = try Self.actionsRead(model: model)
    var extra: [String] = []
    for file in Self.allFiles() {
      let text = try String(contentsOf: file, encoding: .utf8)
      for (name, block) in Self.checkedTypes(in: text, file: file) where !Self.readOnDemand.contains(name) {
        let unread = Self.observedParts(in: block).subtracting(Self.partsRead(by: block, model: model, actions: actions))
        if !unread.isEmpty { extra.append("\(file.lastPathComponent) \(name): \(unread.sorted().joined(separator: ", "))") }
      }
    }
    XCTAssertEqual(extra, [], "Views that observe a part they do not read")
  }

  /// What reading each member costs, worked out from the sources.
  func testTheModelFollowsAMemberThroughTheMembersItCalls() throws {
    let model = try Self.model()
    XCTAssertTrue(model["store.hasAvailableSelection"]?.isSuperset(of: ["store", "scans", "fileWork", "searchState"]) == true,
                  "the selected file can be a search result: \(model["store.hasAvailableSelection"] ?? [])")
    XCTAssertTrue(model["mutations.canDelete"]?.isSuperset(of: ["mutations", "scans", "fileWork"]) == true,
                  "\(model["mutations.canDelete"] ?? [])")
    XCTAssertEqual(model["transfers.canUpload"]?.contains("transfers"), false,
                   "Upload's availability reads the shared busy state, not a copy's progress")
    XCTAssertEqual(model["transfers.transfer"]?.contains("transfers"), true)
    XCTAssertEqual(model["fileWork.isFileOperation"], ["fileWork"])
  }

  // MARK: The check checks itself

  /// The ways round the check found in review, each caught: a store or a part under a name with no type written, a
  /// store handed in as a function's or a closure's parameter, and a view kept outside the views' folders.
  func testItFindsAStoreUnderAnotherNameAndAViewElsewhere() {
    let model: [String: Set<String>] = ["scans.isScanning": ["scans"], "store.busy": ["store", "fileWork"]]
    XCTAssertEqual(Self.partsRead(by: """
        @ObservedObject var store: LibraryStore
        var body: some View { let s = store; Text(s.scans.isScanning ? "a" : "b") }
      """, model: model), ["scans"])
    XCTAssertEqual(Self.partsRead(by: """
        @ObservedObject var store: LibraryStore
        var body: some View { let scans = store.scans; let again = scans; Text(again.isScanning ? "a" : "b") }
      """, model: model), ["scans"])
    XCTAssertEqual(Self.partsRead(by: """
        var body: some View { label(of: model) }
        func label(of s: LibraryStore) -> some View { Text(s.busy ? "a" : "b") }
      """, model: model), ["fileWork"])
    XCTAssertEqual(Self.partsRead(by: """
        var body: some View { Row(make: { (s: LibraryStore) in s.scans.isScanning }) }
      """, model: model), ["scans"])
    let elsewhere = """
      struct Helper: View {
        @ObservedObject var store: LibraryStore
        var body: some View { Text(store.scans.isScanning ? "a" : "b") }
      }
      final class Worker { let store: LibraryStore; func run() { _ = store.scans.isScanning } }
      """
    let file = URL(fileURLWithPath: "/x/Sources/ReaderKit/Helpers/Helper.swift")
    XCTAssertEqual(Self.checkedTypes(in: elsewhere, file: file).map(\.0), ["Helper"])
    XCTAssertEqual(Set(Self.checkedTypes(in: elsewhere, file: URL(fileURLWithPath: "/x/Sources/ReaderViews/Helper.swift")).map(\.0)),
                   ["Helper", "Worker"])
  }

  /// A view that lists the file actions at a place reads what the actions read; one that only holds a view that
  /// lists them does not, and neither does a type that builds an action's host on demand.
  func testAViewThatListsTheFileActionsReadsWhatTheActionsRead() throws {
    let model = try Self.model(), actions = try Self.actionsRead(model: model)
    XCTAssertTrue(actions.isSuperset(of: ["fileWork", "mutations"]), "\(actions)")
    XCTAssertEqual(Self.partsRead(by: """
        @ObservedObject var store: LibraryStore
        var body: some View { ForEach(PlacedActions.shown(store, at: place)) { Text($0.id) } }
      """, model: model, actions: actions), actions)
    XCTAssertEqual(Self.partsRead(by: """
        @ObservedObject var store: LibraryStore
        var body: some View { PlacedActions(store: store, place: place) }
      """, model: model, actions: actions), [])
  }

  /// A part's member reads its own part only through a published property; reading it through a member that does, or
  /// handing on `self`, counts too.
  func testAPartsMemberReadsItsPartOnlyThroughWhatThePartPublishes() {
    let bodies = ["transfers.transfer": "", "transfers.title": "{ transfer?.name ?? \"\" }",
                  "transfers.canUpload": "{ !work.isFileOperation && ready }", "transfers.ready": "{ context?.isClosing == false }",
                  "transfers.shown": "{ hasTransfer }", "transfers.hasTransfer": "{ transfer != nil }",
                  "transfers.me": "{ self }", "transfers.watched": "{ didSet { work.changed() } }"]
    let model = Self.model(bodies: bodies, published: ["transfers": ["transfer"]])
    XCTAssertEqual(model["transfers.transfer"], ["transfers"])
    XCTAssertEqual(model["transfers.title"], ["transfers"])
    XCTAssertEqual(model["transfers.canUpload"], ["fileWork", "store"])
    XCTAssertEqual(model["transfers.shown"], ["transfers"])
    XCTAssertEqual(model["transfers.me"], ["transfers"])
    XCTAssertEqual(model["transfers.watched"], [], "an observer writes; it is not read with its property")
    XCTAssertEqual(Self.publishedNames(in: "  @Published public internal(set) var transfer: FileTransfer? { didSet { x() } }\n  var other = 1"),
                   ["transfer"])
    let commands = Self.commands(in: """
      func exportFile(_ photo: PhotoItem) { run() }
      public func canExport(_ photo: PhotoItem) -> Bool { true }
      func send(progress: @escaping (Int) -> Void) async throws { }
      func pick<T: Equatable>(_ a: T) -> T { a }
      """)
    XCTAssertEqual(commands, ["exportFile", "send"])
  }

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
  /// with, and `store` for the store's own state. A part's member changes with its own part only when it reads one of
  /// the part's published properties, directly or through a member it calls: a part's command that reads only the
  /// shared busy state (`canUpload`) does not ask its reader to observe the part.
  static func model() throws -> [String: Set<String>] {
    var bodies: [String: String] = [:], published: [String: Set<String>] = [:], commands: Set<String> = []
    for file in files(in: "ReaderKit") {
      let text = try String(contentsOf: file, encoding: .utf8)
      for block in StoreForwardingTests.storeDeclarations(in: text) {
        for (name, body) in members(in: block) { bodies["store." + name, default: ""] += body + "\n" }
        commands.formUnion(Self.commands(in: block).map { "store." + $0 })
      }
      for (part, type) in parts {
        for block in declarations(of: type, in: text) {
          for (name, body) in members(in: block) { bodies[part + "." + name, default: ""] += body + "\n" }
          published[part, default: []].formUnion(publishedNames(in: block))
          commands.formUnion(Self.commands(in: block).map { part + "." + $0 })
        }
      }
    }
    var result = model(bodies: bodies, published: published)
    // A command runs when a person clicks; naming it in a view draws nothing from it.
    for command in commands { result[command] = [] }
    return result
  }

  /// The functions of a declaration that return nothing: commands, such as `exportFile(_:)` and `dismissNotice()`.
  /// A function that returns a value (`canDownloadFolder(at:) -> Bool`) is read like a property.
  static func commands(in block: String) -> Set<String> {
    let text = withoutComments(block), ns = text as NSString
    let declaration = try! NSRegularExpression(pattern: #"\bfunc\s+([A-Za-z_]\w*)"#)
    var found: Set<String> = [], returning: Set<String> = []
    for match in declaration.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
      let name = ns.substring(with: match.range(at: 1))
      var index = match.range.location + match.range.length, depth = 0, arrow = false
      while index < ns.length {
        let c = ns.character(at: index)
        if c == 40 || c == 91 || c == 60 { depth += 1 } else if c == 41 || c == 93 { depth -= 1 }
        else if c == 62 { if index > 0, ns.character(at: index - 1) == 45 { if depth == 0 { arrow = true } } else { depth -= 1 } }
        else if depth == 0, c == 123 || c == 10 { break }
        index += 1
      }
      if arrow { returning.insert(name) } else { found.insert(name) }
    }
    return found.subtracting(returning)
  }

  /// The model from each member's body and each part's published properties.
  static func model(bodies: [String: String], published: [String: Set<String>]) -> [String: Set<String>] {
    let storeNames = Set(bodies.keys.filter { $0.hasPrefix("store.") }.map { String($0.dropFirst(6)) })
    var direct: [String: Set<String>] = [:], calls: [String: Set<String>] = [:]
    for (key, written) in bodies {
      // A stored property's `didSet` or `willSet` runs as it is written; reading the property reads none of it.
      let body = written.range(of: #"^\s*\{\s*(didSet|willSet)\b"#, options: .regularExpression) != nil ? "" : written
      let owner = String(key.prefix { $0 != "." }), name = String(key.dropFirst(owner.count + 1))
      var reads: Set<String> = [], called: Set<String> = []
      let tokens = identifiers(in: body)
      if owner == "store" || published[owner, default: []].contains(name)
          || !tokens.isDisjoint(with: published[owner, default: []]) || !tokens.isDisjoint(with: ["self", "objectWillChange"]) {
        reads.insert(owner)
      }
      let ownNames = Set(bodies.keys.filter { $0.hasPrefix(owner + ".") }.map { String($0.dropFirst(owner.count + 1)) })
      for token in tokens where ownNames.contains(token) { called.insert(owner + "." + token) }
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
    // A property, a function's or a closure's parameter: `store: LibraryStore`, `(_ s: LibraryStore)`, `w: inout FileWork`.
    let typed = try! NSRegularExpression(pattern: #"\b(\w+)\s*:\s*(?:inout\s+)?(?:@\w+\s+)*(\w+)[?!]?"#)
    let ns = text as NSString
    for match in typed.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
      let name = ns.substring(with: match.range(at: 1)), type = ns.substring(with: match.range(at: 2))
      if type == "LibraryStore" { stores.insert(name) }
      if let part = parts.first(where: { $0.value == type })?.key { held[name] = part }
    }
    // A name given to a store or a part without its type written: `let s = store`, `let work = store.fileWork`.
    let alias = try! NSRegularExpression(pattern: #"\b(?:let|var)\s+(\w+)\s*=\s*(?:self\.)?(\w+)(?:\.(\w+))?(?![\w.(\[])"#)
    var grew = true
    while grew {
      grew = false
      for match in alias.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
        let name = ns.substring(with: match.range(at: 1)), root = ns.substring(with: match.range(at: 2))
        let member = match.range(at: 3).location != NSNotFound ? ns.substring(with: match.range(at: 3)) : nil
        if let member {
          if stores.contains(root), parts[member] != nil, held[name] == nil { held[name] = member; grew = true }
        } else if stores.contains(root), !stores.contains(name) {
          stores.insert(name); grew = true
        } else if let part = held[root], held[name] == nil {
          held[name] = part; grew = true
        }
      }
    }
    var needed: Set<String> = []
    if !stores.isEmpty {
      for (_, first, member) in chains(in: text, roots: stores.union(stores.map { "$" + $0 })) {
        if parts[first] != nil {
          // `store.scans` alone hands the part on to a view that observes it; reading begins with its members.
          guard let member else { continue }
          needed.formUnion(model[first + "." + member] ?? [first])
        } else {
          needed.formUnion(model["store." + first] ?? [])
        }
      }
    }
    for (name, part) in held {
      for (_, member, _) in chains(in: text, roots: [name]) {
        needed.formUnion(model[part + "." + member] ?? [part])
      }
    }
    needed.remove("store")
    return needed
  }

  /// The parts a type reads, with what drawing the reader's file actions reads (`actions`) when it draws them: a view
  /// that lists the actions at a place (`PlacedActions.shown`) draws each one's title, visibility and enabled state,
  /// which the actions answer by reading the store and its parts.
  static func partsRead(by block: String, model: [String: Set<String>], actions: Set<String>) -> Set<String> {
    partsRead(by: block, model: model).union(drawsFileActions(block) ? actions : [])
  }

  /// Whether a type draws the reader's file actions at a place: it lists them with `PlacedActions.shown`, or is the
  /// view that does (`Self.shown`).
  static func drawsFileActions(_ block: String) -> Bool {
    withoutComments(block).range(of: #"\b(?:PlacedActions|Self)\.shown\("#, options: .regularExpression) != nil
  }

  /// The parts the reader's file actions and their host read (`ReaderKit/Actions`), as each reaches the store:
  /// `store`, or `library.store` in an action's closures.
  static func actionsRead(model: [String: Set<String>]) throws -> Set<String> {
    var read: Set<String> = []
    for file in files(in: "ReaderKit/Actions") {
      let text = try String(contentsOf: file, encoding: .utf8).replacingOccurrences(of: "library.store", with: "store")
      read.formUnion(partsRead(by: "let store: LibraryStore\n" + text, model: model))
    }
    return read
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

  /// The names of a declaration's `@Published` properties.
  static func publishedNames(in block: String) -> Set<String> {
    let text = withoutComments(block), ns = text as NSString
    let pattern = try! NSRegularExpression(pattern: #"@Published\b[^\n]*?\bvar\s+(\w+)"#)
    return Set(pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) })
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
