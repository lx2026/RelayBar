import CompositionFixtures
import Foundation
import PreviewSupport
import ReaderCore
import Testing

@testable import MobileCore

/// The mobile reader decides a document's viewer from its format, and every place that acts by viewer names each one
/// with no `default` (Task 116).
@Test func eachFormatHasItsViewer() {
  for format in Format.allCases {
    let expected: ViewerID = format == .image ? .image : format == .video ? .video : format == .pdf ? .pdf : .page
    #expect(format.viewer == expected, "\(format)")
  }
}

