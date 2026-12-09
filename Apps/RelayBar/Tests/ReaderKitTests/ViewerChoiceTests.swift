import CompositionFixtures
import Foundation
import PreviewSupport
import XCTest
@testable import ReaderKit

/// The reader decides a file's viewer in one place, and every place that acts by viewer names each one (Task 116).
final class ViewerChoiceTests: XCTestCase {
  private static let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")

  func testEachFormatHasItsViewer() {
    for format in PhotoFormat.allCases {
      let expected: ReaderViewer = [.jpeg, .png, .additionalImage].contains(format) ? .image
        : [.mp4, .mov, .m4v].contains(format) ? .video : format == .pdf ? .pdf : .page
      XCTAssertEqual(format.viewer, expected, format.rawValue)
      XCTAssertEqual(format.isImage, expected == .image, format.rawValue)
      XCTAssertEqual(format.isVideo, expected == .video, format.rawValue)
    }
  }

  func testEveryViewerIsHandledAtEachSiteWithoutADefault() throws {
    let sites = try ViewerSwitches.sites(in: Self.sources)
    XCTAssertEqual(ViewerSwitches.faults(in: sites), [])
    // A new site is counted here, so a site cannot slip back to asking a yes-or-no question about the viewer.
    XCTAssertEqual(sites.count, Self.expectedSites, sites.map(\.description).joined(separator: "\n"))
    let files = FileManager.default.enumerator(at: Self.sources, includingPropertiesForKeys: nil)?
      .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
    for file in files {
      let text = try String(contentsOf: file, encoding: .utf8)
      XCTAssertFalse(text.contains("format.isDocument"), "\(file.lastPathComponent) asks whether a file is a document")
    }
  }

  // 15 since the held picture's readiness became a named answer (Task 120), so it can be recorded; 14 since a file's
  // Settings kind is resolved by the catalog's one fallback function, not a switch over its viewer; 15 since Open in
  // Default App says by viewer where a viewer offers it in place of a file (Task 120, file actions).
  static let expectedSites = 15
}
