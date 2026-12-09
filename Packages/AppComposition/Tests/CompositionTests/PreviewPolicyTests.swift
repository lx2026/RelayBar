import AssetGrouping
import Composition
import PreviewSupport
import ReaderCore
import XCTest

final class PreviewPolicyTests: XCTestCase {
    func testFileTypesAndImageChoice() {
        XCTAssertEqual(PreviewFileTypes.markdown, ["md", "markdown", "mdown", "mkd"])
        XCTAssertTrue(AssetCompanionNames.isDocument("notes.MKD"))
        XCTAssertEqual(PreviewFileTypes.html, ["html", "htm"])
        XCTAssertEqual(PreviewFileTypes.video, ["mp4", "mov", "m4v"])
        XCTAssertEqual(PreviewFileTypes.pdf, ["pdf"])
        XCTAssertEqual(PreviewLimits.pdf, 100 << 20)
        XCTAssertFalse(PreviewFileTypes.commentDocuments.contains("pdf"), "a PDF carries no comments")
        var choices = PluginChoices()
        func media(_ name: String) -> Bool {
            AssetCompanionNames.isMedia(name, media: PreviewFileTypes.coreImages.union(PreviewFileTypes.video)
                .union(choices.isEnabled(PreviewPlugins.moreImages) ? KindAddition.moreImages.extensions : []))
        }
        for name in ["a.jpeg", "a.jpg", "a.png", "a.bmp", "a.gif", "a.heic", "a.heif", "a.tif", "a.tiff", "a.webp"] {
            XCTAssertTrue(media(name), name)
        }
        choices.set(PreviewPlugins.moreImages, enabled: false)
        XCTAssertEqual(["a.jpg", "a.jpeg", "a.png", "a.webp", "a.heic", "a.gif"].filter(media), ["a.jpg", "a.jpeg", "a.png"])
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

    /// Two Unicode spellings of one name are two files on the host. A group, and what is deleted or archived with it,
    /// takes only its owner's own spelling; a name that starts with a combining mark groups as any other.
    func testCompanionsGroupByTheOwnersOwnBytes() {
        let composed = "/d/\u{e9}.png", decomposed = "/d/e\u{301}.png"
        XCTAssertEqual(composed, decomposed, "Swift compares these as one name")
        // Only the composed image is listed: its sidecar groups; the decomposed spelling's sidecar is another file.
        var groups = AssetCompanionNames.groups(media: [composed], files: [composed + ".json", decomposed + ".json", "/d/\u{e9}.txt", "/d/e\u{301}.txt"])
        XCTAssertEqual(groups.count, 1)
        XCTAssertTrue(groups[composed]?.elementsEqual([composed + ".json", "/d/\u{e9}.txt"]) { $0.utf8.elementsEqual($1.utf8) } == true)
        // Both spellings listed: neither owner takes either sidecar, so deleting one never deletes the other's.
        groups = AssetCompanionNames.groups(media: [composed, decomposed], files: [composed, decomposed, composed + ".json", decomposed + ".json"])
        XCTAssertTrue(groups.isEmpty)
        // A name that starts with a combining mark.
        let marked = "/d/\u{301}x.png"
        groups = AssetCompanionNames.groups(media: [marked], files: [marked + ".json", "/d/\u{301}x.txt"])
        XCTAssertEqual(groups[marked], [marked + ".json", "/d/\u{301}x.txt"])
        // An archive whose companion is spelled differently from its owner is not valid.
        XCTAssertFalse(AssetCompanionNames.validArchiveMembers([composed, decomposed + ".json"]))
        XCTAssertTrue(AssetCompanionNames.validArchiveMembers([composed, composed + ".json"]))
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
