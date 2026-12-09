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

    func check(_ queries: [(String, String)], limit: Duration) async {
      var samples: [Duration] = []
      for (query, expectedPath) in queries {
        let start = ContinuousClock.now
        let result = await index.results(query, visits: [], since: nil)
        samples.append(start.duration(to: .now))
        XCTAssertEqual(result?.1.first?.id, expectedPath, query)
      }
      let median = samples.sorted()[samples.count / 2]
      print("Mobile File Search target \(limit), samples \(samples), median \(median)")
      XCTAssertLessThan(median, limit, "Search samples: \(samples)")
    }

    await check((19995...19999).map { ("item\($0)", "/item\($0).bin") }, limit: .milliseconds(100))
    await check((0..<5).map { ("bodyneedle\($0)", "/item0.txt") }, limit: .milliseconds(300))
    await index.stop()
  }

  /// While the first index reads and folds 2 MiB documents, a name query is answered as fast as with an index built:
  /// the folding runs in the tasks that read, not on the index that answers.
  func testFileSearchAnswersQuicklyWhileTheFirstIndexReadsText() async throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let index = NameIndex(files: FirstIndexFixture(), directory: directory, profile: Profile(host: "test.invalid", account: "reader"),
                          fingerprint: "pin", home: "/", pins: [])
    await index.prepare(deferred: false)
    // The names come first, from one listing. The walk runs at background priority, so on a busy Mac it may wait.
    let deadline = ContinuousClock.now + .seconds(60)
    while await index.results("doc0", visits: [], since: nil)?.1.isEmpty != false {
      guard ContinuousClock.now < deadline else { return XCTFail("the names were never listed") }
      try await Task.sleep(for: .milliseconds(5))
    }
    // Then a query every few milliseconds until the text is indexed.
    var samples: [Duration] = [], query = 0
    while ContinuousClock.now < deadline + .seconds(60) {
      let start = ContinuousClock.now
      let result = await index.results("doc\(query % 16)", visits: [], since: nil)
      let took = start.duration(to: .now)
      XCTAssertEqual(result?.1.first?.id, "/doc\(query % 16).txt")
      guard result?.2?.hasPrefix("Indexing") == true else { break }
      samples.append(took)
      query += 1
      try await Task.sleep(for: .milliseconds(3))
    }
    let sorted = samples.sorted()
    print("Mobile File Search during the first index: \(samples.count) queries, median \(sorted[sorted.count / 2]), slowest \(sorted.last!)")
    XCTAssertGreaterThanOrEqual(samples.count, 6, "queries ran while the text was being indexed")
    XCTAssertLessThan(sorted[sorted.count * 9 / 10], .milliseconds(50), "Search samples: \(sorted)")
    await index.stop()
  }
}

/// Sixteen 2 MiB documents of accented text, which fill the 32 MiB text budget and take real work to fold.
private struct FirstIndexFixture: RemoteFiles {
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
    (0..<16).map { FileRow(name: "doc\($0).txt", stamp: .init(size: UInt64(Self.text.count), modified: 1, directory: false)) }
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
