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
