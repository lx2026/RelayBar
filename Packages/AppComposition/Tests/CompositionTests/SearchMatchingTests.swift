import CompositionFixtures
import PreviewSupport
import XCTest
import os

final class SearchMatchingTests: XCTestCase {
    func testEveryFixtureCaseFindsItsFilesInTierOrder() {
        for sample in SearchRuleFixture.allCases {
            let found: [(tier: SearchMatching.Tier, path: String)] = SearchMatching.Query(sample.query).map { query in
                sample.candidates.compactMap { path in
                    let names = [SearchMatching.fold((path as NSString).lastPathComponent)]
                    guard SearchMatching.matches(query, path: SearchMatching.fold(path), names: names) else { return nil }
                    return (SearchMatching.tier(query, names: names), path)
                }
            } ?? []
            XCTAssertEqual(found.sorted { $0.tier < $1.tier }.map(\.path), sample.expected, sample.rawValue)
            XCTAssertEqual(Set(found.map(\.tier)).count, found.count, "\(sample.rawValue): each expected file has its own tier")
        }
    }

    func testQuickOpenRanksAndOriginalCharacterRanges() throws {
        for sample in QuickOpenFixture.cases {
            let query = try XCTUnwrap(SearchMatching.Query(sample.query))
            XCTAssertEqual(SearchMatching.quickRank(query, name: (sample.path as NSString).lastPathComponent, path: sample.path), sample.rank)
            XCTAssertEqual(SearchMatching.emphasis(query, in: sample.path), sample.marks)
        }
    }

    #if DEBUG
    func testPreparedCandidatesNeverFoldWhileMatchingRankingOrPainting() throws {
        let folds = OSAllocatedUnfairLock(initialState: 0)
        for sample in QuickOpenFixture.cases {
            let query = try XCTUnwrap(SearchMatching.Query(sample.query))
            let candidate = SearchMatching.Candidate(name: (sample.path as NSString).lastPathComponent, path: sample.path)
            SearchMatching.$didFold.withValue({ folds.withLock { $0 += 1 } }) {
                _ = candidate.literalTier(query)
                XCTAssertEqual(candidate.quickRank(query), sample.rank)
                XCTAssertEqual(candidate.emphasis(query, inName: false), sample.marks)
            }
        }
        XCTAssertEqual(folds.withLock { $0 }, 0)
    }
    #endif

    func testFoldingWordsAndMissingWords() throws {
        XCTAssertEqual(SearchMatching.fold("Crème Brûlée"), "creme brulee")
        XCTAssertNil(SearchMatching.Query(" \t\n"))
        let query = try XCTUnwrap(SearchMatching.Query("  Golden  HARBOR\tat "))
        XCTAssertEqual(query.text, "golden  harbor\tat")
        XCTAssertEqual(query.words, ["golden", "harbor", "at"])
        XCTAssertEqual(SearchMatching.missingWords(query, in: ["golden.md", "notes/at"]), ["harbor"])
        XCTAssertEqual(SearchMatching.tier(query, names: ["golden  harbor\tat sea"]), .namePrefix)
    }

    /// Typing "note": names that contain it come first, and a name that only has its letters scattered through it is
    /// listed only while fewer than five names contain the text.
    func testLettersInOrderGiveWayToNamesThatContainTheText() throws {
        let query = try XCTUnwrap(SearchMatching.Query("note"))
        let scattered = SearchMatching.Candidate(name: "Insurance quote estimate.pdf", path: "Insurance quote estimate.pdf")
        XCTAssertEqual(scattered.quickRank(query), SearchMatching.lettersInOrder)
        func ranked(_ names: [String]) -> [String] {
            let ranks = names.map { name in (name, SearchMatching.Candidate(name: name, path: name).quickRank(query)!) }
            return SearchMatching.quickMatches(ranks.sorted { ($0.1, $0.0) < ($1.1, $1.0) }, rank: \.1).map(\.0)
        }
        let few = ["Insurance quote estimate.pdf", "notes.md", "RenewalNotice.pdf"]
        XCTAssertEqual(ranked(few), ["notes.md", "Insurance quote estimate.pdf", "RenewalNotice.pdf"])
        XCTAssertEqual(ranked(few + ["footnote.md", "Notebook.md", "keynote.key"]).count, 6, "four names contain it")
        let five = few + ["footnote.md", "Notebook.md", "keynote.key", "my notes.txt"]
        XCTAssertEqual(ranked(five), ["Notebook.md", "notes.md", "my notes.txt", "footnote.md", "keynote.key"])
        // A match only across the path is no letters-in-order match and stays.
        XCTAssertEqual(SearchMatching.quickMatches([0, 1, 2, 2, 2, 3, 4, 5, 6], rank: { $0 }), [0, 1, 2, 2, 2, 3, 6])
        XCTAssertEqual(SearchMatching.quickMatches([0, 1, 2, 3, 4, 5], rank: { $0 }), [0, 1, 2, 3, 4, 5])
    }
}
