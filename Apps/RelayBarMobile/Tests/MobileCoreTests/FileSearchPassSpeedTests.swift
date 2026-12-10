import Foundation
import XCTest

@testable import MobileCore

/// What a pass costs over a place of 20,000 files with no companions, printed for the verification record and compared
/// there with the same test run on 8e6d4d5: choosing the files whose text is read (each `prepare` of a built index
/// chooses once), a pass over a loaded place that reads nothing new, and the time to the first name result while the first pass reads documents' text. Nothing is
/// asserted on time: these are measurements, and a loaded Mac moves them.
@MainActor final class FileSearchPassSpeedTests: XCTestCase {
  func testMeasureChoosingOverTwentyThousandFiles() async {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let profile = Profile(host: "test.invalid", account: "reader")
    let built = NameIndex(files: PassFixture(), directory: directory, profile: profile, fingerprint: "pin", home: "/", pins: [])
    await built.prepare(deferred: false)
    _ = await built.results("", visits: [], since: nil, waitForIndex: true)
    await built.stop()
    var samples: [Duration] = []
    for _ in 0..<7 {
      let index = NameIndex(files: PassFixture(), directory: directory, profile: profile, fingerprint: "pin", home: "/", pins: [])
      let used = passProcessorTime()
      await index.prepare(deferred: true)
      samples.append(passProcessorTime() - used)
      await index.stop()
    }
    let sorted = samples.sorted()
    print("Mobile File Search pass: prepare over 20,000 files, processor time median \(sorted[sorted.count / 2]),"
      + " all \(sorted)")
  }

  /// A place loaded from its cache, every document's text already read: the pass lists nothing and reads nothing, so
  /// what it costs is choosing what each source reads, from the files as the place's lists give them.
  func testMeasureAPassThatChoosesAndReadsNothingNew() async {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let profile = Profile(host: "test.invalid", account: "reader")
    let built = NameIndex(files: PassFixture(), directory: directory, profile: profile, fingerprint: "pin", home: "/", pins: [])
    await built.prepare(deferred: false)
    _ = await built.results("", visits: [], since: nil, waitForIndex: true)
    await built.stop()
    var samples: [Duration] = []
    for _ in 0..<7 {
      let index = NameIndex(files: PassFixture(), directory: directory, profile: profile, fingerprint: "pin", home: "/", pins: [])
      await index.prepare(deferred: true)
      let used = passProcessorTime()
      _ = await index.results("", visits: [], since: nil, waitForIndex: true)
      samples.append(passProcessorTime() - used)
      await index.stop()
    }
    let sorted = samples.sorted()
    print("Mobile File Search pass: a pass over 20,000 loaded files that reads nothing new, processor time median"
      + " \(sorted[sorted.count / 2]), all \(sorted)")
  }

  func testMeasureTheFirstNameResultWhileThePassReadsText() async {
    var samples: [Duration] = []
    for _ in 0..<5 {
      let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: directory) }
      let index = NameIndex(files: PassFixture(), directory: directory, profile: Profile(host: "test.invalid", account: "reader"),
                            fingerprint: "pin", home: "/", pins: [])
      let start = ContinuousClock.now
      await index.prepare(deferred: false)
      var answered: Duration?
      while answered == nil {
        let hits = await index.results("item19999", visits: [], since: nil)?.1 ?? []
        if hits.first?.id == "/item19999.bin" { answered = start.duration(to: .now) } else { await Task.yield() }
      }
      samples.append(answered!)
      _ = await index.results("", visits: [], since: nil, waitForIndex: true)
      await index.stop()
    }
    let sorted = samples.sorted()
    print("Mobile File Search pass: first name result while the pass reads text, median \(sorted[sorted.count / 2]),"
      + " all \(sorted)")
  }
}

private func passProcessorTime() -> Duration {
  var usage = rusage()
  getrusage(RUSAGE_SELF, &usage)
  func duration(_ time: timeval) -> Duration { .seconds(time.tv_sec) + .microseconds(time.tv_usec) }
  return duration(usage.ru_utime) + duration(usage.ru_stime)
}

/// 2,000 documents of 16 KiB and 18,000 other files, no companions: 20,000 files, the index's file limit.
private struct PassFixture: RemoteFiles {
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
