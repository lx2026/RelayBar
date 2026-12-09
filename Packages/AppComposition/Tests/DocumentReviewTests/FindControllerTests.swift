import DocumentReview
import XCTest

/// The find bar both apps share: a reply is taken only while it is the latest asked of the viewer that has the bar,
/// and `FindController.Rules` holds where RelayBar's bar and the mobile app's differ.
@MainActor final class FindControllerTests: XCTestCase {
    /// A viewer whose replies the test sends by hand.
    private final class Viewer: FindableViewer {
        var asked: [String] = []
        var replies: [@MainActor (FindReply) -> Void] = []
        func find(_ query: String, literal: Bool, reply: @escaping @MainActor (FindReply) -> Void) {
            asked.append(literal ? "literal:\(query)" : "find:\(query)"); replies.append(reply)
        }
        func step(_ delta: Int, reply: @escaping @MainActor (FindReply) -> Void) {
            asked.append("step:\(delta)"); replies.append(reply)
        }
        func markLibrary(words: [String], line: Int, literal: Bool, scroll: Bool) async -> Int? { words.count }
        func clearLibraryMarks() {}
    }

    private static let mac = FindController.Rules(steps: .whileOpenWithMatches, attach: .findsOpenQuery)

    func testOnlyTheLatestReplyCountsAndTheStatusReadsAsBefore() {
        let find = FindController(rules: Self.mac)
        let viewer = Viewer()
        find.attach(viewer)
        XCTAssertEqual(viewer.asked, [], "A closed bar asks a new viewer nothing")
        find.open()
        find.setQuery("cafe")
        find.setQuery("cafe noir")
        XCTAssertNil(find.count)
        viewer.replies[0](.tally(FindTally(count: 9, position: 1)))
        XCTAssertNil(find.count, "The first query's answer came too late")
        viewer.replies[1](.tally(FindTally(count: 1_234, position: 2)))
        XCTAssertEqual(find.status, "2 of 1,234")
        find.step(5)
        XCTAssertEqual(viewer.asked.last, "step:1")
        viewer.replies[2](.tally(FindTally(count: FindTally.limit, position: 1_000)))
        XCTAssertEqual(find.status, "1,000 of 5,000+")
        viewer.replies[2](.tally(FindTally(count: 0, position: 0)))
        XCTAssertEqual(find.status, "No matches")
        XCTAssertFalse(find.canStep)
        find.setQuery("cafe noir")
        XCTAssertEqual(viewer.asked.count, 3, "RelayBar's bar does not ask again for the query it has")
        find.close()
        XCTAssertEqual(find.query, "")
        XCTAssertFalse(find.isOpen)
        XCTAssertEqual(viewer.asked.last, "find:", "Closing clears the viewer's marks")
    }

    func testRelayBarAsksANewViewerOnlyWhenTheBarIsOpenWithAQueryAndAsksTheUncountedPageItself() {
        var uncountedAsked: [String] = []
        let rules = FindController.Rules(steps: .whileOpenWithMatches, attach: .findsOpenQuery) { query, backwards, found in
            uncountedAsked.append("\(query):\(backwards)"); found(false)
        }
        let find = FindController(rules: rules)
        find.open()
        find.setQuery("needle")
        let page = Viewer(), pdf = Viewer()
        find.attach(page, literal: true)
        XCTAssertEqual(page.asked, ["literal:needle"])
        page.replies[0](.uncounted)
        XCTAssertEqual(uncountedAsked, ["needle:false"])
        XCTAssertEqual(find.count, 0)
        find.attach(pdf, asks: false)
        XCTAssertEqual(pdf.asked, [], "A viewer handed the bar without asking is asked at the next query")
        page.replies[0](.tally(FindTally(count: 3, position: 1)))
        XCTAssertNil(find.count, "The page that lost the bar is not heard")
    }

    func testTheMobileBarStepsWhileSearchingAndAsksEveryViewerItTakes() {
        let find = FindController()
        let viewer = Viewer()
        find.query = "harbour"
        XCTAssertFalse(find.searching, "No viewer has the bar")
        find.attach(viewer)
        XCTAssertEqual(viewer.asked, ["find:harbour"])
        XCTAssertTrue(find.searching)
        XCTAssertTrue(find.canStep, "A step asked while the search runs is passed on")
        find.step(-1)
        viewer.replies[1](.tally(FindTally(count: 5, position: 5)))
        XCTAssertFalse(find.searching)
        XCTAssertEqual(find.position, 5)
        find.query = "harbour"
        XCTAssertEqual(viewer.asked.last, "find:harbour", "The mobile bar asks again for the query it has")
        viewer.replies[2](.uncounted)
        XCTAssertNil(find.count, "Without an uncounted rule the count is left as it is")
        find.attach(nil)
        XCTAssertFalse(find.searching)
        XCTAssertFalse(find.canStep)
        find.presented = true
        XCTAssertTrue(find.isOpen)
        XCTAssertEqual(find.focusRequest, 0, "Only `open()` asks the field for focus")
    }

    func testMarkingALibraryHitMapsTheLineAndStopsWhenThePageIsLeft() async {
        let viewer = Viewer()
        let marked = await FindController.markLibrary(words: ["a", "b"], line: 3, source: nil, literal: false, scroll: true,
                                                      in: viewer, stillWanted: { true })
        XCTAssertEqual(marked, .marked(2))
        let left = await FindController.markLibrary(words: ["a"], line: 3, source: ("# A\n\nb", .markdown(positioned: "# A\n\nb")),
                                                    literal: false, scroll: true, in: viewer, stillWanted: { false })
        XCTAssertEqual(left, FindController.LibraryMarks.notWanted)
    }
}
