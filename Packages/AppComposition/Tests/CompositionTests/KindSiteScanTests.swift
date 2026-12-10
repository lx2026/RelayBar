import Composition
import CompositionFixtures
import Foundation
import ReaderCore
import XCTest

/// The kind scan finds code that knows a particular kind in every spelling it looks for, derives which enums are
/// closed lists of kinds from the plugins' kinds, and keeps its lists exact: a new site fails, a stale one fails, and no
/// site is left to the PDF stage.
@MainActor
final class KindSiteScanTests: XCTestCase {
    /// A sample app: a "pdf" kind shown by a "pdf" viewer and an "image" kind, from one plugin's reader part.
    static func names(_ sources: [String]) throws -> PluginNameScan.Names {
        func kind(_ id: FileKindID, _ extensions: Set<String>, _ viewer: ViewerID) -> FileKindDefinition {
            FileKindDefinition(id: id, extensions: extensions, viewer: viewer, title: id.rawValue, typeName: { _ in "" },
                               words: { $0 }, symbol: "doc", listGlyph: "doc", group: .other)
        }
        let plugin = Plugin(builtIn: "sample-kinds", parts: [ReaderExtension(
            id: "sample-kinds", kinds: [kind("pdf", ["pdf"], "pdf"), kind("image", ["png"], "image"), kind("text", ["txt"], "page")])])
        // The kernel's own words for every kind: `text` and `page` are among them, so a name with them is not a kind's.
        let kernel = ["public struct SearchTextSource {}", "public struct PageTool {}"]
        return try PluginNameScan.names(of: [plugin], sites: [], sources: sources, kernel: kernel)
    }

    static func hits(_ files: [String: String]) throws -> [String] {
        let names = try names(Array(files.values))
        return try files.sorted { $0.key < $1.key }.flatMap { file, text in
            try PluginNameScan.hits(swift: text, file: file, names: names).filter(\.isKind).map(\.place)
        }
    }

    static let list = """
    enum Fmt: String { case pdf, png, other }
    enum Match { case text(String), file }
    """

    func testWhichEnumsAreClosedListsIsDerivedFromThePluginsKinds() throws {
        let names = try Self.names([Self.list, "enum Shape { case text, page }", "enum Pair { case image, video }"])
        XCTAssertEqual(Set(names.kinds.closedLists.keys), ["Fmt", "Pair"],
                       "a case named for a kind's own word makes a closed list; the kernel's words for every kind do not")
        XCTAssertEqual(names.kinds.generic, ["text", "page"])
    }

    /// Each spelling of a case of a closed list is found, and each dodge a builder could try.
    func testACaseOfAClosedListIsFoundInEverySpelling() throws {
        let places = try Self.hits(["List.swift": Self.list, "Screen.swift": """
        typealias F = Fmt
        struct Screen {
          func a(_ f: Fmt) -> Bool { switch f { case .pdf: true; default: false } }
          func b(_ f: Fmt) -> Bool { f == .pdf }
          func c() -> [Fmt] { [.png, .pdf] }
          func d() -> Fmt { return .pdf }
          func e() -> Fmt { Fmt.pdf }
          func f() -> Fmt { Fmt . png }
          func g() -> Fmt? { Fmt(rawValue: "x") }
          func h() -> Int { Fmt.allCases.count }
          func i() -> Fmt { F.pdf }
          func j(_ f: Fmt) -> Bool { if case .pdf = f { return true }; return false }
          func k() -> Fmt { .`pdf` }
          func l() -> String { "\\(Fmt.png)" }
          func m(_ f: Fmt) -> Bool { f.rawValue == "pdf" }
        }
        """])
        for expected in ["List.swift:Fmt:enum", "Screen.swift:Screen.a:.pdf", "Screen.swift:Screen.b:.pdf", "Screen.swift:Screen.c:.png",
                         "Screen.swift:Screen.c:.pdf", "Screen.swift:Screen.d:.pdf", "Screen.swift:Screen.e:Fmt.pdf",
                         "Screen.swift:Screen.f:Fmt.png", "Screen.swift:Screen.g:Fmt.rawValue", "Screen.swift:Screen.h:Fmt.allCases",
                         "Screen.swift:Screen.i:F.pdf", "Screen.swift:Screen.j:.pdf", "Screen.swift:Screen.k:.pdf",
                         "Screen.swift:Screen.l:Fmt.png", "Screen.swift:Screen.m:\"pdf\""] {
            XCTAssertTrue(places.contains(expected), "\(expected) not found in \(places)")
        }
        XCTAssertFalse(places.contains { $0.hasPrefix("List.swift:Match") }, "not a closed list of kinds")
    }

    /// A member or type named for a kind, a question answered by kind, and each use of either, are found; a word that is
    /// one of the kernel's own for every kind, or a name that means something else, is not.
    func testAMemberNamedForAKindAndAQuestionByKindAreFoundWhereverTheyAreUsed() throws {
        let places = try Self.hits(["List.swift": Self.list, "Screen.swift": """
        final class ReaderPDF {}
        struct Screen {
          var pdf = ReaderPDF()
          var showsPDF: Bool { true }
          var opensInPane: Bool { format == .pdf }
          var format: Fmt
          var pageTitle: String
          var systemImage: String
          func body() { if showsPDF && opensInPane { pdf.load() } }
        }
        struct Other { func use(_ s: Screen) -> Bool { s.opensInPane } }
        """])
        for expected in ["Screen.swift:ReaderPDF:ReaderPDF", "Screen.swift:Screen.pdf:pdf", "Screen.swift:Screen.pdf:ReaderPDF",
                         "Screen.swift:Screen.showsPDF:showsPDF", "Screen.swift:Screen.opensInPane:.pdf",
                         "Screen.swift:Screen.body:showsPDF", "Screen.swift:Screen.body:opensInPane", "Screen.swift:Screen.body:pdf",
                         "Screen.swift:Other.use:opensInPane"] {
            XCTAssertTrue(places.contains(expected), "\(expected) not found in \(places)")
        }
        XCTAssertFalse(places.contains { $0.hasSuffix(":pageTitle") }, "`page` is the kernel's word for every kind")
        XCTAssertFalse(places.contains { $0.hasSuffix(":systemImage") }, "an SF Symbol's name is not the image kind")
    }

    /// A kind's id or extension written as text is found, inside code interpolated into a string too.
    func testAKindsWordOrExtensionAsTextIsFound() throws {
        let places = try Self.hits(["Helper.swift": """
        enum Helper {
          static let types: Set<String> = ["png", "txt"]
          static func script() -> String { #\"""
          IMAGES = \\#(Set(["png"]).sorted())
          \"""# }
        }
        """])
        XCTAssertTrue(places.contains("Helper.swift:Helper.types:\"png\""), "\(places)")
        XCTAssertTrue(places.contains("Helper.swift:Helper.types:\"txt\""), "\(places)")
        XCTAssertTrue(places.contains("Helper.swift:Helper.script:\"png\""), "code interpolated into a string is read: \(places)")
    }

    /// Each constant on its own line is its own place: a line that ends in a string does not run into the next one.
    func testEachConstantEndingInAStringIsItsOwnPlace() throws {
        let places = try Self.hits(["Viewers.swift": """
        struct ViewerID {
            static let page: ViewerID = "page"
            static let image: ViewerID = "image"
            static let pdf: ViewerID = "pdf"
        }
        """])
        XCTAssertEqual(Set(places.filter { $0.hasSuffix("\"") }), [
            "Viewers.swift:ViewerID.page:\"page\"", "Viewers.swift:ViewerID.image:\"image\"", "Viewers.swift:ViewerID.pdf:\"pdf\""])
    }

    /// A listed site is allowed by its exact word, a new word or a new site fails, a word no longer found fails, and an
    /// entry left to the PDF stage (step 16) or listed twice is misfiled.
    func testTheLaterListFailsOnANewSiteAStaleWordAndAnEntryLeftToThePDFStage() throws {
        let names = try Self.names([Self.list])
        let text = """
        struct Screen {
          func a(_ f: Fmt) -> Bool { f == .pdf }
          func b(_ f: Fmt) -> Bool { f == .png || f == .pdf }
        }
        """
        let hits = try PluginNameScan.hits(swift: text, file: "Screen.swift", names: names).filter(\.isKind)
        let later = [PluginNameScan.Later("Screen.swift:Screen.a", 5, .choosesAViewer, [".pdf", ".png"]),
                     PluginNameScan.Later("Screen.swift:Screen.b", 5, .choosesAViewer, [".pdf"])]
        XCTAssertEqual(PluginNameScan.unexplained(hits, allowed: PluginNameScan.keys(of: later)).count, 1, "the `.png` in b is not listed")
        XCTAssertEqual(PluginNameScan.unused(later, hits: hits, names: names), ["Screen.swift:Screen.a:.png"])
        // A whole-declaration allowance does not cover a kind's site: only its exact word does.
        XCTAssertEqual(PluginNameScan.unexplained(hits, allowed: ["Screen.swift:Screen.a": "x", "Screen.swift:Screen.b": "x"]).count, 3)
        XCTAssertEqual(PluginNameScan.misfiled([PluginNameScan.Later("Screen.swift:Screen.a", 16, .choosesAViewer, [".pdf"]),
                                               PluginNameScan.Later("Screen.swift:Screen.b", 5, .choosesAViewer, [])]),
                       ["Screen.swift:Screen.a", "Screen.swift:Screen.b"])
        // A shared word another app's kinds find is not stale where this app's cannot find it.
        let other = [PluginNameScan.Later("Shared.swift:X.y", 11, .rendersAPage, [".notebook", "\"ipynb\""])]
        XCTAssertEqual(PluginNameScan.unused(other, hits: [], names: names), [])
    }

    /// The shared list and the exceptions are in order: every shared entry has a step before the PDF stage, and every
    /// name that is not a kind's is still declared somewhere the scans read.
    func testTheSharedListAndTheExceptionsAreInOrder() throws {
        XCTAssertEqual(PluginNameScan.misfiled(PluginNameScan.sharedLater), [])
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let roots = ["Packages/AppComposition/Sources", "Apps/RelayBar/Sources", "Apps/RelayBarMobile/Sources"]
            .map { repository.appendingPathComponent($0) }
        XCTAssertEqual(try PluginNameScan.staleNotKindNames(in: roots), [])
    }

    /// A hand-kept site whose declaration is gone, or that is left to the PDF stage, is reported.
    func testAHandKeptSiteNoLongerDeclaredOrLeftToThePDFStageIsReported() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hand-kept-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Core"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try "struct Store {\n  var playback: Int = 0\n  func showDocument() {}\n}\n"
            .write(to: folder.appendingPathComponent("Core/Store.swift"), atomically: true, encoding: .utf8)
        let kept = [PluginNameScan.HandKept("Core/Store.swift:Store.playback", 9, .holdsPerKindState, "x"),
                    PluginNameScan.HandKept("Core/Store.swift:Store.showDocument", 16, .choosesAViewer, "x"),
                    PluginNameScan.HandKept("Core/Store.swift:Store.gone", 5, .choosesAViewer, "x")]
        XCTAssertEqual(try PluginNameScan.stale(kept, in: folder), ["Core/Store.swift:Store.gone", "Core/Store.swift:Store.showDocument"])
    }
}
