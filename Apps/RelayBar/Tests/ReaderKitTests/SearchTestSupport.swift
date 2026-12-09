import RemoteHostContracts
import Foundation
import SwiftData
import XCTest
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

/// A text source whose texts the test sets. While `holding`, each read waits, as a slow disk would, until it is let
/// go or cancelled; reads are counted.
@MainActor final class FakeTextSource: LibrarySearchTextSource {
  var texts: [String: String] = [:]
  var incomplete: Set<String> = []
  var holding = false
  private(set) var reads: [String] = []
  private(set) var running = 0
  private(set) var mostAtOnce = 0
  private(set) var cancelled = 0
  var isActive = true
  nonisolated let rule: SearchTextRule
  init(reads predicate: @escaping @Sendable (PhotoItem) -> Bool = { _ in true }) {
    rule = SearchTextRule(source: "fake", reads: predicate, stamp: { $0.contentID })
  }
  func read(_ photo: PhotoItem) async throws -> SearchTextRead? {
    reads.append(photo.name)
    running += 1; mostAtOnce = max(mostAtOnce, running)
    defer { running -= 1 }
    while holding, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(2)) }
    if Task.isCancelled { cancelled += 1; throw CancellationError() }
    return texts[photo.name].map { SearchTextRead(text: $0, isComplete: !incomplete.contains(photo.name)) }
  }
}

/// An engine and its provider over a list of files the test can change.
@MainActor final class SearchHarness {
  let search = LibrarySearch()
  let cache = SearchTextCache()
  var files: [PhotoItem]
  var sources: [any LibrarySearchTextSource]
  let rootID: UUID
  // Weak, not unowned: the engine's last read or state change can come after a test has let go of its harness.
  lazy var provider = FileListSearch(cache: cache, files: { [weak self] in self.map { .init(lists: [$0.files], rootID: $0.rootID) } ?? .init(lists: []) },
                                     sources: { [weak self] in self?.sources ?? [] })
  /// Every state the views were given, with the time it arrived.
  private(set) var published: [(state: LibrarySearchState, at: ContinuousClock.Instant)] = []
  init(files: [PhotoItem], rootID: UUID, sources: [any LibrarySearchTextSource] = []) {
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
  store.setSearchQuery(query)
  try await settleSearch(store)
}

@MainActor
func settleSearch(_ store: LibraryStore) async throws {
  try await waitUntil(seconds: 10) {
    store.search.state.phase == .finished && !store.libraryScan.isScanning && !store.isScanningSubfolders
  }
  await store.search.settled()
}

/// Polls `condition` until it holds or `seconds` pass; on time-out it fails the test with `message` and throws.
/// Every wait in this target goes through here, each caller stating its own limit.
func waitUntil(
  seconds: Double = 5, every interval: Duration = .milliseconds(5),
  failing message: @autoclosure () -> String = "Timed out waiting for the search",
  isolation: isolated (any Actor)? = #isolation, file: StaticString = #filePath, line: UInt = #line,
  _ condition: () async throws -> Bool
) async throws {
  let deadline = ContinuousClock.now + .milliseconds(Int(seconds * 1_000))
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
  seconds: Double = 5, every interval: Duration = .milliseconds(5),
  failing message: @autoclosure () -> String = "Timed out waiting for the search",
  isolation: isolated (any Actor)? = #isolation, file: StaticString = #filePath, line: UInt = #line,
  _ condition: () throws -> Bool
) async throws {
  let deadline = ContinuousClock.now + .milliseconds(Int(seconds * 1_000))
  while try !condition() {
    guard ContinuousClock.now < deadline else { XCTFail(message(), file: file, line: line); throw HostError("Timed out") }
    try await Task.sleep(for: interval)
  }
}

/// The longest gap between turns of a 5 ms loop on the main actor: how long the main thread was held.
@MainActor final class StallMeter {
  private(set) var longest = Duration.zero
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
