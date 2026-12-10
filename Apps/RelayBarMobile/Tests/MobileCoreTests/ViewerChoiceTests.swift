import CompositionFixtures
import Foundation
import PreviewSupport
import Testing

@testable import MobileCore

/// The mobile reader decides a document's viewer from its format, and every place that acts by viewer names each one
/// with no `default` (Task 116).
private let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")

@Test func eachFormatHasItsViewer() {
  for format in Format.allCases {
    let expected: ReaderViewer = format == .image ? .image : format == .video ? .video : format == .pdf ? .pdf : .page
    #expect(format.viewer == expected, "\(format)")
  }
}

@Test func everyViewerIsHandledAtEachSiteWithoutADefault() throws {
  let sites = try ViewerSwitches.sites(in: sources)
  #expect(ViewerSwitches.faults(in: sites) == [])
  // A new site is counted here, so a site cannot slip back to asking a yes-or-no question about the viewer. The reader's
  // More menu asks `findsText` since Find in Document became a file action, so its own switch is gone; what the reader's key
  // rule reads it shows (`ReaderScreen.keyRoute`) is one.
  #expect(sites.count == 11, "\(sites.map(\.description))")
  let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
    .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
  for file in files {
    let text = try String(contentsOf: file, encoding: .utf8)
    #expect(!text.contains(".isVideo"), "\(file.lastPathComponent) asks whether a document is a video")
    #expect(!text.contains(".isImage"), "\(file.lastPathComponent) asks whether a document is an image")
  }
}
