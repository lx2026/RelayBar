import RemoteHostContracts
import Composition
import Foundation
import SwiftData
import XCTest
import ReaderCore
@testable import ReaderKit

/// A file for the search engine's own tests: nothing is on disk.
func searchItem(_ path: String, rootID: UUID, modified: Double = 1_800_000_000, size: Int64 = 10,
                format: PhotoFormat? = nil) -> PhotoItem {
  let name = (path as NSString).lastPathComponent
  let folder = (path as NSString).deletingLastPathComponent
  return PhotoItem(id: FavoriteRecord.makeKey(rootID: rootID, relativePath: path), rootID: rootID,
                   url: URL(fileURLWithPath: "/fixture/" + path), relativePath: path, folderRelativePath: folder,
                   name: name, format: format ?? .browsing(pathExtension: (name as NSString).pathExtension),
                   fileSize: size, createdAt: nil, modifiedAt: Date(timeIntervalSince1970: modified), fileIdentifier: nil)
}

/// A text source whose texts the test sets, given to the engine as a `SearchTextSourceContribution`. While
/// `holding`, each read waits, as a slow disk would, until it is let go or cancelled; reads are counted.
@MainActor final class FakeTextSource {
  var texts: [String: String] = [:]
  var incomplete: Set<String> = []
  var holding = false
  private(set) var reads: [String] = []
  private(set) var running = 0
  private(set) var mostAtOnce = 0
  private(set) var cancelled = 0
  let id: String
  private let predicate: @Sendable (SearchFile) -> Bool
  init(id: String = "fake", reads predicate: @escaping @Sendable (SearchFile) -> Bool = { _ in true }) {
    self.id = id; self.predicate = predicate
  }
  var contribution: SearchTextSourceContribution {
    SearchTextSourceContribution(id: id, order: 0, reads: predicate, stamp: { $0.file.stamp },
                                 read: { [self] file, _ in try await self.read(file.file.name) })
  }
  private func read(_ name: String) async throws -> SearchTextResult? {
    reads.append(name)
    running += 1; mostAtOnce = max(mostAtOnce, running)
    defer { running -= 1 }
    while holding, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(2)) }
    if Task.isCancelled { cancelled += 1; throw CancellationError() }
    return texts[name].map { SearchTextResult(text: $0, isComplete: !incomplete.contains(name)) }
  }
}

/// An engine and its provider over a list of files the test can change.
@MainActor final class SearchHarness {
  let search = LibrarySearch()
  let cache = SearchTextCache()
  var files: [PhotoItem]
  var sources: [FakeTextSource]
  let rootID: UUID
  // Weak, not unowned: the engine's last read or state change can come after a test has let go of its harness.
  lazy var provider = FileListSearch(cache: cache, files: { [weak self] in self.map { .init(lists: [$0.files], rootID: $0.rootID) } ?? .init(lists: []) },
                                     sources: { [weak self] in SearchSources(entries: self?.sources.map(\.contribution) ?? []) })
  /// Every state the views were given, with the time it arrived.
  private(set) var published: [(state: LibrarySearchStatus, at: ContinuousClock.Instant)] = []
  init(files: [PhotoItem], rootID: UUID, sources: [FakeTextSource] = []) {
    self.files = files; self.rootID = rootID; self.sources = sources
    // The tests that are about the wait set it back to 200 ms.
    search.wait = .milliseconds(1)
    search.onChange = { [weak self] in
      guard let self else { return }
      published.append((search.state, .now))
    }
  }
  func type(_ query: String) { search.setQuery(query, provider: provider) }
  func run(_ query: String) async {
    type(query)
    await search.settled()
  }
  var names: [String] { (search.state.progress.nameHits + search.state.progress.textHits).map(\.photo.name) }
}

/// A local library made on disk for the store's search tests: `files` maps a path within it to its contents, with
/// modification times one minute apart in the order given, the last newest.
@MainActor
func makeSearchLibrary(_ test: XCTestCase, _ files: KeyValuePairs<String, String>) throws -> URL {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderSearch-\(UUID())")
  try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
  test.addTeardownBlock { try? FileManager.default.removeItem(at: root) }
  for (index, (path, contents)) in files.enumerated() {
    let url = root.appendingPathComponent(path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(contents.utf8).write(to: url)
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_800_000_000 + Double(index) * 60)],
                                          ofItemAtPath: url.path)
  }
  return root
}

/// A store with `root` open, its top level listed, in the mode and with Subfolders as given.
@MainActor
func openSearchStore(_ test: XCTestCase, _ root: URL, subfolders: Bool = false, mode: ReaderViewMode = .inspect,
                     composition: ReaderComposition? = nil, scanner: LibraryStore.Scanner? = nil) async throws -> (LibraryStore, ModelContainer) {
  let suite = "ReaderSearch.\(UUID())"
  let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
  test.addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
  let catalog = try ModelContainer(for: ReaderCatalogStore.schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
  let store = LibraryStore(defaults: defaults, scanner: scanner, previews: (composition ?? ReaderComposition()).startingWith(subfolders: subfolders))
  await store.start(modelContext: catalog.mainContext)
  await store.openRoot(root)
  try await waitUntil { store.localFolders?.results[""] != nil && !store.isReadingFolder }
  if store.viewMode != mode { store.setViewMode(mode) }
  test.addTeardownBlock {
    await store.shutdown()
    withExtendedLifetime(catalog) {}
  }
  return (store, catalog)
}

/// Types a query and waits until its search, and the library scan it needs, have finished.
@MainActor
func searchAndSettle(_ store: LibraryStore, _ query: String) async throws {
  store.searchState.setSearchQuery(query)
  try await settleSearch(store)
}

@MainActor
func settleSearch(_ store: LibraryStore) async throws {
  try await waitUntil(seconds: 10) {
    store.searchState.search.state.phase == .finished && !store.scans.libraryScan.isScanning && !store.scans.isScanningSubfolders
  }
  await store.searchState.search.settled()
}

/// Polls `condition` until it holds or `seconds` pass; on time-out it fails the test with `message` and throws.
/// Every wait in this target goes through here. The limit only catches a hang: one below 30 seconds is raised to 30,
/// as a busy machine can take longer than a caller's guess.
func waitUntil(
  seconds: Double = 30, every interval: Duration = .milliseconds(5),
  failing message: @autoclosure () -> String = "Timed out waiting for the search",
  isolation: isolated (any Actor)? = #isolation, file: StaticString = #filePath, line: UInt = #line,
  _ condition: () async throws -> Bool
) async throws {
  let deadline = ContinuousClock.now + .milliseconds(Int(max(seconds, 30) * 1_000))
  while try await !condition() {
    guard ContinuousClock.now < deadline else { XCTFail(message(), file: file, line: line); throw HostError("Timed out") }
    try await Task.sleep(for: interval)
  }
}

/// The same wait for a condition that does not suspend. It runs in the caller's isolation, so a condition handed on by
/// a wrapper (a plain `() -> Bool` value, not a closure written at the call) still runs on the main actor when the
/// caller is on it. Turned into the suspending form above, such a value ran on a background thread, and a condition
/// that drew a view there (`cacheDisplay`) hung the run.
func waitUntil(
  seconds: Double = 30, every interval: Duration = .milliseconds(5),
  failing message: @autoclosure () -> String = "Timed out waiting for the search",
  isolation: isolated (any Actor)? = #isolation, file: StaticString = #filePath, line: UInt = #line,
  _ condition: () throws -> Bool
) async throws {
  let deadline = ContinuousClock.now + .milliseconds(Int(max(seconds, 30) * 1_000))
  while try !condition() {
    guard ContinuousClock.now < deadline else { XCTFail(message(), file: file, line: line); throw HostError("Timed out") }
    try await Task.sleep(for: interval)
  }
}

/// The longest gap between turns of a 5 ms loop on the main actor: how long the main thread was held.
@MainActor final class StallMeter {
  private(set) var longest = Duration.zero
  private(set) var ticks = 0
  private var task: Task<Void, Never>?
  private(set) var stages = ""
  private(set) var longestFlush = Duration.zero
  func start(trace: Bool = false) {
    var spans: [(String, ContinuousClock.Instant, ContinuousClock.Instant)] = []
    if trace {
      ReaderStage.observer = { [weak self] name, begin, end in
        spans.append((name, begin, end))
        if name == "baselineFlush", let self { longestFlush = max(longestFlush, begin.duration(to: end)) }
      }
    }
    task = Task { @MainActor [weak self] in
      var last = ContinuousClock.now
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(5))
        let now = ContinuousClock.now
        if let self {
          self.ticks += 1
        }
        if let self, last.duration(to: now) > longest {
          longest = last.duration(to: now)
          if trace {
            var totals: [String: Duration] = [:]
            for (stage, begin, end) in spans where end > last {
              totals[stage, default: .zero] += max(last, begin).duration(to: end)
            }
            var covered = Duration.zero, until = last
            for (_, begin, end) in spans.sorted(by: { $0.1 < $1.1 }) where end > until {
              covered += max(begin, until).duration(to: end)
              until = end
            }
            totals["outside"] = longest - covered
            stages = totals.keys.sorted().map {
              String(format: "%@=%.1f", $0, totals[$0]! / .milliseconds(1))
            }.joined(separator: ",")
          }
        }
        spans.removeAll(keepingCapacity: true)
        last = now
      }
    }
  }
  func stop() async { task?.cancel(); await task?.value; ReaderStage.observer = nil }
}

extension ReaderComposition {
  /// This composition, not yet started, with its preferences loaded and Subfolders on or off; a document already
  /// saved at its preferences URL is read as it is.
  func startingWith(subfolders: Bool) -> ReaderComposition {
    var document = ReaderPreferenceDocument()
    document.display.localIncludesSubfolders = subfolders
    try? preferences.store.load { document }
    return self
  }
}

/// One text source of a place, read the way library search reads it: through a `LibrarySearchAccess` that admits the
/// files and, on this Mac, lends the library's folder for the read.
@MainActor final class SearchSourceProbe {
  let source: SearchTextSourceContribution
  /// The full id of the feature that gave the source: its own instance in its own world.
  let contributor: String
  private let runtime: FeatureRuntime
  private let realm: String?
  private let place: ReaderSearchPlace?
  init(_ runtime: FeatureRuntime, realm: String? = nil, _ id: String) throws {
    self.runtime = runtime; self.realm = realm
    let given = try XCTUnwrap(runtime.contributions(ReaderKeys.SearchTextSources.self, realm: realm).all.first { $0.id == id })
    source = given.value; contributor = given.contributor
    place = runtime.service(ReaderServices.Search.self, realm: realm)
  }
  /// Whether the place still has this source: it leaves when its feature is withdrawn.
  var isGiven: Bool {
    runtime.contributions(ReaderKeys.SearchTextSources.self, realm: realm).all.contains { $0.id == source.id }
  }
  /// Whether the feature that gave the source is still active: false from the moment it begins to unload, while a
  /// read it owns may still be running.
  var isActive: Bool { runtime.status(contributor)?.isActive == true }
  func read(_ photo: PhotoItem, afterOpening: (@Sendable () throws -> Void)? = nil) async throws -> SearchTextResult? {
    let (access, release) = try open([photo], afterOpening: afterOpening)
    defer { release() }
    return try await source.read(photo.searchFile, access)
  }
  func readBatch(_ photos: [PhotoItem]) async throws -> [SearchTextResult?] {
    let (access, release) = try open(photos)
    defer { release() }
    let batch = try XCTUnwrap(source.batch?(access))
    let values = try await batch(photos.map(\.searchFile))
    lastScratchRegionCount = access.scratchRegionCount
    return values
  }
  /// How many scratch regions the last batch's access mapped.
  private(set) var lastScratchRegionCount = 0
  /// One access for `photos`, with their folder lent, for as long as `body` runs.
  func withAccess<T>(_ photos: [PhotoItem], _ body: (LibrarySearchAccess) async throws -> T) async throws -> T {
    let (access, release) = try open(photos)
    defer { release() }
    return try await body(access)
  }
  private func open(_ photos: [PhotoItem], afterOpening: (@Sendable () throws -> Void)? = nil) throws
    -> (LibrarySearchAccess, () -> Void) {
    let current = place?.current
    let access = LibrarySearchAccess(remote: current?.remote, afterOpening: afterOpening)
    access.admit(photos)
    guard let first = photos.first, first.remote == nil, let lend = current?.lend else { return (access, {}) }
    let folder = try lend(first.rootID)
    access.lent(first.rootID, path: folder.path)
    return (access, { folder.lease.release(); access.returned(first.rootID) })
  }
}
