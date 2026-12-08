import PreviewSupport
import XCTest

/// The words both apps use for a copy from a host and a folder that fails to open (Tasks 109 and 117).
final class TransferProgressTests: XCTestCase {
    func testACopySaysItsPercentageAndBytes() {
        XCTAssertEqual(TransferProgress.describe(512, of: 1_024), "50% · 512 bytes of 1 KB")
        XCTAssertEqual(TransferProgress.describe(1_024, of: 1_024), "99% · 1 KB of 1 KB", "Held at 99 until the copy ends")
        XCTAssertEqual(TransferProgress.describe(4_096, of: nil), "4 KB", "A folder has no total")
        XCTAssertEqual(TransferProgress.describe(0, of: 0), "Zero KB of Zero KB")
        XCTAssertEqual(TransferProgress.loadingVideo, "Loading video…")
    }

    func testAFolderThatFailsUsesTheRemoteFilesWindowsWords() {
        XCTAssertEqual(
            [RemoteFolderFailure.title, RemoteFolderFailure.retry, RemoteFolderFailure.removeFromRecents,
             RemoteFolderFailure.dismiss],
            ["Remote folder unavailable", "Retry", "Remove from Recents", "Dismiss"])
    }
}
