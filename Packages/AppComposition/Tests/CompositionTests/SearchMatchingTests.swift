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
}
