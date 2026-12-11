# Task 117 verification — The mobile app gets what Task 109 brought to RelayBar

Branch `feat/mobile-task-109-parity`, 2026-12-08. Everything ran off screen on a Mac: Swift package tests, the loopback OpenSSH fixture of the mobile tests, and the mobile `ScreenGallery`. No device or simulator was used, nothing was installed, archived or published, and no live host was used. Every line below that needs a person's tap on an iPhone or iPad is open in the [mobile device checklist](mobile-device-checklist.md).

## Items

| Item | What proves it | Unproven |
|---|---|---|
| 1 A link the reader will not open shows a notice in RelayBar's words | `RemoteFilesParityTests.aLinkTheReaderWillNotOpenSaysWhy` (how each link is taken; on the fixture a file beside the page opens, and a missing file, a folder and the reserved folder give “Link Not Opened: “…””); `ReaderLinkNoticeTests` for the shared words; pictures `LinkNotice`, `PadLinkNotice` | A real tap in WebKit on iOS, the seven-second timeout and the VoiceOver announcement. To give a link the notice only when the reader does not open it, mobile now also does what RelayBar does with the rest: a jump within the page scrolls, HTTP, HTTPS and email links go to the system, and a link to a file beside the page opens it. |
| 2 A video being downloaded shows its percentage and bytes, and Cancel | `RemoteFilesParityTests.aVideoBeingDownloadedSaysHowFarAndCanBeCancelled` (a 3 MiB copy over the fixture reports “33% · 1 MB of 3.1 MB” … “99% …”; cancelling after the first step stops it and leaves no file); `TransferProgressTests`; pictures `VideoDownload`, `PadVideoDownload` | The strip under a playing `VideoPlayer`, the background continued-processing task and Cancel tapped on a device. The pictures show the stage colour where the player would be. |
| 3 A folder that fails offers a way to remove it and a way back beside Retry | `RemoteFilesParityTests.aFolderThatFailsOffersRetryUnpinAndDismiss` (a missing folder over the fixture gives “No such file or folder.”, Retry lists it once it exists, Unpin removes the place, Dismiss on iPad goes back to the folder before, then Start); pictures `FolderFailed`, `PadFolderFailed` | Taps on a device. Mobile keeps no recent folders, so a folder never comes from the recents; its remembered folders are Places, and Unpin stands where RelayBar offers Remove from Recents. The phone's Dismiss uses the navigation stack's back, not covered by a test. |
| 4 Go to with a file's path opens its folder with the file on show; a failed path keeps what was typed and the reason | Before this task Go to opened the file alone and, on a failure, closed with the reason in a passing line and the typed path lost. `RemoteFilesParityTests.goToAFilesPathOpensItsFolderWithTheFileOnShow` (on the fixture a file gives its folder and the file, a folder gives the folder, a missing path gives “No such file or folder.”; the iPhone page stack and the iPad selection put the folder under the file, once); pictures `GoFailed`, `PadGoFailed` | That Go to stays open with the text after a failure is shown by the pictures and the code, not by a driven test. |

## Shared definitions

In `Packages/AppComposition`: `ReaderLinkNotice` (MarkdownRendering) for the link notices and the schemes handed to the system; `TransferProgress` (PreviewSupport) for “Loading video…” and the percentage line; `RemoteFolderFailure` (PreviewSupport) for “Remote folder unavailable”, Retry, Remove from Recents and Dismiss. RelayBar's `DocumentRenderer.refusedLinkNotice`, its missing-link notice, `FileTransfer.describe` and the failed-folder and video views now read these; the words they show are unchanged, as RelayBar's existing tests confirm.

## Pictures

`swift run --package-path Apps/RelayBarMobile ScreenGallery .build/task-117/pictures FolderFailed PadFolderFailed LinkNotice PadLinkNotice VideoDownload PadVideoDownload GoFailed PadGoFailed`, light and dark, 390 × 844 and 1376 × 1032, not committed. Looking at them found one fault, fixed before the run recorded here: the video strip's spinner drew as a prohibited sign through `ImageRenderer`, so those pictures are now drawn in the hidden hosting window as the folder pictures are.

## Runs

`./scripts/test.sh all` (warnings are errors), exit 0, no failures:

| Suite | Tests | Skipped |
|---|---:|---:|
| `scripts/tests` (Python) | 21 | 0 |
| Packages/RelayTransport (Swift Testing) | 47 | 0 |
| Packages/AppComposition: MarkdownRenderingTests, DocumentReviewTests, CompositionTests | 59 + 8 + 88 = 155 | 4 |
| Apps/RelayBar: RelayBarTests | 397 | 34 |
| Apps/Reader: ReaderKitTests | 398 | 13 |
| Apps/RelayBarMobile: MobileCoreTests (XCTest) and Swift Testing | 6 + 82 = 88 | 0 |
| Apps/RelayBarMobile: WebViewCheck | 11 checks passed | 0 |

The skipped tests are the opt-in ones (live host, footprint, pictures). `xcodebuild` built the RelayBarMobile scheme once for `generic/platform=iOS` without signing: succeeded; its derived data was deleted. `./scripts/test.sh parity`: 2 definitions, 36/36 fixture cases, 0 rows to fix. `git diff --check`: clean.
