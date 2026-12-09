import Composition
import Foundation
import XCTest
@testable import ReaderCore

/// The catalog answers from the kinds it is given, and a contribution lives exactly as long as its feature.
@MainActor
final class CatalogAndContributionTests: XCTestCase {
    private static func kind(_ id: FileKindID, _ extensions: Set<String>, extended: Set<String> = [], scanned: Bool = false,
                             chip: String? = nil) -> FileKindDefinition {
        FileKindDefinition(id: id, extensions: extensions, extendedExtensions: extended, viewer: "page", title: id.rawValue,
                           typeName: { _ in id.rawValue }, words: { "\($0) \(id.rawValue)" }, chip: { _ in chip },
                           symbol: "doc", listGlyph: "doc", group: .documents, scanned: scanned)
    }

    func testLookupsByExtensionWithTheFirstClaimFileLastAndMoreImageFormats() {
        let catalog = KindCatalog([
            Self.kind("image", ["png"], extended: ["webp"], scanned: true),
            Self.kind("markdown", ["md"], chip: "MD"),
            Self.kind("other", ["md", "txt"])
        ])
        XCTAssertEqual(catalog.definitions.map(\.id), ["image", "markdown", "other", "file"])
        XCTAssertEqual(catalog.kind(forExtension: "MD", extendedImages: true), "markdown", "the first kind keeps an extension")
        XCTAssertEqual(catalog.kind(forExtension: "txt", extendedImages: true), "other")
        XCTAssertEqual(catalog.kind(forExtension: "webp", extendedImages: true), "image")
        XCTAssertEqual(catalog.kind(forExtension: "webp", extendedImages: false), .file)
        XCTAssertEqual(catalog.kind(forExtension: "xyz", extendedImages: true), .file)
        XCTAssertEqual(catalog.scannedKind(forExtension: "png", extendedImages: true), "image")
        XCTAssertNil(catalog.scannedKind(forExtension: "md", extendedImages: true))
        XCTAssertEqual(catalog.definition("nothing").id, .file)
        XCTAssertEqual(catalog.mediaExtensions(extendedImages: true), [])
        XCTAssertEqual(catalog.chip(forName: "a.md", kind: "markdown"), "MD")
        XCTAssertEqual(catalog.chip(forName: "a.jpeg", kind: .file), "JPG")
        XCTAssertEqual(catalog.chip(forName: "a.htm", kind: .file), "HTML")
        XCTAssertEqual(catalog.chip(forName: "a.toolong", kind: .file), "TOOLO")
        XCTAssertEqual(catalog.chip(forName: "a", kind: .file), "FILE")
    }

    private struct Contributing: Feature {
        let id: String
        @Constant var into: ReaderContributions<ReaderKeys.FileKinds>
        func run(_ context: FeatureContext) async throws {
            try into.add(CatalogAndContributionTests.kind(FileKindID(rawValue: id), [id]), in: context)
        }
        static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    }

    func testAContributionLivesAsLongAsItsFeatureAndASecondOfTheSameIdIsRefused() async throws {
        let runtime = FeatureRuntime()
        let kinds = ReaderContributions<ReaderKeys.FileKinds>()
        try runtime.set([
            FeatureNode("a") { Contributing(id: "sample", into: kinds) },
            FeatureNode("b") { Contributing(id: "sample", into: kinds) }
        ])
        await runtime.settled()
        XCTAssertEqual(kinds.entries.map(\.id), ["sample"])
        XCTAssertEqual(Set(kinds.owners.values).count, 1)
        let failed = runtime.statuses.filter { if case .failed = $0.phase { true } else { false } }
        XCTAssertEqual(failed.count, 1, "the second contribution of one id fails its feature")
        try runtime.set([])
        await runtime.settled()
        XCTAssertEqual(kinds.entries.map(\.id), [], "the entry leaves with its feature")
        _ = await runtime.shutdown()
    }
}
