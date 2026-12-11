import RemoteHostContracts
import CompositionFixtures
import PreviewSupport
import XCTest
import os
import ReaderCore
@testable import ReaderKit

/// The search engine on its own: matching, order, the wait, superseding, text reading and its cache, how often
/// results reach the views, and the main actor's share of the work.
@MainActor
final class LibrarySearchEngineTests: XCTestCase {
  private let rootID = UUID()

  func testTheSharedRuleCasesFindTheSameFilesInTheSameOrderAsTheMobileApp() async {
    for sample in SearchRuleFixture.allCases {
      // Equal times, so only the shared rank orders them.
      let harness = SearchHarness(files: sample.candidates.map { searchItem($0, rootID: rootID) }, rootID: rootID)
      await harness.run(sample.query)
      XCTAssertEqual(harness.search.state.progress.nameHits.map(\.photo.relativePath), sample.expected, sample.rawValue)
    }
  }

  func testQuickOpenFixtures() throws {
    for sample in QuickOpenFixture.cases {
      let query = try XCTUnwrap(SearchMatching.Query(sample.query))
      XCTAssertEqual(SearchMatching.quickRank(query, name: (sample.path as NSString).lastPathComponent, path: sample.path), sample.rank)
      XCTAssertEqual(SearchMatching.emphasis(query, in: sample.path), sample.marks)
    }
  }

  func testNameMatchesComeInRankOrderNewestFirstThenTextMatchesNewestFirst() async throws {
    let files = [
      searchItem("notes/old harbor.md", rootID: rootID, modified: 100),
      searchItem("harbor.md", rootID: rootID, modified: 50),
      searchItem("harbor-new.md", rootID: rootID, modified: 300),
      searchItem("the harbor.md", rootID: rootID, modified: 200),
      searchItem("harbor/zz.txt", rootID: rootID, modified: 400),
      searchItem("plain.md", rootID: rootID, modified: 10),
      searchItem("later.md", rootID: rootID, modified: 20),
      searchItem("page.html", rootID: rootID, modified: 30),
      searchItem("seaharbor.md", rootID: rootID, modified: 500),
    ]
    let source = FakeTextSource(reads: { ReaderDocumentText.reads($0) })
    source.texts = ["plain.md": "# Plain\n\nNothing here.\nThe harbor at dusk.", "later.md": "harbor", "page.html": "harbor"]
    let harness = SearchHarness(files: files, rootID: rootID, sources: [source])
    await harness.run("HARBOR")
    // Name prefix (newest first), word prefix, contained, path; then text matches newest first. HTML text is never read.
    XCTAssertEqual(harness.names, ["harbor-new.md", "harbor.md", "the harbor.md", "old harbor.md", "seaharbor.md", "zz.txt",
                                   "later.md", "plain.md"])
    XCTAssertFalse(source.reads.contains("page.html"))
    let text = try XCTUnwrap(harness.search.state.progress.textHits.last)
    XCTAssertEqual(text.match, .text(snippet: "The harbor at dusk.", line: 4))
    XCTAssertTrue(harness.search.state.progress.isComplete)
    XCTAssertEqual(harness.search.state.progress.covered, files.count)
  }

  func testEveryWordCanComeFromTheNamePathAndTextTogether() async throws {
    let files = [searchItem("ports/lighthouse.md", rootID: rootID), searchItem("ports/harbor.md", rootID: rootID)]
    let source = FakeTextSource()
    source.texts = ["lighthouse.md": "A keeper\nwatches the café", "harbor.md": "nothing"]
    let harness = SearchHarness(files: files, rootID: rootID, sources: [source])
    await harness.run("ports lighthouse CAFE")
    let hit = try XCTUnwrap(harness.search.state.progress.textHits.first)
    XCTAssertEqual(harness.names, ["lighthouse.md"])
    XCTAssertEqual(hit.match, .text(snippet: "watches the café", line: 2), "The snippet is the first line holding a word the name lacks")
    XCTAssertEqual(source.reads.sorted(), ["harbor.md", "lighthouse.md"])
  }

  func testTheSearchStartsTwoHundredMillisecondsAfterTheLastChangeAndANewerQuerySupersedesAnOlderOne() async throws {
    let harness = SearchHarness(files: [searchItem("alpha.md", rootID: rootID), searchItem("bravo.md", rootID: rootID)], rootID: rootID)
    XCTAssertEqual(LibrarySearch().wait, .milliseconds(200))
    XCTAssertEqual(LibrarySearch().interval, .milliseconds(150))
    harness.search.wait = .milliseconds(200)
    struct WaitState { var requested: [Duration] = []; var cancelled = 0; var release = false }
    let waits = OSAllocatedUnfairLock(initialState: WaitState())
    harness.search.sleep = { duration in
      waits.withLock { $0.requested.append(duration) }
      do {
        while !waits.withLock({ $0.release }) { try await Task.sleep(for: .milliseconds(2)) }
      } catch {
        waits.withLock { $0.cancelled += 1 }
        throw error
      }
    }
    harness.type("al")
    XCTAssertEqual(harness.search.state.phase, .waiting)
    try await waitUntil { waits.withLock { $0.requested.count } == 1 }
    harness.type("bra")
    XCTAssertEqual(harness.search.state.phase, .waiting)
    try await waitUntil { waits.withLock { $0.requested.count == 2 && $0.cancelled == 1 } }
    XCTAssertEqual(waits.withLock { $0.requested }, [.milliseconds(200), .milliseconds(200)])
    waits.withLock { $0.release = true }
    await harness.search.settled()
    let started = try XCTUnwrap(harness.published.first { $0.state.phase == .searching })
    XCTAssertEqual(started.state.query, "bra")
    XCTAssertEqual(harness.names, ["bravo.md"])
    XCTAssertFalse(harness.published.contains { $0.state.query == "al" && $0.state.progress.count > 0 },
                   "The superseded query never produced a result")
    harness.type("")
    XCTAssertEqual(harness.search.state, LibrarySearchStatus(), "An empty query ends the search at once")
  }

  func testAtMostSixFilesAreReadAtOnceAndASupersededQueryCancelsItsReads() async throws {
    let files = (1...20).map { searchItem("note-\($0).md", rootID: rootID, modified: Double($0)) }
    let source = FakeTextSource()
    source.holding = true
    for file in files { source.texts[file.name] = "marker" }
    let harness = SearchHarness(files: files, rootID: rootID, sources: [source])
    harness.type("marker")
    try await waitUntil { source.running == 6 }
    try await Task.sleep(for: .milliseconds(50))
    // The six reads start together, so the order they reach the source is not fixed; which six they are is.
    XCTAssertEqual(Set(source.reads), Set((15...20).map { "note-\($0).md" }), "The newest files are read first, six at a time")
    harness.type("other")
    try await waitUntil { source.cancelled == 6 }
    XCTAssertFalse(harness.published.contains { $0.state.query == "marker" && $0.state.progress.count > 0 },
                   "The superseded query's reads were cancelled before any result")
    source.holding = false
    await harness.search.settled()
    XCTAssertEqual(source.cancelled, 6)
    XCTAssertEqual(source.mostAtOnce, 6)
    XCTAssertTrue(harness.search.state.progress.textHits.isEmpty)
    XCTAssertEqual(harness.search.state.query, "other")
  }

  func testEquivalentQueryEditDuringReadsReturnsEveryMatch() async throws {
    let files = (1...8).map { searchItem("note-\($0).md", rootID: rootID) }
    let source = FakeTextSource()
    source.holding = true
    for file in files { source.texts[file.name] = "marker" }
    let harness = SearchHarness(files: files, rootID: rootID, sources: [source])
    harness.type("marker")
    try await waitUntil { source.running == FileListSearch.concurrentReads }

    harness.type("MARKER ")
    source.holding = false
    await harness.search.settled()

    XCTAssertEqual(harness.names.sorted(), files.map(\.name).sorted())
    XCTAssertEqual(harness.search.state.progress.covered, files.count)
    XCTAssertTrue(harness.search.state.progress.isComplete)
  }

  func testDocumentReadsFinishBeforePromptReadsStart() async throws {
    let documents = FakeTextSource(id: "documents", reads: { $0.file.name.hasSuffix(".md") })
    let prompts = FakeTextSource(id: "prompts", reads: { $0.file.name.hasSuffix(".png") })
    documents.holding = true
    let inputs = [searchItem("new.png", rootID: rootID, modified: 2), searchItem("old.md", rootID: rootID, modified: 1)]
    let harness = SearchHarness(files: inputs, rootID: rootID, sources: [documents, prompts])
    harness.type("marker")
    try await waitUntil { documents.running == 1 }
    XCTAssertTrue(prompts.reads.isEmpty)
    documents.holding = false
    await harness.search.settled()
    XCTAssertEqual(prompts.reads, ["new.png"])
  }

  func testTextIsCachedPerFileAndReadAgainWhenItsStampChanges() async throws {
    var file = searchItem("note.md", rootID: rootID, modified: 1)
    let source = FakeTextSource()
    source.texts = ["note.md": "alpha"]
    let harness = SearchHarness(files: [file], rootID: rootID, sources: [source])
    await harness.run("alpha")
    let accesses = OSAllocatedUnfairLock(initialState: [Bool]())
    await SearchTextCache.$observeAccess.withValue({ main in accesses.withLock { $0.append(main) } }) {
      await harness.run("alp")
    }
    XCTAssertEqual(accesses.withLock { $0 }, [false], "One off-main lookup for a cached document")
    XCTAssertEqual(source.reads.count, 1, "A second query reads nothing")
    XCTAssertEqual(harness.names, ["note.md"])
    // An edit: the stamp changes and the new text replaces the old entry rather than sitting beside it.
    file = searchItem("note.md", rootID: rootID, modified: 2)
    harness.files = [file]
    source.texts = ["note.md": "bravo"]
    let cost = harness.cache.cost
    await harness.run("bravo")
    XCTAssertEqual(source.reads.count, 2)
    XCTAssertEqual(harness.names, ["note.md"])
    XCTAssertEqual(harness.cache.count, 1)
    XCTAssertEqual(harness.cache.cost, cost, "The edited file's old text was dropped")
    XCTAssertEqual(harness.cache.stamp(of: file.id), file.contentID)
  }

  func testTextThatCouldNotBeReadInFullIsMatchedButReadAgainNextTime() async throws {
    let source = FakeTextSource()
    source.texts = ["flaky.md": "golden harbor"]
    source.incomplete = ["flaky.md"]
    let harness = SearchHarness(files: [searchItem("flaky.md", rootID: rootID)], rootID: rootID, sources: [source])
    await harness.run("golden")
    XCTAssertEqual(harness.names, ["flaky.md"])
    await harness.run("harbor")
    XCTAssertEqual(source.reads.count, 2)
    XCTAssertEqual(harness.cache.count, 0)
  }

  func testTheCacheStaysWithinItsBound() {
    let cache = SearchTextCache()
    cache.limit = 14
    func entry(_ text: String) -> SearchTextCache.Entry {
      let prepared = SearchTextMatch.prepare(text)
      return .init(stamp: "1", source: "fake", text: text, folded: prepared.folded, cost: prepared.cost)
    }
    cache.store("a", entry("0123456"))
    cache.store("b", entry("0123456"))
    XCTAssertEqual(cache.cost, 14)
    XCTAssertNotNil(cache.entry("a", stamp: "1", source: "fake"))
    cache.store("c", entry("0123456"))
    XCTAssertEqual(cache.count, 2)
    XCTAssertNil(cache.stamp(of: "b"), "The least recently used text was evicted")
    XCTAssertLessThanOrEqual(cache.cost, 14)
    cache.store("d", entry(String(repeating: "x", count: 40)))
    XCTAssertNil(cache.entry("d", stamp: "1", source: "fake"), "Text longer than the whole bound is never kept")
    XCTAssertEqual(SearchTextCache().limit, 96 << 20)
    cache.removeAll(from: "fake")
    XCTAssertEqual(cache.cost, 0)
  }

  func testResultsReachTheViewsNoMoreOftenThanEvery150Milliseconds() async throws {
    let files = (1...300).map { searchItem("doc-\($0).md", rootID: rootID, modified: Double($0)) }
    let source = FakeTextSource()
    for file in files { source.texts[file.name] = "needle" }
    let harness = SearchHarness(files: files, rootID: rootID, sources: [source])
    let clock = OSAllocatedUnfairLock(initialState: ContinuousClock.now)
    var publishTimes: [(SearchProgress, ContinuousClock.Instant)] = []
    harness.search.wait = .zero
    harness.search.now = { clock.withLock { $0 } }
    harness.search.throttleSleep = { delay in
      await Task.yield()
      clock.withLock { $0 = $0.advanced(by: delay) }
    }
    let previousOnChange = harness.search.onChange
    harness.search.onChange = { [weak harness] in
      previousOnChange?()
      guard let harness, harness.search.state.progress.count > 0 else { return }
      publishTimes.append((harness.search.state.progress, clock.withLock { $0 }))
    }
    await harness.run("needle")
    XCTAssertEqual(harness.search.state.progress.textHits.count, 300)
    XCTAssertGreaterThan(publishTimes.count, 0)
    for (earlier, later) in zip(publishTimes, publishTimes.dropFirst()) where earlier.0 != later.0 {
      XCTAssertGreaterThanOrEqual(earlier.1.duration(to: later.1), .milliseconds(150))
    }
  }

  func testChangedFilesWidenTheResultWithoutRestartingTheWait() async throws {
    let harness = SearchHarness(files: [searchItem("one-match.md", rootID: rootID)], rootID: rootID)
    // The wait lasts until the test ends it; how many waits began is counted, not timed.
    let wait = OSAllocatedUnfairLock(initialState: (began: 0, ended: false))
    harness.search.sleep = { _ in
      wait.withLock { $0.began += 1 }
      while !wait.withLock({ $0.ended }) { try await Task.sleep(for: .milliseconds(5)) }
    }
    harness.type("match")
    try await waitUntil { wait.withLock { $0.began } == 1 }
    // Files arriving while the search waits neither restart nor delay it.
    harness.files.append(searchItem("two-match.md", rootID: rootID))
    harness.search.filesChanged()
    XCTAssertEqual(harness.search.state.phase, .waiting)
    wait.withLock { $0.ended = true }
    try await waitUntil { harness.search.state.phase == .finished }
    XCTAssertEqual(wait.withLock { $0.began }, 1, "The wait was started again")
    XCTAssertEqual(Set(harness.names), ["one-match.md", "two-match.md"])
    // After it finished, more files widen it at once, without the wait, and keep what it had.
    harness.files.append(searchItem("three-match.md", rootID: rootID))
    harness.files.removeAll { $0.name == "one-match.md" }
    let widened = ContinuousClock.now
    harness.search.filesChanged()
    try await waitUntil { Set(harness.names) == ["two-match.md", "three-match.md"] }
    XCTAssertEqual(wait.withLock { $0.began }, 1, "Widening does not wait")
    XCTAssertFalse(harness.published.contains { $0.state.phase == .waiting && $0.at > widened })
  }

  func testOneHundredThousandNamesNeverHoldTheMainActor() async throws {
    let rootID = rootID
    let files = await Task.detached {
      (0..<100_000).map { searchItem("group-\($0 / 1_000)/set-\($0 % 10)/file-\($0).md", rootID: rootID, modified: Double($0)) }
    }.value
    let harness = SearchHarness(files: files, rootID: rootID)
    let meter = StallMeter()
    meter.start()
    await harness.run("file-9999")
    await harness.run("set-3 group-42")
    await meter.stop()
    let root = try makeSearchLibrary(self, [:])
    let (store, catalog) = try await openSearchStore(self, root)
    defer { withExtendedLifetime(catalog) {} }
    let quickMeter = StallMeter()
    quickMeter.start()
    let quick = try await store.searchState.quickOpenRows("fl9999", files: .init(lists: [files], rootID: rootID))
    await quickMeter.stop()
    XCTAssertEqual(quick.count, 46)
    print("Quick Open 100k main-actor stall", quickMeter.longest)
    let longest = meter.longest
    XCTAssertEqual(harness.search.state.progress.nameHits.count, 100)
    XCTAssertEqual(harness.search.state.progress.total, 100_000)
    XCTAssertGreaterThan(meter.ticks, 0, "The main actor ran other work during the 100,000-name search")
    print("SEARCH-100K longest main-actor stall \(longest)")
    if ProcessInfo.processInfo.environment["RELAYBAR_BENCH"] != nil {
      XCTAssertLessThan(quickMeter.longest, .milliseconds(150))
      XCTAssertLessThan(longest, .milliseconds(150), "The main actor was held for \(longest)")
    }
  }
}
