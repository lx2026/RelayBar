import AssetGrouping
import Composition
import PreviewSupport
import XCTest

final class PreviewPolicyTests: XCTestCase {
    func testFileTypesAndImageChoice() {
        XCTAssertEqual(PreviewFileTypes.markdown, ["md", "markdown", "mdown", "mkd"])
        XCTAssertTrue(AssetCompanionNames.isDocument("notes.MKD"))
        XCTAssertEqual(PreviewFileTypes.html, ["html", "htm"])
        XCTAssertEqual(PreviewFileTypes.video, ["mp4", "mov", "m4v"])
        var choices = PluginChoices()
        func images() -> Set<String> {
            PreviewFileTypes.images(extended: choices.isEnabled(PreviewPlugins.moreImages))
        }
        XCTAssertEqual(images(), ["jpeg", "jpg", "png", "bmp", "gif", "heic", "heif", "tif", "tiff", "webp"])
        choices.set(PreviewPlugins.moreImages, enabled: false)
        XCTAssertEqual(images(), ["jpg", "jpeg", "png"])
    }

    func testRecursiveScansShareOneListOfSkippedFolderNames() {
        XCTAssertEqual(SkippedFolders.names, ["node_modules", "__pycache__", "venv", "env", "site-packages", "build",
                                              "dist", "target", "DerivedData", "Pods"])
        XCTAssertTrue(SkippedFolders.contains("node_modules"))
        XCTAssertTrue(SkippedFolders.contains("Pods"[...]))
        XCTAssertFalse(SkippedFolders.contains("Node_Modules"), "Names match exactly, as on a case-sensitive host")
        XCTAssertFalse(SkippedFolders.contains("builds"))
    }

    func testVersionOneArchiveCompanionsKeepTheirMembership() {
        XCTAssertTrue(AssetCompanionNames.validArchiveMembers(["a.jpg", "a.webp", "a.mkd"]))
        XCTAssertFalse(AssetCompanionNames.validArchiveMembers(["a.jpg", "a.png"]))
        XCTAssertFalse(AssetCompanionNames.validArchiveMembers(["a.jpg", "other/a.webp"]))
    }

    func testCompanionLimitCountsUnicodeScalarsLikeTheRemoteHelper() {
        var remaining = 2
        XCTAssertEqual(PreviewLimits.companionText("e\u{301}!", remaining: &remaining), "e\u{301}")
        XCTAssertEqual(remaining, 0)
    }

    func testPreviewLimits() {
        XCTAssertEqual(PreviewLimits.document, 10 << 20)
        XCTAssertEqual(PreviewLimits.asset, 32 << 20)
        XCTAssertEqual(PreviewLimits.page, 64 << 20)
        XCTAssertEqual(PreviewLimits.requests, 128)
        XCTAssertEqual(PreviewLimits.original, 100 << 20)
        XCTAssertEqual(PreviewLimits.video, 512 << 20)
        XCTAssertEqual(PreviewLimits.original(named: "take.MOV"), 512 << 20)
        XCTAssertEqual(PreviewLimits.original(named: "clip.m4v"), 512 << 20)
        XCTAssertEqual(PreviewLimits.original(named: "photo.png"), 100 << 20)
        XCTAssertEqual(PreviewLimits.original(named: "notes"), 100 << 20)
        XCTAssertEqual(PreviewLimits.entries, 10_000)
        XCTAssertEqual(PreviewLimits.companions, 32)
        XCTAssertEqual(PreviewLimits.companionBytes, 2 << 20)
        XCTAssertEqual(PreviewLimits.companionCharacters, 256_000)
    }
}
