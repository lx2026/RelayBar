import Composition
import Foundation
import XCTest
@testable import ReaderCore

/// The catalog answers from the kinds it is given, and a contribution lives exactly as long as its feature.
@MainActor
final class CatalogAndContributionTests: XCTestCase {
    private static func kind(_ id: FileKindID, _ extensions: Set<String>, scanned: Bool = false, chip: String? = nil,
                             fallback: FileKindID? = nil, group: FileTypeGroup = .documents) -> FileKindDefinition {
        FileKindDefinition(id: id, extensions: extensions, viewer: ViewerID(rawValue: id.rawValue), fallback: fallback,
                           title: id.rawValue, typeName: { _ in id.rawValue }, words: { "\($0) \(id.rawValue)" },
                           chip: { _ in chip }, symbol: "doc", listGlyph: "doc", group: group, scanned: scanned)
    }

    func testLookupsByExtensionWithTheFirstClaimFileLastAndAnAddition() {
        let catalog = KindCatalog([
            Self.kind("image", ["png"], scanned: true, group: .images),
            Self.kind("markdown", ["md"], chip: "MD"),
            Self.kind("other", ["md", "txt"])
        ], additions: [KindAddition(id: "more", kind: "image", extensions: ["webp", "png"])])
        XCTAssertEqual(catalog.definitions.map(\.id), ["image", "markdown", "other", "file"])
        XCTAssertEqual(catalog.kind(forExtension: "MD"), "markdown", "the first kind keeps an extension")
        XCTAssertEqual(catalog.kind(forExtension: "txt"), "other")
        XCTAssertEqual(catalog.kind(forExtension: "webp"), "image", "listed with every addition")
        XCTAssertEqual(catalog.facts(forExtension: "webp").addition, "more")
        XCTAssertNil(catalog.facts(forExtension: "png").addition, "an addition claims only what no kind claims")
        XCTAssertEqual(catalog.kind(forExtension: "webp", additionIsOn: { _ in false }), .file)
        XCTAssertEqual(catalog.kind(forExtension: "xyz"), .file)
        XCTAssertEqual(catalog.scannedFacts(forExtension: "png")?.id, "image")
        XCTAssertNil(catalog.scannedFacts(forExtension: "md"))
        XCTAssertEqual(catalog.definition("nothing").id, .file)
        XCTAssertEqual(catalog.extensions(of: "image", additionIsOn: { _ in true }), ["png", "webp"])
        XCTAssertEqual(catalog.extensions(of: "image", additionIsOn: { _ in false }), ["png"])
        XCTAssertEqual(catalog.groups["image"], .images)
        XCTAssertEqual(catalog.groups[.file], .other)
        XCTAssertEqual(catalog.chip(forName: "a.md", kind: "markdown"), "MD")
        XCTAssertEqual(catalog.chip(forName: "a.jpeg", kind: .file), "JPG")
        XCTAssertEqual(catalog.chip(forName: "a.htm", kind: .file), "HTML")
        XCTAssertEqual(catalog.chip(forName: "a.toolong", kind: .file), "TOOLO")
        XCTAssertEqual(catalog.chip(forName: "a", kind: .file), "FILE")
    }

    /// Prompt Search's text, read the same way in both apps: companions in order within the budget, then a PNG's text
    /// chunks within what is left; a companion that cannot be read makes it incomplete.
    func testPromptTextReadsCompanionsThenPNGChunksWithinOneBudget() async {
        struct Unreadable: Error {}
        let whole = await PromptText.read(companions: ["harbour", "", "dusk"], read: { $0 },
                                          chunks: { ["parameters": "golden retriever"] })
        XCTAssertEqual(whole.text, "harbour\n\ndusk\ngolden retriever")
        XCTAssertTrue(whole.isComplete)
        let failed = await PromptText.read(companions: ["a", "b"], read: { name -> String? in
            if name == "a" { throw Unreadable() }
            return name
        }, chunks: nil)
        XCTAssertEqual(failed.text, "b")
        XCTAssertFalse(failed.isComplete)
        let long = String(repeating: "x", count: PromptText.budget)
        let clipped = await PromptText.read(companions: [long], read: { $0 }, chunks: { ["parameters": "never read"] })
        XCTAssertEqual(clipped.text, long, "nothing is left for the chunks")
        XCTAssertEqual(PromptText.host(["one", nil, "two"]).text, "one\ntwo")
        XCTAssertFalse(PromptText.host(["one", nil]).isComplete)
        XCTAssertTrue(PromptText.isPNG("A.PNG"))
    }

    /// More Image Formats' extensions are written once, in its addition; a switch no addition answers to fails with
    /// a reason rather than adding nothing.
    func testAnAdditionsExtensionsComeFromTheOneAdditionAndAnUnknownSwitchFails() throws {
        XCTAssertEqual(KindAddition.moreImages.id, "more-images")
        XCTAssertEqual(KindAddition.moreImages.kind, "image")
        XCTAssertEqual(KindAddition.moreImages.extensions, ["bmp", "gif", "heic", "heif", "tif", "tiff", "webp"])
        let catalog = KindCatalog([Self.kind("image", ["jpg", "jpeg", "png"], group: .images)],
                                  additions: [.moreImages])
        XCTAssertEqual(try catalog.extensions(addedBy: "more-images"), KindAddition.moreImages.extensions)
        XCTAssertThrowsError(try catalog.extensions(addedBy: "more-imagez")) { error in
            XCTAssertEqual(error.localizedDescription, "No kind addition answers to “more-imagez”, so its plugin would add no file types.")
        }
        XCTAssertThrowsError(try KindCatalog([]).extensions(addedBy: "more-images"))
    }

    /// One function answers what a file is shown as: an addition that is off first, then a kind whose viewer is off
    /// falls back, until a viewer that is on or a kind with no fallback.
    func testResolveAppliesAnAdditionThenEachFallback() {
        let catalog = KindCatalog([
            Self.kind("image", ["png"], scanned: true, group: .images),
            Self.kind("pdf", ["pdf"], fallback: .file),
            Self.kind("notebook", ["ipynb"], fallback: "pdf")
        ], additions: [KindAddition(id: "more", kind: "image", extensions: ["webp"])])
        let webp = catalog.facts(forExtension: "webp")
        XCTAssertEqual(catalog.resolve(webp, additionIsOn: { _ in true }), webp)
        XCTAssertEqual(catalog.resolve(webp, additionIsOn: { _ in false }).id, .file)
        let notebook = catalog.facts(forExtension: "ipynb")
        XCTAssertEqual(catalog.resolve(notebook, additionIsOn: { _ in true }, viewerIsOn: { $0 != "notebook" }).id, "pdf")
        XCTAssertEqual(catalog.resolve(notebook, additionIsOn: { _ in true }, viewerIsOn: { $0 == .file }).id, .file)
        XCTAssertEqual(catalog.resolve(notebook, additionIsOn: { _ in true }, viewerIsOn: { _ in false }).id, .file,
                       "a kind with no fallback stays as it is")
        XCTAssertTrue(catalog.facts(forExtension: "png") === catalog.facts(forExtension: "PNG"), "facts are made once")
    }

    private struct Contributing: Feature {
        let id: String
        @Contribute(ReaderKeys.TypingFields.self) var fields
        func run(_ context: FeatureContext) async throws {
            try fields.add(TypingFieldEntry(TypingField(identifier: id, leavesOn: [])))
        }
    }

    /// ReaderCore's keys are the kernel's: an entry lives as long as the feature that gave it, a second of the same id
    /// in one place fails its feature, and an entry named by an open identifier is given under that identifier.
    func testAContributionLivesAsLongAsItsFeatureAndASecondOfTheSameIdIsRefused() async throws {
        let runtime = FeatureRuntime()
        let fields = runtime.contributions(ReaderKeys.TypingFields.self)
        try runtime.set([
            FeatureNode("a") { Contributing(id: "sample") },
            FeatureNode("b") { Contributing(id: "sample") }
        ])
        await runtime.settled()
        XCTAssertEqual(fields.entries.map(\.id), ["sample"])
        XCTAssertEqual(Set(fields.all.map(\.contributor)).count, 1)
        let failed = runtime.statuses.filter { if case .failed = $0.phase { true } else { false } }
        XCTAssertEqual(failed.count, 1, "the second contribution of one id fails its feature")
        try runtime.set([])
        await runtime.settled()
        XCTAssertEqual(fields.entries.map(\.id), [], "the entry leaves with its feature")
        _ = await runtime.shutdown()
    }

    /// Search text sources are each place's own: a realm that isolates the key does not see the root's.
    func testSearchTextSourcesAreNotInherited() {
        XCTAssertFalse(ReaderKeys.SearchTextSources.inherits)
        XCTAssertTrue(ReaderKeys.FileActions.inherits)
    }
}
