import Foundation
import XCTest

@testable import MobileCore

/// What choosing the files whose text is read costs on a later pass over 20,000 files with no companions, once the
/// place's files are known: printed for the verification record. Build 44 had no separate step to compare with.
@MainActor final class FileSearchChooseSpeedTests: XCTestCase {
  func testMeasureChoosingOnALaterPass() async {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let source = MobileDocumentText.source { try await $0() }
    let index = NameIndex(files: ChooseFixture(), directory: directory, profile: Profile(host: "test.invalid", account: "reader"),
                          fingerprint: "pin", home: "/", pins: [], sources: [source], kinds: placeKinds(extended: true),
                          budgets: [MobileDocumentText.budget])
    await index.prepare(deferred: false)
    _ = await index.results("", visits: [], since: nil, waitForIndex: true)
    var samples: [Duration] = []
    for _ in 0..<7 {
      // The sources were taken in again: the next query chooses once.
      await index.update(sources: [source])
      let used = chooseProcessorTime()
      _ = await index.results("item1", visits: [], since: nil)
      samples.append(chooseProcessorTime() - used)
    }
    let sorted = samples.sorted()
    print("Mobile File Search pass: a later choice over 20,000 files with a query, processor time median"
      + " \(sorted[sorted.count / 2]), all \(sorted)")
    _ = await index.results("", visits: [], since: nil, waitForIndex: true)
    await index.stop()
  }
}

private func chooseProcessorTime() -> Duration {
  var usage = rusage()
  getrusage(RUSAGE_SELF, &usage)
  func duration(_ time: timeval) -> Duration { .seconds(time.tv_sec) + .microseconds(time.tv_usec) }
  return duration(usage.ru_utime) + duration(usage.ru_stime)
}

private struct ChooseFixture: RemoteFiles {
  func size(_ path: String) -> Int { path.hasSuffix(".txt") ? 16 << 10 : 1 << 10 }
  func home() async throws -> String { "/" }
  func resolve(_ path: String) async throws -> String { path }
  /// A file's stamp as its folder lists it, so a document read is not taken for one changed while it was read.
  func stamp(_ path: String) -> FileStamp {
    let index = Int(path.dropFirst("/item".count).prefix { $0.isNumber }) ?? 0
    return .init(size: UInt64(size(path)), modified: UInt32(1 + index % 97), directory: false)
  }
  func stat(_ path: String) async throws -> FileStamp { stamp(path) }
  func list(_ path: String) async throws -> [FileRow] {
    (0..<20_000).map { index in
      let name = "item" + String(index) + (index < 2_000 ? ".txt" : ".bin")
      return FileRow(name: name, stamp: stamp("/" + name))
    }
  }
  /// Exactly the listed size, so the read is taken as the file listed.
  func read(_ path: String, limit: Int) async throws -> Data {
    Data(String(repeating: "word ", count: size(path) / 5 + 1).utf8.prefix(size(path)))
  }
}
