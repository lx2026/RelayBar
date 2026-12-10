import Foundation
import XCTest
@testable import ReaderCore

/// A search source asks a file's extension, worked out once per name; it is what the sources asked before, the name's
/// `pathExtension` lowercased, for every name a folder can list.
final class SearchFileExtensionTests: XCTestCase {
    func testTheExtensionIsTheNamesPathExtensionLowercased() {
        let names = ["notes.md", "Notes.MD", "photo.JPeG", "archive.tar.gz", "README", ".hidden", ".hidden.txt", "trailing.",
                     "two..dots", "space name.Txt", "ext with space.a b", "Ünïcode.ÉXT", "emoji.🙂", "dotless", "..", ".",
                     "a.b.C", "..txt", "...txt", "a...txt", ". .txt", "a..", "x.1", ".a.b", "a-b.c_d", "a.c-d", "x.Ⅻ", "ǅungla.Ǆ", "file.ﬁ", "straße.STRASSE", "名前.テキスト", "mixed.Md5"]
        for name in names {
            XCTAssertEqual(SearchFile.lowercasedExtension(name), (name as NSString).pathExtension.lowercased(), name)
        }
    }

    func testEveryNameOfAMixedAlphabetGivesTheSameExtension() {
        // A fixed sequence, so a failure names the same name on every run.
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next(_ bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(bound))
        }
        let alphabet = Array("aZ9.. -_~é🙂Ⅻ.")
        for _ in 0..<20_000 {
            let name = String((0..<(1 + next(8))).map { _ in alphabet[next(alphabet.count)] })
            XCTAssertEqual(SearchFile.lowercasedExtension(name), (name as NSString).pathExtension.lowercased(), name)
        }
    }

    func testAFileWithoutCompanionsKeepsItsOwnStampAsItsGroupStamp() {
        let file = ViewerFile(id: "/a/b.png", name: "b.png", kind: "image", place: .host(source: "h", path: "/a/b.png"),
                              size: 1, modified: nil, stamp: "1:2")
        XCTAssertEqual(SearchFile(file: file).groupStamp, "1:2")
        XCTAssertEqual(SearchFile(file: file).fileExtension, "png")
        let companion = ViewerFile(id: "/a/b.json", name: "b.json", kind: "json",
                                   place: .host(source: "h", path: "/a/b.json"), size: 1, modified: nil, stamp: "3:4")
        XCTAssertEqual(SearchFile(file: file, companions: [companion]).groupStamp, "1:2|3:4")
    }
}
