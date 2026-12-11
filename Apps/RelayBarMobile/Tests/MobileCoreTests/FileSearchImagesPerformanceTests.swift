import Foundation
import PreviewSupport
import ReaderCore
import XCTest

@testable import MobileCore

/// File Search over a place of many images, each with a JSON companion, beside the 2,000 documents that fill the text
/// budget: what a name query and a text query cost while every image's companions are there to read.
@MainActor final class FileSearchImagesPerformanceTests: XCTestCase {
  /// Documents only, as before File Search read Prompt Search's source: the figures to compare with.
  func testFileSearchRespondsInAPlaceOfManyImagesWithDocumentsOnly() async {
    await measure("documents only", sources: [MobileDocumentText.source { try await $0() }])
  }

  /// With Prompt Search's source: each image's companion is read too, by its own budget.
  func testFileSearchRespondsInAPlaceOfManyImagesWithPromptSearch() async {
    await measure("with Prompt Search", sources: [
      MobileDocumentText.source { try await $0() }, PromptText.hostSource(kinds: BuiltInKinds.catalog) { try await $0() },
    ], prompts: true)
  }

  private func measure(_ label: String, sources: [SearchTextSourceContribution], prompts: Bool = false) async {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let index = NameIndex(files: ManyImagesFixture(), directory: directory, profile: Profile(host: "test.invalid", account: "reader"),
                          fingerprint: "pin", home: "/", pins: [], sources: sources, kinds: .all(BuiltInKinds.catalog),
                          budgets: [MobileDocumentText.budget, PromptText.hostBudget])
    await index.prepare(deferred: false)
    let built = ProcessorWork.now()
    _ = await index.results("", visits: [], since: nil, waitForIndex: true)
    print("Mobile File Search images \(label): index built in \((ProcessorWork.now() - built).time) processor time")

    func check(_ kind: String, _ queries: [(String, String)], limit: Duration) async {
      var samples: [ProcessorWork] = []
      for (query, expectedPath) in queries {
        let used = ProcessorWork.now()
        let result = await index.results(query, visits: [], since: nil)
        samples.append(ProcessorWork.now() - used)
        XCTAssertEqual(result?.1.first?.id, expectedPath, query)
      }
      // Held to instructions retired, as `FileSearchPerformanceTests` is, against the same target in milliseconds.
      let median = samples.map(\.instructions).sorted()[samples.count / 2]
      let budget = ProcessorWork.instructions(within: limit)
      let name = label + ", " + kind
      print("Mobile File Search images \(name): target \(limit) (\(budget) instructions), instructions"
        + " \(samples.map(\.instructions)), median \(median), processor time \(samples.map(\.time))")
      // Hardware instruction budgets are opt-in (`RELAYBAR_BENCH=1`) and unavailable on virtual Macs.
      guard ProcessInfo.processInfo.environment["RELAYBAR_BENCH"] != nil, ProcessorWork.counted else { return }
      XCTAssertGreaterThan(median, 0, "instructions are counted")
      XCTAssertLessThan(median, budget, "Instructions per query: \(samples.map(\.instructions))")
    }
    await check("names", (8995...8999).map { ("img\($0)", "/img\($0).png") }, limit: .milliseconds(100))
    await check("document text", (0..<5).map { ("bodyneedle\($0)", "/item0.txt") }, limit: .milliseconds(300))
    if prompts {
      // The 2,000 newest images by path within Prompt Search's own limit, the same limit documents have.
      await check("prompt text", (0..<5).map { ("lighthouse10\($0)", "/img10\($0).png") }, limit: .milliseconds(300))
    }
    await index.stop()
  }
}

/// 9,000 PNGs, each with a JSON companion holding its prompt, and 2,000 documents that fill the 32 MiB text budget, the
/// first holding the text a query looks for: 20,000 files, the index's file limit.
struct ManyImagesFixture: RemoteFiles {
  static let images = 9_000
  static func prompt(_ index: Int) -> String { #"{"prompt": "a lighthouse\#(index) at dusk", "steps": 30}"# }
  func size(_ path: String) -> Int {
    let name = (path as NSString).lastPathComponent
    if name.hasSuffix(".json"), let number = Int(name.dropFirst(3).dropLast(5)) { return Self.prompt(number).utf8.count }
    if name.hasSuffix(".png") { return 1 << 20 }
    let base = (32 << 20) / 2_000
    return name == "item0.txt" ? base + (32 << 20) % 2_000 : base
  }
  func home() async throws -> String { "/" }
  func resolve(_ path: String) async throws -> String { path }
  func stat(_ path: String) async throws -> FileStamp {
    .init(size: UInt64(size(path)), modified: 1, directory: false)
  }
  func list(_ path: String) async throws -> [FileRow] {
    let documents = (0..<2_000).map { "item\($0).txt" }
    let images = (0..<Self.images).flatMap { ["img\($0).png", "img\($0).json"] }
    return (documents + images).map { FileRow(name: $0, stamp: .init(size: UInt64(size("/" + $0)), modified: 1, directory: false)) }
  }
  func read(_ path: String, limit: Int) async throws -> Data {
    let name = (path as NSString).lastPathComponent
    if name.hasSuffix(".json"), let number = Int(name.dropFirst(3).dropLast(5)) { return Data(Self.prompt(number).utf8) }
    if name.hasSuffix(".png") { throw CocoaError(.fileReadUnknown) }
    let word = name == "item0.txt" ? "bodyneedle0 bodyneedle1 bodyneedle2 bodyneedle3 bodyneedle4" : ""
    return Data((word + String(repeating: " ", count: size(path) - word.utf8.count)).utf8)
  }
}
