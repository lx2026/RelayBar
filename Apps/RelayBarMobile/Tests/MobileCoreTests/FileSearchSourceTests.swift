import Composition
import CompositionFixtures
import DocumentReview
import Foundation
import PreviewSupport
import ReaderCore
import Testing

@testable import MobileCore

/// A demo host with these files added, mounted with `plugins`, its realm shown and its reader ready.
@MainActor private func demoCore(plugins: [Plugin], extra: [String: Data])
  async throws -> (MobileComposition, Profile, URL)
{
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  let demo = try DemoHost(extra: extra)
  let core = try MobileComposition(
    directory: directory, cache: directory.appending(path: "cache"), plugins: plugins, keys: DemoKeys()) { _, _, _ in demo }
  let profile = try await demo.install(in: core)
  let readers = core.runtime.port(Readers.self, realm: profile.realm)
  core.demand.show(profile.id, in: UUID())
  for await ready in readers.$value.map({ @Sendable in $0 != nil }).values where ready { break }
  return (core, profile, directory)
}

/// The hits once the index has walked and read what its sources read.
private func indexed(_ index: NameIndex, _ query: String) async -> [NameHit] {
  await index.results(query, visits: [], since: nil, waitForIndex: true)?.1 ?? []
}

/// Asks until `holds` is true of the answer: a change of sources reaches the index in a task of its own. The test's
/// time limit is the only guard.
private func answer(_ index: NameIndex, _ query: String, until holds: @Sendable ([NameHit]) -> Bool) async -> [NameHit] {
  while true {
    let hits = await indexed(index, query)
    if holds(hits) { return hits }
    await Task.yield()
  }
}

private let companion = DemoHost.folder + "/samples/grid-0031.json"
private let prompt = Data(#"{"prompt": "an umber lighthouse at dusk", "steps": 30}"#.utf8)

@Test(.timeLimit(.minutes(1))) @MainActor func fileSearchFindsAnImageByItsCompanionsTextWhilePromptSearchIsOnForTheHost()
  async throws
{
  let (core, profile, directory) = try await demoCore(plugins: MobileComposition.plugins, extra: [companion: prompt])
  defer { try? FileManager.default.removeItem(at: directory) }
  // The plugin's node gives File Search its source in the host's realm: what the Plugins screen's map shows.
  #expect(core.runtime.contributions(ReaderKeys.SearchTextSources.self, realm: profile.realm).all.map(\.id).sorted()
    == [IndexedBody.source, PromptText.sourceID].sorted())
  #expect(core.composer.report(of: PreviewPlugins.promptSearch).failing.isEmpty)
  let index = try #require(core.runtime.service(FileSearch.self, realm: profile.realm))
  let hits = await indexed(index, "umber lighthouse")
  #expect(hits.map(\.id) == [DemoHost.image])
  #expect(hits.first?.subtitle.contains("umber lighthouse") == true)

  // Off for this host: the source goes, and its text is not searched.
  try core.profiles.update { $0.set(PreviewPlugins.promptSearch, for: profile.id, enabled: false) }
  await core.runtime.settled()
  #expect(core.runtime.contributions(ReaderKeys.SearchTextSources.self, realm: profile.realm).all.map(\.id) == [IndexedBody.source])
  let current = try #require(core.runtime.service(FileSearch.self, realm: profile.realm))
  #expect(await answer(current, "umber lighthouse") { $0.isEmpty }.isEmpty)
  // Its name is still found.
  #expect(await indexed(current, "grid-0031").map(\.id).contains(DemoHost.image))

  // On again: found again, from the text the index kept or read again.
  try core.profiles.update { $0.set(PreviewPlugins.promptSearch, for: profile.id, enabled: nil) }
  await core.runtime.settled()
  let again = try #require(core.runtime.service(FileSearch.self, realm: profile.realm))
  #expect(await answer(again, "umber lighthouse") { !$0.isEmpty }.map(\.id) == [DemoHost.image])
  await core.runtime.shutdown()
}

/// The tree RelayBar's host search is given (`SearchSourceTree`), on a host: File Search finds the same files by the
/// sources' text, the sample source's file and the image whose companion holds the prompt, and nothing else; RelayBar's
/// test of the same tree finds the same paths.
@Test(.timeLimit(.minutes(1))) @MainActor func theSharedTreeOnAHostFindsTheSameFilesAsRelayBar() async throws {
  let extra = Dictionary(uniqueKeysWithValues: SearchSourceTree.files.map { (DemoHost.folder + "/" + $0.key, $0.value) })
  let (core, profile, directory) = try await demoCore(plugins: MobileComposition.plugins + [SampleSearchSource.plugin], extra: extra)
  defer { try? FileManager.default.removeItem(at: directory) }
  let index = try #require(core.runtime.service(FileSearch.self, realm: profile.realm))
  for (query, paths) in SearchSourceTree.found {
    let hits = await indexed(index, query).map(\.id).filter { $0.hasPrefix(DemoHost.folder + "/") }
    #expect(hits.map { String($0.dropFirst(DemoHost.folder.count + 1)) } == paths, "\(query)")
  }
  await core.runtime.shutdown()
}

@Test(.timeLimit(.minutes(1))) @MainActor func aTestOnlySearchSourceMountedThroughThePluginsInputIsReadByFileSearch()
  async throws
{
  let file = DemoHost.folder + "/field." + SampleSearchSource.ext
  let extra = [file: Data("Notes on a quokka seen at dawn".utf8)]
  let (core, profile, directory) = try await demoCore(plugins: MobileComposition.plugins + [SampleSearchSource.plugin], extra: extra)
  defer { try? FileManager.default.removeItem(at: directory) }
  let index = try #require(core.runtime.service(FileSearch.self, realm: profile.realm))
  let hits = await indexed(index, "quokka")
  #expect(hits.map(\.id) == [file])
  #expect(hits.first?.subtitle == "Notes on a quokka seen at dawn")
  await core.runtime.shutdown()

  // Without the plugin in the list, the same file is found by its name only.
  let (plain, host, other) = try await demoCore(plugins: MobileComposition.plugins, extra: extra)
  defer { try? FileManager.default.removeItem(at: other) }
  let without = try #require(plain.runtime.service(FileSearch.self, realm: host.realm))
  #expect(await indexed(without, "quokka").isEmpty)
  #expect(await indexed(without, "field").map(\.id).contains(file))
  await plain.runtime.shutdown()

  let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appending(path: "Sources")
  let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
    .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
  #expect(!files.isEmpty)
  for url in files {
    let text = try String(contentsOf: url, encoding: .utf8)
    for name in [SampleSearchSource.sourceID, "\"\(SampleSearchSource.ext)\"", "SampleSearchSource"] {
      #expect(!text.contains(name), "\(url.lastPathComponent) names \(name)")
    }
  }
}

/// A host folder of images with JSON companions and documents, every read recorded.
private actor CompanionFixture: RemoteFiles {
  var contents: [String: (data: Data, modified: UInt32)]
  var reads: [String] = []
  init(_ files: [String: String], modified: [String: UInt32] = [:]) {
    contents = Dictionary(uniqueKeysWithValues: files.map { ($0.key, (Data($0.value.utf8), modified[$0.key] ?? 2)) })
  }
  func home() -> String { "/" }
  func resolve(_ path: String) -> String { path }
  func stat(_ path: String) throws -> FileStamp {
    let file = try #require(contents[(path as NSString).lastPathComponent])
    return .init(size: UInt64(file.data.count), modified: file.modified, directory: false)
  }
  func list(_ path: String) throws -> [FileRow] {
    try contents.keys.sorted().map { .init(name: $0, stamp: try stat("/" + $0)) }
  }
  func read(_ path: String, limit: Int) throws -> Data {
    reads.append(path)
    return try #require(contents[(path as NSString).lastPathComponent]).data
  }
  func change(_ name: String, to text: String) { contents[name] = (Data(text.utf8), (contents[name]?.modified ?? 0) + 1) }
}

private let promptSource = PromptText.hostSource(kinds: BuiltInKinds.catalog) { try await $0() }
private let documentSource = MobileDocumentText.source { try await $0() }

/// Prompt Search's budget on a host with other limits, as a plugin would declare it.
private func promptBudget(files: Int = 2_000, bytes: Int64 = 16 << 20) -> SearchReadBudget {
  SearchReadBudget(source: PromptText.sourceID, title: "Prompt Search", noun: "images", files: files, bytes: bytes)
}

/// One host for every index of a test: an index's cache is kept per host.
private let companionHost = Profile(host: "test.invalid", account: "reader")

private func companionIndex(_ files: CompanionFixture, _ directory: URL, sources: [SearchTextSourceContribution],
                            documentLimit: Int = 2_000, byteLimit: Int = 32 << 20,
                            budgets: [SearchReadBudget] = [PromptText.hostBudget], saving: Bool = false) -> NameIndex {
  NameIndex(files: files, directory: directory, profile: companionHost, fingerprint: "pin",
            home: "/", pins: [], sources: sources, kinds: placeKinds(extended: true),
            budgets: [.documents(files: documentLimit, bytes: byteLimit)] + budgets, saving: saving)
}

@Test func anImagesCompanionsAreReadByTheirOwnBudgetAndReadAgainWhenACompanionChanges() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let files = CompanionFixture([
    "cat.png": "png", "cat.json": #"{"prompt": "a tabby on a windowsill"}"#,
    "dog.png": "png", "dog.txt": "a spaniel in the rain",
    "notes.md": "the windowsill notes",
  ])
  // A limit of one for each: the documents' budget is their own, so the images' text does not take it.
  let index = companionIndex(files, directory, sources: [documentSource, promptSource], documentLimit: 1,
                             budgets: [promptBudget(files: 1)])
  await index.prepare(deferred: false)
  #expect(await indexed(index, "tabby").map(\.id) == ["/cat.png"])
  // Each source keeps its own limit of one: of the equally new images the first by path, `cat.png`, and of the
  // documents `dog.txt`, which is also `dog.png`'s companion.
  #expect(await indexed(index, "spaniel").map(\.id) == ["/dog.txt"])
  #expect(await indexed(index, "windowsill").map(\.id) == ["/cat.png"])
  // An image is never read: only its companions and the documents.
  #expect(await !files.reads.contains { $0.hasSuffix(".png") })
  let before = await files.reads.count
  await files.change("cat.json", to: #"{"prompt": "a calico on a windowsill"}"#)
  await index.observed(try await files.listing("/"), folder: "/")
  #expect(await indexed(index, "tabby").isEmpty)
  #expect(await indexed(index, "calico").map(\.id) == ["/cat.png"])
  #expect(await files.reads.count > before)
  await index.stop()
}

@Test func whileThePlaceSavesDataNoCompanionIsReadUntilASearchAsks() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let files = CompanionFixture(["cat.png": "png", "cat.json": #"{"prompt": "a tabby"}"#, "notes.md": "notes"])
  let index = companionIndex(files, directory, sources: [documentSource, promptSource])
  // Deferred, as File Search prepares while a plugin placed in the realm saves data.
  await index.prepare(deferred: true)
  #expect(await files.reads.isEmpty)
  #expect(await indexed(index, "tabby").map(\.id) == ["/cat.png"])
  #expect(await files.reads.sorted() == ["/cat.json", "/notes.md"])
  await index.stop()
}

@Test func withoutTheSourceItsTextIsNotSearchedAndNothingIsReadForIt() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let files = CompanionFixture(["cat.png": "png", "cat.json": #"{"prompt": "a tabby"}"#])
  let index = companionIndex(files, directory, sources: [documentSource])
  await index.prepare(deferred: false)
  #expect(await indexed(index, "tabby").isEmpty)
  #expect(await files.reads.isEmpty)
  await index.update(sources: [documentSource, promptSource])
  #expect(await indexed(index, "tabby").map(\.id) == ["/cat.png"])
  // Withdrawn: the kept text is not searched from the moment the index hears of it.
  await index.update(sources: [documentSource])
  #expect(await index.results("tabby", visits: [], since: nil)?.1.isEmpty == true)
  await index.stop()
}

@Test func anIncompleteReadIsMatchedButNotSavedAndIsReadAgain() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let files = CompanionFixture(["cat.png": "png", "cat.json": #"{"prompt": "a tabby"}"#, "cat.txt": "on a windowsill"])
  let failing = SearchTextSourceContribution(
    id: PromptText.sourceID, order: PromptText.sourceOrder, reads: { PromptText.reads($0, kinds: BuiltInKinds.catalog) },
    stamp: { $0.groupStamp }, cost: { PromptText.hostCost($0) },
    read: { file, access in
      // One more companion that could not be read: the text is all there, but incomplete.
      PromptText.host(await PromptText.hostCompanionText(of: file) { try await access.companionBytes($0, of: file) } + [nil])
    })
  let first = companionIndex(files, directory, sources: [failing])
  await first.prepare(deferred: false)
  #expect(await indexed(first, "tabby").map(\.id) == ["/cat.png"])
  #expect(await indexed(first, "windowsill").map(\.id) == ["/cat.png"])
  await first.stop()
  let reads = await files.reads.count
  let next = companionIndex(files, directory, sources: [promptSource])
  await next.prepare(deferred: false)
  #expect(await indexed(next, "windowsill").map(\.id) == ["/cat.png"])
  #expect(await files.reads.count > reads, "read again, not taken from the saved index")
  await next.stop()
}

/// The text file as this build saves it, read with build 44's shape: a document's entry is unchanged, and an image's
/// adds keys build 44 ignores.
private struct Build44Body: Codable, Equatable {
  struct Stamp: Codable, Equatable { var size: UInt64?; var modified: UInt32?; var directory: Bool }
  struct Body: Codable, Equatable { var stamp: Stamp; var text: String }
  var path: String
  var body: Body
}

@Test func companionTextIsSavedBesideDocumentsInBuild44sShapeAndFoundWithoutReadingAgain() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let json = #"{"prompt": "a tabby"}"#
  let files = CompanionFixture(["cat.png": "png", "cat.json": json, "notes.md": "notes"])
  let first = companionIndex(files, directory, sources: [documentSource, promptSource])
  await first.prepare(deferred: false)
  _ = await indexed(first, "tabby")
  await first.stop()
  let saved = try #require(
    FileManager.default.subpaths(atPath: directory.path)?.first { $0.hasSuffix(".text") }.map { directory.appending(path: $0) })
  let bodies = try PropertyListDecoder().decode([Build44Body].self, from: Data(contentsOf: saved))
  #expect(bodies.first { $0.path == "/notes.md" } == Build44Body(
    path: "/notes.md", body: .init(stamp: .init(size: 5, modified: 2, directory: false), text: "notes")))
  #expect(bodies.first { $0.path == "/cat.png" }?.body.text.contains("tabby") == true)
  let reads = await files.reads
  let next = companionIndex(files, directory, sources: [documentSource, promptSource])
  await next.prepare(deferred: true)
  // Searched from the saved index, before any walk: no read, no listing.
  #expect(await next.results("tabby", visits: [], since: nil)?.1.map(\.id) == ["/cat.png"])
  #expect(await indexed(next, "tabby").map(\.id) == ["/cat.png"])
  #expect(await files.reads == reads)
  await next.stop()
}

@Test func aHostCompanionsTextIsPrettyJSONOrItsTextAndNothingForBinary() {
  #expect(PromptText.companionText(data: Data(#"{"b":"café","a":1}"#.utf8), name: "x.json")
    == "{\n  \"a\" : 1,\n  \"b\" : \"café\"\n}")
  #expect(PromptText.companionText(data: Data("not json {".utf8), name: "x.json") == "not json {")
  #expect(PromptText.companionText(data: Data("plain".utf8), name: "x.txt") == "plain")
  #expect(PromptText.companionText(data: Data([0x61, 0x00]), name: "x.txt") == nil)
}

/// Holds a read until opened, and says when one has reached it: signals, not the clock.
private actor ReadGate {
  private var isOpen = false, wasReached = false
  private var held: [CheckedContinuation<Void, Never>] = [], waiting: [CheckedContinuation<Void, Never>] = []
  func hold() async {
    wasReached = true
    for waiter in waiting { waiter.resume() }
    waiting = []
    guard !isOpen else { return }
    await withCheckedContinuation { held.append($0) }
  }
  func reached() async {
    guard !wasReached else { return }
    await withCheckedContinuation { waiting.append($0) }
  }
  func open() {
    isOpen = true
    for read in held { read.resume() }
    held = []
  }
}

@Test(.timeLimit(.minutes(1))) func aNameIsAnsweredWhileACompanionIsStillBeingRead() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let files = CompanionFixture(["cat.png": "png", "cat.json": #"{"prompt": "a tabby"}"#])
  let gate = ReadGate()
  let held = SearchTextSourceContribution(
    id: PromptText.sourceID, order: PromptText.sourceOrder, reads: { PromptText.reads($0, kinds: BuiltInKinds.catalog) },
    stamp: { $0.groupStamp }, cost: { PromptText.hostCost($0) },
    read: { file, access in
      await gate.hold()
      return PromptText.host(await PromptText.hostCompanionText(of: file) { try await access.companionBytes($0, of: file) })
    })
  let index = companionIndex(files, directory, sources: [held])
  await index.prepare(deferred: false)
  await gate.reached()
  let answer = try #require(await index.results("cat", visits: [], since: nil))
  #expect(answer.1.map(\.id).contains("/cat.png"))
  #expect(answer.2?.hasPrefix("Indexing") == true, "the companion was still being read")
  await gate.open()
  #expect(await indexed(index, "tabby").map(\.id) == ["/cat.png"])
  // An image's text is not a document: the status line counts documents as it did before images were read.
  #expect(await index.results("tabby", visits: [], since: nil)?.2 == nil)
  await index.stop()
}

@Test(.timeLimit(.minutes(1))) func bareScreenshotsTakeNoneOfPromptSearchsBudgetAndLeaveTheStatusLineAsItWas() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  // 3,000 newer PNGs with no companions, and one older image with a prompt.
  var names = ["old.jpg": "jpeg", "old.json": #"{"prompt": "a vermilion kite"}"#, "notes.md": "notes"]
  var modified: [String: UInt32] = ["old.jpg": 1, "old.json": 1, "notes.md": 1]
  for number in 0..<3_000 {
    names["shot-\(number).png"] = "png"
    modified["shot-\(number).png"] = 10
  }
  let files = CompanionFixture(names, modified: modified)
  let index = companionIndex(files, directory, sources: [documentSource, promptSource])
  await index.prepare(deferred: false)
  let answer = try #require(await index.results("vermilion", visits: [], since: nil, waitForIndex: true))
  #expect(answer.1.map(\.id) == ["/old.jpg"])
  // No notice: no source reached its limit, and the status line reads as it did with documents alone.
  #expect(answer.2 == nil)
  // A bare PNG on a host is never asked about, so none is read.
  #expect(await files.reads.sorted() == ["/notes.md", "/old.json"])
  await index.stop()
}

/// Each source reads within the budget its plugin declares, and says so when the budget left files unread: the notice
/// names the plugin by its title, and documents keep their own line.
@Test(.timeLimit(.minutes(1))) func aSourceReadsWithinItsDeclaredBudgetAndItsNoticeNamesItsPlugin() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let files = CompanionFixture([
    "new.png": "png", "new.json": #"{"prompt": "a saffron lantern"}"#,
    "old.png": "png", "old.json": #"{"prompt": "a saffron kite"}"#, "notes.md": "saffron notes",
  ], modified: ["new.png": 3, "new.json": 3, "old.png": 1, "old.json": 1, "notes.md": 1])
  let index = companionIndex(files, directory, sources: [documentSource, promptSource], budgets: [promptBudget(files: 1)])
  await index.prepare(deferred: false)
  let answer = try #require(await index.results("saffron", visits: [], since: nil, waitForIndex: true))
  // The newest image within the budget of one, and the document, which Prompt Search's budget does not touch.
  #expect(Set(answer.1.map(\.id)) == ["/new.png", "/notes.md"])
  #expect(answer.2 == "Prompt Search limit reached · 1 images")
  #expect(await files.reads.sorted() == ["/new.json", "/notes.md"])
  await index.stop()

  // A source whose plugin declares no budget reads nothing on a host.
  let unbudgeted = CompanionFixture(["cat.png": "png", "cat.json": #"{"prompt": "a tabby"}"#])
  let other = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: other) }
  let none = companionIndex(unbudgeted, other, sources: [documentSource, promptSource], budgets: [])
  await none.prepare(deferred: false)
  #expect(await indexed(none, "tabby").isEmpty)
  #expect(await unbudgeted.reads.isEmpty)
  await none.stop()
}

/// Under Data Saver a host's search reads share one ceiling, what File Search read at build 44 (2,000 files, 32 MiB),
/// with documents first: a place of 2,000 documents reads them all, as it did then, and no companion.
@Test(.timeLimit(.minutes(1))) func underDataSaverEverySourceSharesOneCeilingAndDocumentsComeFirst() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  var names = ["cat.png": "png", "cat.json": #"{"prompt": "a tabby"}"#]
  var modified: [String: UInt32] = ["cat.png": 9, "cat.json": 9]
  for number in 0..<SearchReadPlan.dataSaverFiles {
    names["note-\(number).md"] = "note \(number)"
    modified["note-\(number).md"] = 1
  }
  let files = CompanionFixture(names, modified: modified)
  let index = companionIndex(files, directory, sources: [documentSource, promptSource], saving: true)
  await index.prepare(deferred: true)
  let answer = try #require(await index.results("note 1999", visits: [], since: nil, waitForIndex: true))
  #expect(answer.1.map(\.id) == ["/note-1999.md"])
  #expect(await indexed(index, "tabby").isEmpty, "the ceiling is spent on documents")
  #expect(await files.reads.count == SearchReadPlan.dataSaverFiles)
  #expect(await !files.reads.contains("/cat.json"))
  #expect(answer.2 == "Prompt Search limit reached · 0 images")
  await index.stop()

  // Without Data Saver each source has its own budget, and the companion is read too.
  let other = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: other) }
  let spending = companionIndex(files, other, sources: [documentSource, promptSource])
  await spending.prepare(deferred: false)
  #expect(await indexed(spending, "tabby").map(\.id) == ["/cat.png"])
  await spending.stop()
}

/// A `.txt` that is both a document and an image's companion is read once in a pass and counted once: the image's
/// read costs nothing more, so a Prompt Search budget of no bytes still finds it.
@Test(.timeLimit(.minutes(1))) func aFileTwoSourcesReadIsReadOnceAndCountedOnce() async throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: directory) }
  let files = CompanionFixture(["dog.png": "png", "dog.txt": "a spaniel in the rain"])
  let index = companionIndex(files, directory, sources: [documentSource, promptSource],
                             budgets: [promptBudget(bytes: 0)])
  await index.prepare(deferred: false)
  let answer = try #require(await index.results("spaniel", visits: [], since: nil, waitForIndex: true))
  #expect(Set(answer.1.map(\.id)) == ["/dog.png", "/dog.txt"])
  #expect(answer.2 == nil)
  #expect(await files.reads == ["/dog.txt"])
  await index.stop()
}

/// File Search's own source, document text, is in the index's sources from the moment File Search offers its search,
/// before the realm's collection of sources has taken it in: the first search finds a document by its text.
@Test(.timeLimit(.minutes(1))) @MainActor func theDocumentSourceIsInPlaceBeforeFileSearchFirstRuns() async throws {
  let note = DemoHost.folder + "/notes/quayside.md"
  let (core, profile, directory) = try await demoCore(
    plugins: MobileComposition.plugins, extra: [note: Data("# Ledger\n\nA quayside ledger of herons.\n".utf8)])
  defer { try? FileManager.default.removeItem(at: directory) }
  let index = try await whenServed(core.runtime, FileSearch.self, realm: profile.realm)
  #expect(await index.sourceIDs.contains(IndexedBody.source), "document text is among the first sources")
  #expect(await indexed(index, "quayside ledger").map(\.id) == [note])
  await core.runtime.shutdown()
}

/// With File Search off for a host and Prompt Search on, Prompt Search's node still runs there and gives its source,
/// which nothing reads: what the Plugins screen says of it.
@Test(.timeLimit(.minutes(1))) @MainActor func thePluginsScreenOnPromptSearchsSourceWhileFileSearchIsOff() async throws {
  let (core, profile, directory) = try await demoCore(plugins: MobileComposition.plugins, extra: [:])
  defer { try? FileManager.default.removeItem(at: directory) }
  try core.profiles.update { $0.set(fileSearchPlugin, for: profile.id, enabled: false) }
  await core.runtime.settled()
  #expect(core.runtime.service(FileSearch.self, realm: profile.realm) == nil, "File Search is off for the host")
  let report = core.composer.report(of: PreviewPlugins.promptSearch)
  // Its row reads as running, with every effect it declares counted as in effect: the screen does not say that no
  // search reads its source here.
  let row = core.composer.rows(hostRealms: nil, realmTitle: { $0 }).flatMap(\.rows).first { $0.plugin.id == PreviewPlugins.promptSearch.id }
  #expect(row?.status?.kind == .running)
  #expect(report.failing.isEmpty && report.notWorking == nil && report.stillInEffect == nil)
  #expect(report.inEffect.map(\.text) == [
    "Finds images by their prompts", "Reads the text of up to 2,000 images per host for search (16 MB in all)",
    "Finds opened images with prompt: in Go to",
  ])
  // Its map, the one place that tells: the source it gives in the host's realm has no reader.
  let source = report.offers.first { $0.provider == profile.realm + "/prompt-search" && $0.service == "SearchTextSources" }
  #expect(source?.readers == 0)
  await core.runtime.shutdown()
}
