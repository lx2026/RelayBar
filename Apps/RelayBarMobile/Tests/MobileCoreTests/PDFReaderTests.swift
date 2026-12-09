import Composition
import CompositionFixtures
import DocumentReview
import Foundation
import MarkdownRendering
import PreviewSupport
import Testing

@testable import MobileCore

/// A PDF in the mobile reader (Task 118): read whole into the document cache up to 100 MiB so a saved one opens
/// offline, its find through the reader's find bar, its outline and page, and a locked one said plainly. The files
/// come from a fake host; no window is drawn.
private actor PDFFiles: RemoteFiles {
  static let report = "/papers/report.pdf"
  static let locked = "/papers/locked.pdf"
  static let huge = "/papers/huge.pdf"
  /// Over the 64 MiB a PDF may take in the offline cache, and within the 100 MiB it may be read.
  static let big = "/papers/big.pdf"
  let files: [String: Data] = [
    report: PDFFixtures.make(), locked: PDFFixtures.make(password: "fixture"),
    big: PDFFixtures.make() + Data(count: (64 << 20) + 1 - PDFFixtures.make().count),
  ]
  var reads: [String] = []
  func home() -> String { "/" }
  func resolve(_ path: String) -> String { path }
  func list(_ path: String) -> [FileRow] { [] }
  func stat(_ path: String) throws -> FileStamp {
    if path == Self.huge { return .init(size: UInt64(PreviewLimits.pdf) + 1, modified: 1, directory: false) }
    guard let data = files[path] else { throw CocoaError(.fileNoSuchFile) }
    return .init(size: UInt64(data.count), modified: 1, directory: false)
  }
  func read(_ path: String, limit: Int) throws -> Data {
    reads.append(path)
    guard let data = files[path] else { throw CocoaError(.fileNoSuchFile) }
    return data
  }
}

private struct PDFConnection: HostConnection {
  let remote: PDFFiles
  let stream: AsyncStream<ConnectionEvent>
  func files() async throws -> any RemoteFiles { remote }
  func run(_ publish: @escaping @MainActor @Sendable (ConnectionEvent) -> Void) async {
    for await event in stream { await publish(event) }
  }
  func suspend() async {}
}

@MainActor private func eventually<T>(_ value: () -> T?) async throws -> T {
  let until = ContinuousClock.now + .seconds(15)
  while ContinuousClock.now < until {
    if let value = value() { return value }
    try await Task.sleep(for: .milliseconds(10))
  }
  throw CompositionError("Timed out.")
}

@Test func aPDFIsReadWithItsOwnLimitAndViewer() {
  #expect(Format.pdf.viewer == .pdf)
  #expect(Format.pdf.descriptor.title == "PDF")
  #expect(Format.pdf.descriptor.maximumBytes == Int64(PreviewLimits.pdf))
  #expect(Format.pdf.descriptor.extensions == PreviewFileTypes.pdf)
  #expect(FormatFeature().formats.contains(.pdf), "a PDF is built in, as video is")
}

@Test @MainActor func aHostsPDFOpensFindsAndOpensOfflineAndOneOverTheLimitIsNotRead() async throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: folder) }
  let remote = PDFFiles()
  let (stream, events) = AsyncStream<ConnectionEvent>.makeStream()
  let core = try MobileComposition(directory: folder, cache: folder.appending(path: "cache")) { _, _, _ in
    PDFConnection(remote: remote, stream: stream)
  }
  let profile = Profile(host: "example.invalid", account: "reader")
  do {
    await core.runtime.settled()
    let prefs = try #require(core.runtime.service(Profiles.self))
    try #require(core.runtime.service(Trust.self)).update {
      $0[profile.id.uuidString] = .init(algorithm: "test", fingerprint: "test-pin")
    }
    try prefs.update {
      $0.hosts.append(profile)
      $0.lastHost = profile.id
    }
    let demand = try #require(core.runtime.service(Demand.self))
    let screen = UUID()
    demand.show(profile.id, in: screen)
    await core.runtime.settled()
    events.yield(.ready)
    let port = core.runtime.port(Readers.self, realm: profile.realm)
    let reader = try await eventually { port.value }

    let doc = try await reader.open(PDFFiles.report)
    #expect(doc.viewer == .pdf && doc.file.data == remote.files[PDFFiles.report])
    let model = ReaderPDF()
    let find = ReaderFind()
    await model.load(doc, find: find)
    #expect(model.failure == nil && model.pageCount == 3 && model.pageLabel == "Page 1 of 3")
    #expect(model.outline.map(\.title) == ["Harbour report", "Tides", "Weather"])
    #expect(model.outline.map(\.level) == [1, 2, 1])
    #expect(find.currentViewer is PDFFind, "the find bar drives the PDF")
    var marked: Int?
    model.marks = { _, matches, _ in marked = matches.count }
    find.query = "HARBOUR"
    _ = try await eventually { find.count == 5 && find.position == 1 ? true : nil }
    #expect(marked == 5)
    find.step(-1)
    _ = try await eventually { find.position == 5 ? true : nil }
    find.step(1)
    _ = try await eventually { find.position == 1 ? true : nil }
    var jumped: Int?
    model.jump = { jumped = $0.page }
    model.go(2)
    #expect(jumped == model.outline[2].page && model.activeEntry == 2)
    #expect(model.pageLabel == "Page \(model.outline[2].page + 1) of 3")

    await #expect(throws: CompositionError.self) { try await reader.open(PDFFiles.huge) }
    #expect(await !remote.reads.contains(PDFFiles.huge), "a PDF over the limit is not fetched")

    let locked = try await reader.open(PDFFiles.locked)
    let lockedModel = ReaderPDF()
    await lockedModel.load(locked, find: ReaderFind())
    #expect(lockedModel.failure == "This PDF is protected by a password." && lockedModel.reading == nil)

    // A PDF over 64 MiB opens while connected but is not kept for offline reading.
    let big = try await reader.open(PDFFiles.big)
    #expect(big.viewer == .pdf && big.file.data == remote.files[PDFFiles.big])

    demand.show(nil, in: screen)
    await core.runtime.settled()
    let offline = try #require(try await core.savedDocument(PDFFiles.report, profile: profile))
    #expect(offline.viewer == .pdf && offline.file.data == doc.file.data, "a saved PDF opens offline")
    #expect(try await core.savedDocument(PDFFiles.big, profile: profile) == nil, "a PDF over 64 MiB is not saved")
    let damaged = ReaderPDF()
    await damaged.load(
      ReadDocument(path: "/papers/broken.pdf", format: .pdf,
                   file: .init(stamp: .init(directory: false), data: Data("not a pdf".utf8), date: Date()),
                   title: "broken.pdf"),
      find: ReaderFind())
    #expect(damaged.failure == "The file may be damaged or unavailable.")
  } catch {
    await core.runtime.shutdown()
    throw error
  }
  await core.runtime.shutdown()
}

@Test func aLinkInAPDFIsTakenAsALinkInAHostsPage() throws {
  let web = try #require(URL(string: "https://example.com/tides"))
  let mail = try #require(URL(string: "mailto:reader@example.com"))
  let file = try #require(URL(string: "file:///etc/hosts"))
  let other = try #require(URL(string: "x-app://open"))
  #expect(ReaderPDF.link(web) == .external(web))
  #expect(ReaderPDF.link(mail) == .external(mail))
  #expect(ReaderPDF.link(file) == .refused(ReaderLinkNotice.refused(file)))
  #expect(ReaderPDF.link(other) == .refused(ReaderLinkNotice.refused(other)))
}

/// The same file read again after it changed keeps its match and asks the view to keep its page and zoom; another
/// file starts at its top with its first match.
@Test @MainActor func aPDFReadAgainAfterItChangesKeepsItsPlace() async throws {
  let model = ReaderPDF()
  let find = ReaderFind()
  await model.load(ReaderPDF.document(path: "/papers/report.pdf", data: PDFFixtures.make()), find: find)
  #expect(!model.keepsPlace)
  find.query = "harbour"
  _ = try await eventually { find.count == 5 ? true : nil }
  find.step(1); find.step(1); find.step(1)
  _ = try await eventually { find.position == 4 ? true : nil }
  var reveals: [Bool] = []
  model.marks = { _, _, reveal in reveals.append(reveal) }
  var pages = PDFFixtures.report
  pages.append(PDFFixtures.Page(["Appendix", "", "One more harbour."]))
  await model.load(ReaderPDF.document(path: "/papers/report.pdf", data: PDFFixtures.make(pages)), find: find)
  #expect(model.keepsPlace && model.pageCount == 4)
  _ = try await eventually { find.count == 6 ? true : nil }
  #expect(find.position == 4, "the match is kept")
  #expect(reveals == [false], "the marks are drawn without moving the page")
  await model.load(ReaderPDF.document(path: "/papers/other.pdf", data: PDFFixtures.make()), find: find)
  #expect(!model.keepsPlace)
  _ = try await eventually { find.count == 5 ? true : nil }
  #expect(find.position == 1)
}

@MainActor private final class Ticks {
  var on = true
  var longest: Duration = .zero
}

/// A PDF is opened and cleaned off the main thread, as on the Mac: the main actor keeps ticking while a long one
/// opens. After a failed load, find lets go of the PDF before.
@Test @MainActor func aPDFOpensOffTheMainThreadAndFindLetsGoAfterAFailure() async throws {
  let long = ReaderPDF.document(path: "/papers/long.pdf", data: PDFFixtures.long(800, lines: 4))
  let model = ReaderPDF()
  let find = ReaderFind()
  let ticks = Ticks()
  let ticker = Task { @MainActor in
    var last = ContinuousClock.now
    while ticks.on {
      try? await Task.sleep(for: .milliseconds(2))
      let now = ContinuousClock.now
      ticks.longest = max(ticks.longest, now - last)
      last = now
    }
  }
  try await Task.sleep(for: .milliseconds(20))
  await model.load(long, find: find)
  ticks.on = false
  await ticker.value
  print("PDF-OPEN mobile longest main-actor gap opening 800 pages: \(ticks.longest)")
  #expect(model.pageCount == 800)
  #expect(ticks.longest < .milliseconds(30), "the main actor was blocked for \(ticks.longest)")
  #expect(find.currentViewer is PDFFind)
  let broken = ReadDocument(
    path: "/papers/broken.pdf", format: .pdf,
    file: .init(stamp: .init(directory: false), data: Data("not a pdf".utf8), date: Date()), title: "broken.pdf")
  await model.load(broken, find: find)
  #expect(model.failure == "The file may be damaged or unavailable.")
  #expect(find.currentViewer == nil, "find lets go of the PDF before")
}

/// "Page 3 of 12" over the pages, as in RelayBar: shown once as a PDF of several pages opens and again when the page
/// on show changes; never for a single page; not again for the same file read after it changed; gone after a failure.
@Test @MainActor func thePageOnShowIsNamedOverThePagesWhenItChanges() async throws {
  let model = ReaderPDF()
  let find = ReaderFind()
  await model.load(ReaderPDF.document(path: "/papers/twelve.pdf", data: PDFFixtures.pages(12)), find: find)
  #expect(model.capsule.shown == "Page 1 of 12")
  model.page = 2
  #expect(model.capsule.shown == "Page 3 of 12")
  #expect(model.capsule.value == "Page 3 of 12", "VoiceOver reads it as the pages' value")
  #expect(model.pageLabel == "Page 3 of 12", "the outline header keeps its own")
  await model.load(ReaderPDF.document(path: "/papers/one.pdf", data: PDFFixtures.pages(1)), find: find)
  #expect(model.capsule.shown == nil, "never for a single page")
  await model.load(ReaderPDF.document(path: "/papers/twelve.pdf", data: PDFFixtures.pages(12)), find: find)
  #expect(model.capsule.shown == "Page 1 of 12")
  model.close()
  #expect(model.capsule.shown == nil)
}

/// A temporary file a reader left behind, having stopped before removing it, is cleared when the cache next opens,
/// from the folder the cache writes such files to.
@Test func aTemporaryFileLeftBehindIsClearedWhenTheCacheOpens() async throws {
  let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let directory = root.appending(path: "cache")
  let left = DocumentCache.transientFolder(for: directory).appending(path: "left-behind")
  try FileManager.default.createDirectory(at: left.deletingLastPathComponent(), withIntermediateDirectories: true)
  try Data("left".utf8).write(to: left)
  _ = DocumentCache(directory: directory)
  #expect(!FileManager.default.fileExists(atPath: left.path))
}
