import Foundation
import PreviewSupport
import XCTest
@testable import ReaderKit

/// The reader decides a file's viewer in one place, and every place that acts by viewer names each one (Task 116).
final class ViewerChoiceTests: XCTestCase {
  func testEachFormatHasItsViewer() {
    for format in PhotoFormat.allCases {
      let expected: ReaderViewer = [.jpeg, .png, .additionalImage].contains(format) ? .image
        : [.mp4, .mov, .m4v].contains(format) ? .video : format == .pdf ? .pdf : .page
      XCTAssertEqual(format.viewer, expected, format.rawValue)
      XCTAssertEqual(format.isImage, expected == .image, format.rawValue)
      XCTAssertEqual(format.isVideo, expected == .video, format.rawValue)
    }
  }

}
