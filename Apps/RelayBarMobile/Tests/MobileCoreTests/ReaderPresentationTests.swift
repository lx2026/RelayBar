import DocumentReview
import SwiftUI
import Testing
@testable import MobileCore
@testable import MobileUI

@MainActor struct ReaderPresentationTests {
  @Test func emptyDraftDisablesSave() {
    func editor(_ text: String) -> ReaderCommentEditor {
      ReaderCommentEditor(quote: "Excerpt", bodyText: text, comments: ReaderComments(), save: { _ in true })
    }
    #expect(!editor("").canSave)
    #expect(!editor("  \n ").canSave)
    #expect(editor("  Note ").canSave)
  }

  @Test func searchEmphasisKeepsPlainNameAndMarksOnlyMatchingRuns() {
    for (query, expected) in [("port", ["port"]), ("rpmd", ["r", "p", "md"]), ("", [])] {
      let title = searchEmphasis("report.md", query: query)
      #expect(String(title.characters) == "report.md")
      let matches = title.runs.filter { $0.foregroundColor != nil && $0.inlinePresentationIntent == .stronglyEmphasized }
      #expect(matches.map { String(title[$0.range].characters) } == expected)
    }
  }

  #if os(macOS)
  @Test func passageStaysAtLeadingEdgeAndTruncatesAfterThreeLines() throws {
    let renderer = ImageRenderer(content: CommentPassage(text: "Quote").frame(width: 300))
    let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
    let visible = (8..<image.pixelsWide).filter { x in
      (0..<image.pixelsHigh).contains { y in (image.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 }
    }
    #expect(try #require(visible.first) < 20)
    #expect(try #require(visible.last) < 100)
    func height(_ text: String) -> CGFloat {
      NSHostingView(rootView: CommentPassage(text: text).frame(width: 300)).fittingSize.height
    }
    #expect(height("One\nTwo\nThree") > height("One\nTwo"))
    #expect(height("One\nTwo\nThree\nFour") == height("One\nTwo\nThree"))
  }

  @Test func compactSymbolHasMinimumTouchArea() {
    let view = Image(systemName: "ellipsis").mobileControlTarget()
    #expect(NSHostingView(rootView: view).fittingSize == CGSize(width: 44, height: 44))
  }
  #endif
}
