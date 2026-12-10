import DocumentReview
import PreviewSupport
import Combine
import CompositionFixtures
import Foundation
import RelayTransport
import Testing

@testable import MobileCore

private actor SearchFixture: RemoteFiles {
  var listed: [String] = []
  let folders: [String: [FileRow]]
  private var interruption: SFTPError?
  func interrupt(with error: SFTPError?) { interruption = error }
  var unreadable: Set<String> = []
  func denyListing(_ path: String) { unreadable.insert(path) }
  let pause: String?
  init(_ tree: [String: [String]], pause: String? = nil) {
    folders = tree.mapValues { names in
      names.map { name in
        var row = FileRow(
          name: name.trimmingCharacters(in: CharacterSet(charactersIn: "/@")),
          stamp: .init(directory: name.hasSuffix("/") || name.hasSuffix("@")))
        row.symbolicLink = name.hasSuffix("@")
        return row
      }
    }
    self.pause = pause
  }
  private var listedSignals: [String: [CheckedContinuation<Void, Never>]] = [:]
  /// Returns once `path` has been asked for, or after a long guard that only catches a hang.
  func waitUntilListed(_ path: String) async {
    guard !listed.contains(path) else { return }
    let guardTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(60))
      await self?.signal(path)
    }
    await withCheckedContinuation { listedSignals[path, default: []].append($0) }
    guardTask.cancel()
  }
  private func signal(_ path: String) {
    for waiter in listedSignals.removeValue(forKey: path) ?? [] { waiter.resume() }
  }
  func list(_ path: String) async throws -> [FileRow] {
    listed.append(path)
    signal(path)
    if let interruption { throw interruption }
    if unreadable.contains(path) { throw CocoaError(.fileReadNoPermission) }
    if path == pause { try await Task.sleep(for: .seconds(60)) }
    return folders[path] ?? []
  }
  func home() -> String { "/home" }
  func resolve(_ path: String) -> String { path }
  func stat(_ path: String) throws -> FileStamp { throw CocoaError(.fileReadUnknown) }
  func read(_ path: String, limit: Int) throws -> Data {
    Issue.record("Name index read file contents")
    throw CocoaError(.fileReadUnknown)
  }
}

private func finished(_ index: NameIndex, _ query: String) async throws -> ([NameHit], String?) {
  let (_, hits, status) = try #require(
    await index.results(query, visits: [], since: nil, waitForIndex: true))
  let diagnostics = await index.diagnostics
  #expect(status?.hasPrefix("Indexing") != true, "\(diagnostics)")
  return (hits, status)
}

/// Waits on what the walker has listed, not on the clock, so a busy machine cannot stop it early.
@Test(.timeLimit(.minutes(1))) func breadthFirstResumeAndDeferredSearch() async throws {
  let store = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: store) }
  let host = Profile(host: "test.invalid", account: "reader")
  let tree = [
    "/notes": ["a/", "b/", ".secret", "link@", "env/"],
    "/notes/a": ["deep/"], "/notes/b": ["first.md"], "/notes/a/deep": ["second.md"],
  ]
  func index(_ files: SearchFixture) -> NameIndex {
    NameIndex(
      files: files, directory: store, profile: host, fingerprint: "pin", home: "/home",
      pins: ["/notes"])
  }
  let first = SearchFixture(tree, pause: "/notes/b")
  let initial = index(first)
  await initial.prepare(deferred: true)
  #expect(await first.listed.isEmpty)
  _ = await initial.results("md", visits: [], since: nil)
  // Folders in one batch are listed together, so their order is not fixed; the walk stops at the paused folder.
  await first.waitUntilListed("/notes/b")
  await initial.stop()
  #expect(await first.listed.sorted() == ["/home", "/notes", "/notes/a", "/notes/b"])
  let second = SearchFixture(tree)
  let restored = index(second)
  await restored.prepare(deferred: false)
  let matches = try await finished(restored, "md")
  #expect(matches.0.map(\.id) == ["/notes/b/first.md", "/notes/a/deep/second.md"])
  #expect(await second.listed.sorted() == ["/notes/a/deep", "/notes/b"])
  await restored.stop()
}

@Test func cappedPlacesRespectDepthAndRefreshFromBrowsing() async throws {
  let store = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: store) }
  let files = SearchFixture([
    "/home": ["a/"], "/home/a": ["b/"], "/notes": ["a/", "b/", "first", "second"],
  ])
  let index = NameIndex(
    files: files, directory: store, profile: Profile(host: "test.invalid", account: "reader"),
    fingerprint: "key", home: "/home", pins: ["/notes"], fileLimit: 1, folderLimit: 1)
  await index.prepare(deferred: false)
  let result = try await finished(index, "first")
  #expect(result.0.map(\.id) == ["/notes/first"])
  #expect(result.1 == NameIndex.limitNotice)
  #expect(await files.listed.sorted() == ["/home", "/home/a", "/notes", "/notes/a"])
  await index.observed(
    .init(rows: [.init(name: "replacement", stamp: .init(directory: false))], truncated: false),
    folder: "/notes")
  #expect(try await finished(index, "first").0.isEmpty)
  #expect(try await finished(index, "replacement").0.count == 1)
  await index.stop()
}

@Test @MainActor func cacheIdentityAndOfflineRemoval() async throws {
  let store = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: store) }
  let host = Profile(host: "test.invalid", account: "reader")
  func walk(_ profile: Profile, _ key: String) async throws -> [String] {
    let files = SearchFixture(["/notes": ["note"]])
    let index = NameIndex(
      files: files, directory: store, profile: profile, fingerprint: key, home: "/home",
      pins: ["/notes"])
    await index.prepare(deferred: true)
    #expect(try await finished(index, "note").0.count == 1)
    await index.stop()
    return await files.listed
  }
  #expect(try await walk(host, "one").count == 2)
  #expect(try await walk(host, "one").isEmpty)
  #expect(try await walk(host, "two").count == 2)
  var other = host
  other.account = "another"
  #expect(try await walk(other, "one").count == 2)
  let coreDirectory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: coreDirectory) }
  let core = try MobileComposition(
    directory: coreDirectory, cache: coreDirectory.appending(path: "cache"),
    plugins: MobileComposition.plugins, keys: DemoKeys())
  defer { Task { await core.runtime.shutdown() } }
  var prefs = Preferences()
  prefs.hosts = [host]
  prefs.homeFolders = [host.id: "/home"]
  NameIndex.prune(directory: store, keeping: core.searchRoots(prefs))
  #expect(try await walk(host, "one") == ["/notes"])
  prefs.set(fileSearchPlugin, for: host.id, enabled: false)
  NameIndex.prune(directory: store, keeping: core.searchRoots(prefs))
  #expect(try await walk(host, "one").count == 2)
  prefs.hosts = []
  NameIndex.prune(directory: store, keeping: core.searchRoots(prefs))
  #expect(try FileManager.default.contentsOfDirectory(atPath: store.path).isEmpty)
}

@Test func refreshDropsNamesUnderUnreadableFolders() async throws {
  let store = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: store) }
  let host = Profile(host: "test.invalid", account: "reader")
  let files = SearchFixture(["/home": ["drafts/", "note.md"], "/home/drafts": ["old-note.md"]])
  func makeIndex() -> NameIndex {
    NameIndex(
      files: files, directory: store, profile: host, fingerprint: "pin", home: "/home", pins: [])
  }
  let first = makeIndex()
  await first.prepare(deferred: false)
  #expect(try await finished(first, "note").0.count == 2)
  await first.stop()

  await files.denyListing("/home/drafts")
  let refreshed = makeIndex()
  await refreshed.prepare(deferred: false, now: Date().addingTimeInterval(901))
  #expect(try await finished(refreshed, "note").0.map(\.id) == ["/home/note.md"])
  await refreshed.stop()
  let restored = makeIndex()
  await restored.prepare(deferred: true)
  #expect(try await finished(restored, "old-note").0.isEmpty)
  await restored.stop()
}

@Test func replacingDirectoryReleasesItsSearchBudget() async throws {
  let store = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: store) }
  let files = SearchFixture(["/home": ["drafts/"], "/home/drafts": ["old.md"]])
  let index = NameIndex(
    files: files, directory: store, profile: Profile(host: "test.invalid", account: "reader"),
    fingerprint: "pin", home: "/home", pins: [], fileLimit: 1)
  await index.prepare(deferred: false)
  #expect(try await finished(index, "old.md").0.count == 1)
  await index.observed(
    .init(rows: [.init(name: "new.md", stamp: .init(directory: false))], truncated: false),
    folder: "/home")
  let (hits, status) = try await finished(index, ".md")
  #expect(hits.map(\.id) == ["/home/new.md"])
  #expect(status == nil)
  await index.stop()
}

@Test(arguments: [SFTPError.closed, .handleLimit])
func checkingProgressDoesNotRetryAnInterruptedWalk(_ interruption: SFTPError) async throws {
  let store = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: store) }
  let files = SearchFixture(["/home": ["note.md"]])
  let index = NameIndex(
    files: files, directory: store, profile: Profile(host: "test.invalid", account: "reader"),
    fingerprint: "pin", home: "/home", pins: [])
  await files.interrupt(with: interruption)
  await index.prepare(deferred: true)
  let (revision, partial, status) = try #require(
    await index.results("note", visits: [], since: nil, waitForIndex: true))
  #expect(partial.isEmpty && status == nil)
  let poll = await index.results("note", visits: [], since: revision, waitForIndex: true)
  #expect(poll == nil)
  #expect(await files.listed == ["/home"])
  await files.interrupt(with: nil)
  #expect(try await finished(index, "note").0.map(\.id) == ["/home/note.md"])
  await index.stop()
}

@Test func namesRankPrefixesWordsTitlesAndReadPaths() {
  let paths = ["café/z", "decafeteria", "big-cafe", "cafes", "read/café.md", "x"]
  func hits(_ query: String, _ paths: [String]) -> [String] {
    let candidates = paths.map { path in
      NameMatcher.Candidate(
        path: "/" + path, relative: path, rootLabel: nil,
        entry: .init(name: (path as NSString).lastPathComponent, directory: false))
    }
    return NameMatcher.matches(
      query, candidates: candidates, foldedTitles: [PathKey("/read/café.md"): "Memo", PathKey("/x"): "Café society"].mapValues(SearchMatching.fold)
    ).map(\.id)
  }
  #expect(
    hits("CAFE", paths) == [
      "/x", "/read/café.md", "/cafes", "/big-cafe", "/decafeteria", "/café/z",
    ])
  #expect(hits("read memo", paths) == ["/read/café.md"])
  #expect(hits("cafe", (1...35).map { "cafe-\($0)" }).count == 30)
}

/// Typing "note" lists a name with the letters only scattered through it while fewer than five names contain the text,
/// after those that do; with five, it is left out. The Mac start page and palette follow the same rule.
@Test func lettersInOrderGiveWayToNamesThatContainTheText() {
  func hits(_ names: [String]) -> [String] {
    let candidates = names.map { name in
      NameMatcher.Candidate(path: "/" + name, relative: name, rootLabel: nil, entry: .init(name: name, directory: false))
    }
    return NameMatcher.matches("note", candidates: candidates, foldedTitles: [:]).map(\.id)
  }
  let few = ["Insurance quote estimate.pdf", "notes.md"]
  #expect(hits(few) == ["/notes.md", "/Insurance quote estimate.pdf"])
  #expect(hits(few + ["footnote.md", "Notebook.md", "keynote.key", "my notes.txt"]).count == 5)
  #expect(!hits(few + ["footnote.md", "Notebook.md", "keynote.key", "my notes.txt"]).contains("/Insurance quote estimate.pdf"))
}

/// The shared search rule's cases, which the Mac reader's library search runs too.
@Test func sharedSearchRuleCases() {
  for sample in SearchRuleFixture.allCases {
    let candidates = sample.candidates.map { path in
      NameMatcher.Candidate(
        path: "/" + path, relative: path, rootLabel: nil,
        entry: .init(name: (path as NSString).lastPathComponent, directory: false))
    }
    let found = NameMatcher.matches(sample.query, candidates: candidates, foldedTitles: [:]).map(\.id)
    #expect(found == sample.expected.map { "/" + $0 }, "\(sample.rawValue)")
  }
}

private actor PageTrafficFixture: RemoteFiles {
  var events: [String] = []
  /// The index whose walk lists here: the page waits until that walk has given way to it.
  var index: NameIndex?
  func watch(_ index: NameIndex) { self.index = index }
  func home() -> String { "/" }
  func resolve(_ path: String) -> String { path }
  func stat(_ path: String) -> FileStamp { .init(directory: false) }
  func list(_ path: String) async throws -> [FileRow] {
    events.append("listing began")
    while !events.contains("page began") {
      try await Task.sleep(for: .milliseconds(2))
    }
    try await NameIndex.walker?.yieldToPages()
    events.append("listing continued")
    return []
  }
  func read(_ path: String, limit: Int) async throws -> Data {
    events.append("page began")
    // The page stays in flight until the listing is waiting for it: a signal from the index, not a pause.
    while await (index?.yielding ?? 0) == 0 { await Task.yield() }
    events.append("page finished")
    return Data()
  }
}

/// Waits on the events, not on the clock, so a busy machine cannot reorder them.
@Test(.timeLimit(.minutes(1))) func listingYieldsToForegroundPage() async throws {
  let store = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: store) }
  let base = PageTrafficFixture()
  let index = NameIndex(
    files: base, directory: store, profile: Profile(host: "test.invalid", account: "reader"),
    fingerprint: "pin", home: "/", pins: [])
  await base.watch(index)
  await index.prepare(deferred: false)
  while await base.events.isEmpty { try await Task.sleep(for: .milliseconds(2)) }
  let visible = IndexedFiles(base: base, index: index)
  _ = try await visible.read("/note", limit: 32)
  _ = try await finished(index, "note")
  #expect(
    await base.events == ["listing began", "page began", "page finished", "listing continued"])
  await index.stop()
}

@Test(.timeLimit(.minutes(1))) @MainActor func selectedSearchHitOpensAndHostOverrideRemovesIndex() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let demo = try DemoHost()
  let cache = directory.appending(path: "cache")
  let core = try MobileComposition(directory: directory, cache: cache, plugins: MobileComposition.plugins, keys: DemoKeys()) {
    _, _, _ in demo
  }
  let profile = try await demo.install(in: core)
  let demand = core.demand
  let readers = core.runtime.port(Readers.self, realm: profile.realm)
  demand.show(profile.id, in: UUID())
  for await ready in readers.$value.map({ @Sendable in $0 != nil }).values where ready { break }
  let index = try #require(core.runtime.service(FileSearch.self, realm: profile.realm))
  let hit = try #require(try await finished(index, "session 18").0.first)
  let reader = try #require(core.runtime.service(Readers.self, realm: profile.realm))
  #expect(try await reader.open(hit.id).title == "Session notes")
  let prefs = core.profiles
  try prefs.update { $0.set(fileSearchPlugin, for: profile.id, enabled: false) }
  await core.runtime.settled()
  #expect(core.runtime.service(FileSearch.self, realm: profile.realm) == nil)
  #expect(core.runtime.service(Files.self, realm: profile.realm) != nil)
  #expect(
    !FileManager.default.fileExists(
      atPath: cache.appending(path: "file-search").appending(path: profile.id.uuidString).path))
  await core.runtime.shutdown()
}

@Test func orderedLetterFixturesKeepLiteralFileSearchOptIn() throws {
  for sample in QuickOpenFixture.cases {
    let query = try #require(SearchMatching.Query(sample.query))
    let name = (sample.path as NSString).lastPathComponent
    #expect(SearchMatching.quickRank(query, name: name, path: sample.path) == sample.rank)
    #expect(SearchMatching.emphasis(query, in: sample.path) == sample.marks)
    if (sample.rank ?? 0) >= 4 {
      #expect(!SearchMatching.matches(query, path: SearchMatching.fold(sample.path), names: [SearchMatching.fold(name)]))
    }
  }
}

@Test func reservedFoldersAreAbsentFromListingsCompletionAndIndexedPlaces() async throws {
  let store = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: store) }
  let files = SearchFixture(["/home": [".ReLaYbAr/", ".other/"], "/home/.ReLaYbAr": ["secret.md"]])
  #expect(try await files.listing("/home").rows.map(\.name) == [".other"])
  #expect(try await completePath(".R", "/home", files).isEmpty)
  let index = NameIndex(files: files, directory: store, profile: Profile(host: "test.invalid", account: "reader"),
                        fingerprint: "pin", home: "/home", pins: ["/home/.ReLaYbAr"])
  await index.prepare(deferred: false)
  #expect(try await finished(index, "secret").0.isEmpty)
  #expect(await !files.listed.contains("/home/.ReLaYbAr"))
  await index.stop()
}

private actor TextIndexFixture: RemoteFiles {
  var contents = ["report.md": "Alpha\nBody token", "older.txt": "old", "ignored.json": "token"]
  var reads: [String] = []
  func home() -> String { "/" }
  func resolve(_ path: String) -> String { path }
  func stat(_ path: String) throws -> FileStamp {
    let name = (path as NSString).lastPathComponent
    let body = try #require(contents[name])
    return .init(size: UInt64(body.utf8.count), modified: name == "older.txt" ? 1 : 2, directory: false)
  }
  func list(_ path: String) throws -> [FileRow] {
    try contents.keys.map { .init(name: $0, stamp: try stat("/" + $0)) }
  }
  func read(_ path: String, limit: Int) throws -> Data {
    reads.append(path)
    return Data(try #require(contents[(path as NSString).lastPathComponent]).utf8)
  }
  func update() { contents["report.md"] = "A changed quarterly report" }
}

@Test func textIndexMatchesAcrossFieldsResumesAndReplacesChangedFiles() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let profile = Profile(host: "test.invalid", account: "reader")
  let files = TextIndexFixture()
  func index(limit: Int = 1, bytes: Int = 32 << 20) -> NameIndex {
    NameIndex(files: files, directory: directory, profile: profile, fingerprint: "key",
              home: "/", pins: [], documentLimit: limit, byteLimit: bytes)
  }
  let first = index()
  await first.prepare(deferred: false)
  let (hits, status) = try await finished(first, "report token")
  #expect(hits.map(\.id) == ["/report.md"])
  #expect(hits.first?.subtitle == "Body token" && hits.first?.line == 2)
  #expect(status == NameIndex.textLimitNotice(1))
  await first.stop()
  let next = index()
  await next.prepare(deferred: false)
  #expect(try await finished(next, "token").0.count == 1)
  #expect(await files.reads == ["/report.md"])
  await files.update()
  await next.observed(try await files.listing("/"), folder: "/")
  #expect(try await finished(next, "changed").0.count == 1)
  #expect(try await finished(next, "token").0.isEmpty)
  await next.stop()
  let smaller = index(limit: 2, bytes: 3)
  await smaller.prepare(deferred: false)
  #expect(try await finished(smaller, "old").0.map(\.id) == ["/older.txt"])
  #expect(try await finished(smaller, "changed").0.isEmpty)
  #expect(await files.reads == ["/report.md", "/report.md", "/older.txt"])
  await smaller.stop()
}

@Test func fileSearchRecallsOnlyThisProfilesFilesAndRanksAnOrderedLetterHit() async throws {
  let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let profile = Profile(host: "test.invalid", account: "reader")
  let files = SearchFixture(["/home": ["report.md", "rpmd.md"]])
  let index = NameIndex(files: files, directory: root, profile: profile, fingerprint: "key", home: "/home", pins: [])
  await index.prepare(deferred: true)
  let stamp = FileStamp(directory: false)
  let first = Visit.following("/home/report.md", profile: profile.id, stamp: stamp)
  var second = Visit.following("/home/rpmd.md", profile: profile.id, stamp: stamp)
  second.date = first.date.addingTimeInterval(-1)
  let foreign = Visit.following("/other.txt", profile: UUID(), stamp: stamp)
  let hidden = Visit.following("/home/.relaybar/notes.json", profile: profile.id, stamp: stamp)
  let history = [second, foreign, hidden, first]
  let empty = await index.results("", visits: history, since: nil, waitForIndex: true)
  #expect(empty?.1.map(\.id) == [first.path, second.path])
  let matches = await index.results("rpmd", visits: history, since: nil)
  #expect(matches?.1.map(\.id) == [second.path, first.path])
  await index.stop()
}

/// A document text file as build 44 saved it beside a place's names: a property list of paths, each with its stamp and
/// text. The text cache moved into the shared package; the file's shape did not.
private struct Build44Body: Codable, Equatable {
  struct Stamp: Codable, Equatable { var size: UInt64?; var modified: UInt32?; var directory: Bool }
  struct Body: Codable, Equatable { var stamp: Stamp; var text: String }
  var path: String
  var body: Body
}

@Test func documentTextSavedByBuild44StillLoadsAndIsSavedInTheSameShape() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let profile = Profile(host: "test.invalid", account: "reader")
  let files = TextIndexFixture()
  func index() -> NameIndex {
    NameIndex(files: files, directory: directory, profile: profile, fingerprint: "key", home: "/", pins: [], documentLimit: 1)
  }
  let first = index()
  await first.prepare(deferred: false)
  _ = try await finished(first, "token")
  await first.stop()
  let saved = try #require(
    FileManager.default.subpaths(atPath: directory.path)?.first { $0.hasSuffix(".text") }.map { directory.appending(path: $0) })
  let report = Build44Body(path: "/report.md", body: .init(stamp: .init(size: 16, modified: 2, directory: false), text: "Alpha\nBody token"))
  #expect(try PropertyListDecoder().decode([Build44Body].self, from: Data(contentsOf: saved)) == [report])
  // A file written by build 44, with text the host no longer has: it is searched without being read again.
  var older = report
  older.body.text = "Alpha\nKept harbour"
  try PropertyListEncoder().encode([older]).write(to: saved)
  let next = index()
  await next.prepare(deferred: false)
  #expect(try await finished(next, "harbour").0.map(\.id) == ["/report.md"])
  #expect(await files.reads == ["/report.md"])
  await next.stop()
}

@Test func fileStampsRoundTripThroughTheSearchCachesStamp() {
  for stamp in [FileStamp(size: 16, modified: 2, directory: false), FileStamp(size: nil, modified: nil, directory: true),
                FileStamp(size: .max, modified: .max, directory: false), FileStamp(size: 0, modified: nil, directory: false)] {
    #expect(FileStamp(searchStamp: stamp.searchStamp) == stamp)
  }
  #expect(FileStamp(size: 1, modified: 2, directory: false).searchStamp != FileStamp(size: 12, modified: nil, directory: false).searchStamp)
  #expect(FileStamp(searchStamp: "1 2") == nil)
}

/// Names are saved as short lists; a place saved before, with each name as a keyed object, still loads from its cache
/// and is not walked again.
@Test func aPlaceSavedWithKeyedNamesStillLoads() async throws {
  let store = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: store) }
  let host = Profile(host: "test.invalid", account: "reader")
  let tree = ["/notes": ["a/", "first.md"], "/notes/a": ["second.md"]]
  let first = NameIndex(files: SearchFixture(tree), directory: store, profile: host, fingerprint: "pin", home: "/home",
                        pins: ["/notes"])
  await first.prepare(deferred: false)
  _ = try await finished(first, "md")
  await first.stop()
  // Each saved name rewritten in the keyed form the separate list replaced.
  let saved = try #require(FileManager.default.enumerator(at: store, includingPropertiesForKeys: nil)?
    .compactMap { $0 as? URL }.filter { !$0.hasDirectoryPath })
  var rewritten = 0
  for url in saved {
    guard var object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any],
      let folders = object["folderList"] as? [[String: Any]]
    else { continue }
    object["folderList"] = try folders.map { folder in
      var folder = folder
      let rows = try #require(folder["names"] as? [[Any]])
      folder["names"] = rows.map { (row: [Any]) -> [String: Any] in
        var name: [String: Any] = ["name": row[0], "directory": row[1]]
        func present(_ index: Int) -> Any? { row.count > index && !(row[index] is NSNull) ? row[index] : nil }
        if let modified = present(2) { name["modified"] = modified }
        if row.count > 5 {
          var stamp: [String: Any] = ["directory": row[5]]
          if let size = present(3) { stamp["size"] = size }
          if let time = present(4) { stamp["modified"] = time }
          name["stamp"] = stamp
        }
        rewritten += 1
        return name
      }
      return folder
    }
    try JSONSerialization.data(withJSONObject: object).write(to: url)
  }
  #expect(rewritten == 3)
  let files = SearchFixture(tree)
  let restored = NameIndex(files: files, directory: store, profile: host, fingerprint: "pin", home: "/home",
                           pins: ["/notes"])
  await restored.prepare(deferred: true)
  #expect(try await finished(restored, "md").0.map(\.id).sorted() == ["/notes/a/second.md", "/notes/first.md"])
  #expect(await files.listed.allSatisfy { !$0.hasPrefix("/notes") })
  await restored.stop()
}
