import CompositionFixtures
import Foundation
import PDFKit
import ReaderCore
import XCTest
@testable import ReaderKit

/// What library search holds in memory while a query runs, and what a PDF document made from its bytes keeps.
@MainActor
final class SearchMemoryTests: XCTestCase {
  private func library() throws -> URL {
    let root = try makeSearchLibrary(self, ["one.md": "harbour one", "two.md": "harbour two"])
    for (index, text) in ["golden retriever", "silver harbour", "copper kettle", "iron gate", "tin roof"].enumerated() {
      try PNGTextFixture.data(text: text).write(to: root.appendingPathComponent("image-\(index).png"))
    }
    try PDFFixtures.make([PDFFixtures.Page(["First report harbour"])]).write(to: root.appendingPathComponent("a.pdf"))
    try PDFFixtures.make([PDFFixtures.Page(["Second report lighthouse"])]).write(to: root.appendingPathComponent("b.pdf"))
    return root
  }

  /// Build 44 kept one 32 MiB buffer per batch worker for Prompt Search's PNGs and read documents and PDFs into bytes
  /// they owned. A search holds no more now: one batch worker reading five PNGs maps one region, and reading
  /// documents and PDFs maps none.
  func testASearchMapsOneScratchRegionPerWorkerAndOnlyForPNGs() async throws {
    let (store, catalog) = try await openSearchStore(self, try library())
    defer { withExtendedLifetime(catalog) {} }
    let files = store.files(in: "")
    func named(_ suffix: String) -> [PhotoItem] { files.filter { $0.name.hasSuffix(suffix) }.sorted { $0.name < $1.name } }

    let prompts = try SearchSourceProbe(store.previews.runtime, "prompt-search")
    let images = named(".png")
    XCTAssertEqual(images.count, 5)
    let texts = try await prompts.readBatch(images)
    XCTAssertEqual(texts.compactMap { $0?.text }.count, 5)
    XCTAssertTrue(texts[0]?.text.contains("golden retriever") == true)
    XCTAssertEqual(prompts.lastScratchRegionCount, 1, "one worker reads its PNGs through one region")

    let documents = try SearchSourceProbe(store.previews.runtime, "documents")
    let documentTexts = try await documents.readBatch(named(".md")).compactMap { $0?.text }
    XCTAssertEqual(documentTexts, ["harbour one", "harbour two"])
    XCTAssertEqual(documents.lastScratchRegionCount, 0, "documents are read into bytes they own")

    guard mounts("pdf") else { return }
    let pdfs = try SearchSourceProbe(store.previews.runtime, "pdf")
    let pdfTexts = try await pdfs.readBatch(named(".pdf")).map { $0?.text ?? "" }
    XCTAssertTrue(pdfTexts[0].contains("First report"))
    XCTAssertTrue(pdfTexts[1].contains("Second report"))
    XCTAssertEqual(pdfs.lastScratchRegionCount, 0, "PDFs are read into bytes they own")
  }

  /// A PNG larger than a scratch region is mapped from the open, identified file, as build 44 read it with
  /// `mappedIfSafe`, never copied into a heap buffer of its full size; its text is read as before.
  func testAPNGOverThirtyTwoMebibytesIsMappedNotCopied() async throws {
    let root = try makeSearchLibrary(self, ["one.md": "harbour one"])
    var large = PNGTextFixture.data(text: "a whale under the ice")
    large.append(Data(count: (33 << 20) - large.count))
    try large.write(to: root.appendingPathComponent("large.png"))
    let (store, catalog) = try await openSearchStore(self, root)
    defer { withExtendedLifetime(catalog) {} }
    let file = try XCTUnwrap(store.files(in: "").first { $0.name == "large.png" })
    XCTAssertGreaterThan(file.fileSize, Int64(32 << 20))
    let before = LibrarySearchAccess.mappedReads.withLock { $0 }
    let prompts = try SearchSourceProbe(store.previews.runtime, "prompt-search")
    let texts = try await prompts.readBatch([file])
    XCTAssertTrue(texts.first??.text.contains("a whale under the ice") == true)
    XCTAssertEqual(LibrarySearchAccess.mappedReads.withLock { $0 } - before, 1, "mapped from the file")
    XCTAssertEqual(prompts.lastScratchRegionCount, 0, "no scratch region and no copy")
  }

  /// A PNG over 32 MiB on a network share or a removable disk is read into memory of its own, as `mappedIfSafe` read it
  /// at build 44, so a volume that goes away mid-read cannot crash RelayBar; the identity check still runs first.
  func testAPNGOverThirtyTwoMebibytesOnAShareIsReadNotMapped() async throws {
    let root = try makeSearchLibrary(self, ["one.md": "harbour one"])
    var large = PNGTextFixture.data(text: "a whale under the ice")
    large.append(Data(count: (33 << 20) - large.count))
    try large.write(to: root.appendingPathComponent("large.png"))
    let (store, catalog) = try await openSearchStore(self, root)
    defer { withExtendedLifetime(catalog) {} }
    let file = try XCTUnwrap(store.files(in: "").first { $0.name == "large.png" })
    LibrarySearchAccess.volumeAllowsMapping.withLock { $0 = { _ in false } }
    defer { LibrarySearchAccess.volumeAllowsMapping.withLock { $0 = nil } }
    let before = LibrarySearchAccess.mappedReads.withLock { $0 }
    let prompts = try SearchSourceProbe(store.previews.runtime, "prompt-search")
    let texts = try await prompts.readBatch([file])
    XCTAssertTrue(texts.first??.text.contains("a whale under the ice") == true)
    XCTAssertEqual(LibrarySearchAccess.mappedReads.withLock { $0 } - before, 0, "read, not mapped")
    XCTAssertEqual(prompts.lastScratchRegionCount, 0, "and not through a scratch region")
  }

  /// Only a local volume that is not removable is mapped, as `mappedIfSafe` decides.
  func testOnlyALocalFixedVolumeIsMapped() {
    XCTAssertTrue(LibrarySearchAccess.mayMap(volumeFlags: UInt32(MNT_LOCAL)))
    XCTAssertFalse(LibrarySearchAccess.mayMap(volumeFlags: UInt32(MNT_LOCAL | MNT_REMOVABLE)))
    XCTAssertFalse(LibrarySearchAccess.mayMap(volumeFlags: 0), "a network share")
    XCTAssertFalse(LibrarySearchAccess.mayMap(volumeFlags: UInt32(MNT_REMOVABLE)))
  }

  /// A PDF document made from search's bytes owns them: reading other files through a scratch region, again and
  /// again, while the document is alive leaves its text as it was.
  func testAPDFDocumentKeepsItsBytesWhileAScratchRegionIsReused() async throws {
    try XCTSkipUnless(mounts("pdf"), "the PDF plugin is not mounted")
    let (store, catalog) = try await openSearchStore(self, try library())
    defer { withExtendedLifetime(catalog) {} }
    let files = store.files(in: "")
    let first = try XCTUnwrap(files.first { $0.name == "a.pdf" })
    let second = try XCTUnwrap(files.first { $0.name == "b.pdf" })
    let images = files.filter { $0.name.hasSuffix(".png") }
    let probe = try SearchSourceProbe(store.previews.runtime, "pdf")
    try await probe.withAccess([first, second] + images) { access in
      let bytes = try await access.bytes(of: first.searchFile.file, limit: 1 << 20)
      let document = try XCTUnwrap(PDFDocument(data: bytes))
      let before = try XCTUnwrap(document.page(at: 0)?.string)
      XCTAssertTrue(before.contains("First report"))
      for _ in 0..<3 {
        for file in [second] + images {
          let lent = try await access.lentBytes(of: file.searchFile.file, limit: 1 << 20)
          XCTAssertEqual(lent.count, Int(file.fileSize))
        }
      }
      XCTAssertEqual(access.scratchRegionCount, 1, "each lent read reused the one region")
      // A fresh document from the same object, so PDFKit reads the bytes again rather than a cached page.
      let reread = try XCTUnwrap(document.dataRepresentation().flatMap(PDFDocument.init(data:)))
      XCTAssertEqual(reread.page(at: 0)?.string, before)
      XCTAssertEqual(document.page(at: 0)?.string, before)
    }
  }
}

/// A PNG with only a `parameters` text chunk, as an image generator writes its prompt.
private enum PNGTextFixture {
  static func data(text: String) -> Data {
    var data = Data([137, 80, 78, 71, 13, 10, 26, 10])
    var payload = Data("parameters".utf8)
    payload.append(0)
    payload.append(Data(text.utf8))
    chunk("tEXt", payload, to: &data)
    chunk("IEND", Data(), to: &data)
    return data
  }
  private static func chunk(_ type: String, _ payload: Data, to data: inout Data) {
    var length = UInt32(payload.count).bigEndian
    withUnsafeBytes(of: &length) { data.append(contentsOf: $0) }
    data.append(Data(type.utf8))
    data.append(payload)
    data.append(contentsOf: [0, 0, 0, 0])
  }
}
