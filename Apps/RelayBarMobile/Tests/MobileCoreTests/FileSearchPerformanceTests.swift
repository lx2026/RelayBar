import Foundation
import XCTest

@testable import MobileCore

// SwiftPM runs the XCTest suite separately from the concurrent Swift Testing suite.
@MainActor final class FileSearchPerformanceTests: XCTestCase {
  func testFileSearchRespondsAtTheNameAndDocumentLimits() async {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let index = NameIndex(files: SearchLimitFixture(), directory: directory, profile: Profile(host: "test.invalid", account: "reader"),
                          fingerprint: "pin", home: "/", pins: [])
    await index.prepare(deferred: false)
    _ = await index.results("", visits: [], since: nil, waitForIndex: true)

    // The budget is held to the instructions this process retires on a query: other processes loading the Mac, a
    // slowed processor and sleep do not change them; the index is built, and the XCTest suite runs alone in its
    // process. The target is in milliseconds of processor time on this Mac awake (`ProcessorWork`); processor and
    // wall-clock times are printed for the record.
    func check(_ queries: [(String, String)], limit: Duration) async {
      var samples: [ProcessorWork] = [], elapsed: [Duration] = []
      for (query, expectedPath) in queries {
        let start = ContinuousClock.now, used = ProcessorWork.now()
        let result = await index.results(query, visits: [], since: nil)
        samples.append(ProcessorWork.now() - used)
        elapsed.append(start.duration(to: .now))
        XCTAssertEqual(result?.1.first?.id, expectedPath, query)
      }
      let median = samples.map(\.instructions).sorted()[samples.count / 2]
      let budget = ProcessorWork.instructions(within: limit)
      print("Mobile File Search target \(limit) (\(budget) instructions), instructions \(samples.map(\.instructions)),"
        + " median \(median), processor time \(samples.map(\.time)), wall clock \(elapsed)")
      XCTAssertGreaterThan(median, 0, "instructions are counted")
      XCTAssertLessThan(median, budget, "Instructions per query: \(samples.map(\.instructions))")
    }

    await check((19995...19999).map { ("item\($0)", "/item\($0).bin") }, limit: .milliseconds(100))
    await check((0..<5).map { ("bodyneedle\($0)", "/item0.txt") }, limit: .milliseconds(300))
    await index.stop()
  }

  /// While the first index folds a document's text, a name query is answered: the folding runs in the task that read
  /// the document, not on the index that answers. The fold here blocks its thread until the query has been answered,
  /// so folding on the index would leave the query waiting and the test would fail at its guard.
  func testANameQueryIsAnsweredWhileADocumentIsBeingFolded() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let gate = FoldGate()
    let index = NameIndex(files: FirstIndexFixture(count: 1), directory: directory,
                          profile: Profile(host: "test.invalid", account: "reader"), fingerprint: "pin", home: "/", pins: [],
                          fold: { body in gate.wait(); return body.entry })
    await index.prepare(deferred: false)
    // The walk runs at background priority, so on a busy Mac it may wait; the guard is long and only catches a hang.
    guard await gate.reached(within: .seconds(120)) else {
      gate.open()
      await index.stop()
      return XCTFail("the document was never folded")
    }
    // The query runs on its own; the test waits for its answer or the guard, whichever comes first, and never for the
    // query itself. With the fold on the index, the query is still waiting when the guard passes, and the test fails
    // there rather than hang: the gate opens only after.
    let query = Task { await index.results("doc0", visits: [], since: nil).map { ($0.1.first?.id, $0.2) } ?? (nil, nil) }
    let answer = await FirstOf<(String?, String?)>.answer(query, within: .seconds(120))
    gate.open()
    let (hit, status) = try XCTUnwrap(answer, "the query was not answered while a document was folded")
    XCTAssertEqual(hit, "/doc0.txt")
    XCTAssertEqual(status?.hasPrefix("Indexing"), true, "the text was still being indexed when the query was answered")
    _ = await query.value
    _ = await index.results("doc0", visits: [], since: nil, waitForIndex: true)
    await index.stop()
  }

  /// Measures name queries while the first index reads and folds sixteen 2 MiB documents. The figures are printed
  /// for the verification record; a wall-clock limit is not asserted, since a loaded Mac makes it fail at random.
  func testMeasureNameQueriesWhileTheFirstIndexReadsText() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let index = NameIndex(files: FirstIndexFixture(count: 16), directory: directory, profile: Profile(host: "test.invalid", account: "reader"),
                          fingerprint: "pin", home: "/", pins: [])
    await index.prepare(deferred: false)
    var samples: [Duration] = [], query = 0
    let giveUp = ContinuousClock.now + .seconds(600)
    while ContinuousClock.now < giveUp {
      let start = ContinuousClock.now
      let result = await index.results("doc\(query % 16)", visits: [], since: nil)
      let took = start.duration(to: .now)
      if let first = result?.1.first { XCTAssertEqual(first.id, "/doc\(query % 16).txt") }
      if result?.2?.hasPrefix("Indexing") != true, result?.1.isEmpty == false { break }
      if result?.1.isEmpty == false { samples.append(took) }
      query += 1
      try await Task.sleep(for: .milliseconds(3))
    }
    let sorted = samples.sorted()
    if !sorted.isEmpty {
      print("Mobile File Search during the first index: \(samples.count) queries, median \(sorted[sorted.count / 2]),"
        + " p90 \(sorted[sorted.count * 9 / 10]), slowest \(sorted.last!)")
    }
    await index.stop()
  }
}

/// A fold step that blocks its thread until opened, and says when it has been reached.
private final class FoldGate: @unchecked Sendable {
  private let condition = NSCondition()
  private var isOpen = false
  private var wasReached = false
  func wait() {
    condition.lock()
    wasReached = true
    condition.broadcast()
    while !isOpen { condition.wait() }
    condition.unlock()
  }
  func open() {
    condition.lock()
    isOpen = true
    condition.broadcast()
    condition.unlock()
  }
  /// Waits on a background thread, so no task thread is held while the walk is still to start.
  func reached(within limit: Duration) async -> Bool {
    await withCheckedContinuation { continuation in
      Thread.detachNewThread {
        self.condition.lock()
        let until = Date().addingTimeInterval(Double(limit.components.seconds))
        while !self.wasReached, self.condition.wait(until: until) {}
        let reached = self.wasReached
        self.condition.unlock()
        continuation.resume(returning: reached)
      }
    }
  }
}

/// 2 MiB documents of accented text; sixteen fill the 32 MiB text budget and take real work to fold.
private struct FirstIndexFixture: RemoteFiles {
  let count: Int
  static let size = 2 << 20
  static let text: Data = {
    let unit = "Résumé naïve façade Ærøskøbing "
    var text = String(repeating: unit, count: size / unit.utf8.count + 1)
    while text.utf8.count > size { text.removeLast() }
    return Data(text.utf8)
  }()
  func home() async throws -> String { "/" }
  func resolve(_ path: String) async throws -> String { path }
  func stat(_ path: String) async throws -> FileStamp {
    .init(size: UInt64(Self.text.count), modified: 1, directory: false)
  }
  func list(_ path: String) async throws -> [FileRow] {
    (0..<count).map { FileRow(name: "doc\($0).txt", stamp: .init(size: UInt64(Self.text.count), modified: 1, directory: false)) }
  }
  func read(_ path: String, limit: Int) async throws -> Data { Self.text }
}

private struct SearchLimitFixture: RemoteFiles {
  // 2,000 documents fill the 32 MiB budget, with the remainder in the first file.
  func size(_ path: String) -> Int {
    let base = (32 << 20) / 2_000
    return path.hasSuffix("/item0.txt") ? base + (32 << 20) % 2_000 : base
  }
  func home() async throws -> String { "/" }
  func resolve(_ path: String) async throws -> String { path }
  func stat(_ path: String) async throws -> FileStamp {
    .init(size: UInt64(size(path)), modified: 1, directory: false)
  }
  func list(_ path: String) async throws -> [FileRow] {
    (0..<20_000).map { index in
      let name = "item" + String(index) + (index < 2_000 ? ".txt" : ".bin")
      return FileRow(name: name, stamp: .init(size: UInt64(size("/" + name)), modified: 1, directory: false))
    }
  }
  func read(_ path: String, limit: Int) async throws -> Data {
    let word = path.hasSuffix("/item0.txt") ? "bodyneedle0 bodyneedle1 bodyneedle2 bodyneedle3 bodyneedle4" : ""
    return Data((word + String(repeating: " ", count: size(path) - word.utf8.count)).utf8)
  }
}

/// A task's answer or a guard's end, whichever comes first, without waiting for the other: a query stuck behind work
/// it should not wait for fails at the guard instead of holding the test.
private final class FirstOf<Value: Sendable>: @unchecked Sendable {
  private let lock = NSLock()
  private var outcome: Value??
  private var waiter: CheckedContinuation<Value?, Never>?

  static func answer(_ work: Task<Value, Never>, within limit: Duration) async -> Value? {
    let first = FirstOf()
    let timer = Task { try? await Task.sleep(for: limit); first.finish(nil) }
    Task { first.finish(await work.value) }
    let value = await first.value()
    timer.cancel()
    return value
  }

  private func finish(_ value: Value?) {
    let waiter: CheckedContinuation<Value?, Never>? = lock.withLock {
      guard outcome == nil else { return nil }
      outcome = .some(value)
      defer { self.waiter = nil }
      return self.waiter
    }
    waiter?.resume(returning: value)
  }

  private func value() async -> Value? {
    await withCheckedContinuation { continuation in
      let ready: Value?? = lock.withLock {
        if let outcome { return outcome }
        waiter = continuation
        return nil
      }
      if let ready { continuation.resume(returning: ready) }
    }
  }
}
