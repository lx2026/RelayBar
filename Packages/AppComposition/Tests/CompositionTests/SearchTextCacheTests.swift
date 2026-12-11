import PreviewSupport
import XCTest

/// The search text cache both apps keep document text in: RelayBar keyed by file id with a bound, the mobile app keyed
/// by a path's bytes without one.
final class SearchTextCacheTests: XCTestCase {
    private func entry(_ text: String, stamp: String = "1", source: String = "fake") -> KeyedSearchTextCache<String>.Entry {
        let prepared = SearchTextMatch.prepare(text)
        return .init(stamp: stamp, source: source, text: text, folded: prepared.folded, cost: prepared.cost)
    }

    func testTheCacheStaysWithinItsBoundAndDropsTheLeastRecentlyUsed() {
        let cache = KeyedSearchTextCache<String>()
        XCTAssertEqual(cache.limit, 96 << 20)
        cache.limit = 14
        cache.store("a", entry("0123456"))
        cache.store("b", entry("0123456"))
        XCTAssertEqual(cache.cost, 14)
        XCTAssertNotNil(cache.entry("a", stamp: "1", source: "fake"))
        cache.store("c", entry("0123456"))
        XCTAssertEqual(cache.count, 2)
        XCTAssertNil(cache.stamp(of: "b"))
        cache.store("d", entry(String(repeating: "x", count: 40)))
        XCTAssertNil(cache.entry("d", stamp: "1", source: "fake"), "Text longer than the whole bound is never kept")
        cache.removeAll(from: "fake")
        XCTAssertEqual(cache.cost, 0)
    }

    func testACompactAndAPlainEntryFindTheSameWordsAndOnlyTheCompactOneIsCompressed() {
        let texts = [String(repeating: "Alpha Beta gamma ", count: 200), "Ünïcode Straße and Ärger " + String(repeating: "x", count: 2_000), "short Text"]
        for text in texts {
            let compact = KeyedSearchTextCache<String>.Entry(stamp: "1", source: "text", text: text)
            let plain = KeyedSearchTextCache<String>.Entry(stamp: "1", source: "text", text: text, compact: false)
            XCTAssertEqual(compact.text, text)
            XCTAssertEqual(plain.text, text)
            for words in [["beta"], ["gamma", "alpha"], ["strasse"], ["arger"], ["text"], ["missing"]] {
                XCTAssertEqual(compact.match(words), plain.match(words), "\(words)")
            }
        }
        let long = String(repeating: "Alpha Beta gamma ", count: 200)
        XCTAssertLessThan(KeyedSearchTextCache<String>.Entry(stamp: "1", source: "text", text: long).cost, long.utf8.count)
        XCTAssertGreaterThanOrEqual(KeyedSearchTextCache<String>.Entry(stamp: "1", source: "text", text: long, compact: false).cost, long.utf8.count)
    }

    func testAnUnboundedCacheKeepsEverythingAndPeekingChangesNothing() {
        let cache = KeyedSearchTextCache<[UInt8]>(limit: .max)
        for index in 0..<500 { cache.store(Array("/\(index).md".utf8), .init(stamp: "s", source: "text", text: String(repeating: "word ", count: 400))) }
        XCTAssertEqual(cache.count, 500)
        XCTAssertEqual(cache.cacheMisses, 0)
        XCTAssertEqual(cache.peek(Array("/7.md".utf8))?.stamp, "s")
        XCTAssertEqual(cache.cacheMisses, 0, "Peeking is not a lookup")
        XCTAssertNil(cache.entry(Array("/7.md".utf8), stamp: "other", source: "text"))
        XCTAssertEqual(cache.cacheMisses, 1)
        cache.remove(Array("/7.md".utf8))
        cache.removeAll { key, _ in key.count == 5 }
        XCTAssertEqual(cache.count, 500 - 1 - 9, "One removed by key and the other one-digit names by rule")
        XCTAssertEqual(cache.snapshot.count, cache.count)
    }

    func testLongTextIsCompressedAndReadBackExactly() {
        let ascii = String(repeating: "The harbour lights came on one by one. ", count: 200)
        let accented = String(repeating: "Ça déménage à Zürich — Straße. ", count: 200)
        for text in [ascii, accented, "short", ""] {
            let kept = entry(text)
            XCTAssertEqual(kept.text, text)
            if text.utf8.count >= 1_024 { XCTAssertLessThan(kept.cost, SearchTextMatch.prepare(text).cost) }
        }
    }

    func testAMatchIsTheSameAsMatchingTheTextDirectly() {
        let texts = ["Alpha\nBody token", "Ça déménage\nà ZÜRICH", String(repeating: "filler line\n", count: 300) + "Needle Here",
                     "MiXeD CaSe\nnothing", "plain"]
        let queries = [["token"], ["zurich"], ["demenage", "zurich"], ["needle"], ["mixed", "case"], ["absent"], ["plain"]]
        for text in texts {
            let kept = entry(text)
            let prepared = SearchTextMatch.prepare(text)
            let ascii = prepared.folded.utf8.allSatisfy { $0 < 128 }
            for words in queries {
                let direct = SearchTextMatch.snippet(words: words, text: text, folded: prepared.folded, ascii: ascii, normalized: true)
                let cached = kept.match(words)
                XCTAssertEqual(cached?.snippet, direct?.snippet, "\(words) in \(text.prefix(20))")
                XCTAssertEqual(cached?.line, direct?.line, "\(words) in \(text.prefix(20))")
            }
        }
    }

    func testAStoreAfterASourceWasDroppedOrInACancelledTaskIsNotKept() async {
        let cache = KeyedSearchTextCache<String>()
        let generation = cache.writeGeneration
        cache.removeAll(from: "other")
        cache.store("a", entry("text"), generation: generation)
        XCTAssertNil(cache.peek("a"))
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            cache.store("b", entry("text"))
            cache.store("c", entry("text"), unlessCancelled: false)
        }
        await task.value
        XCTAssertNil(cache.peek("b"))
        XCTAssertNotNil(cache.peek("c"))
    }
}
