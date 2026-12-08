# Task 119 verification — What loads or changes on screen moves smoothly

Branch `feat/smooth-motion`, 2026-12-08. Everything ran off screen on a Mac: Swift package tests in hidden windows, frames drawn with `cacheDisplay` and pages pictured with `WKWebView.takeSnapshot`, the mobile `ScreenGallery`, and a build of the mobile app for the iOS SDK without signing. No device or simulator was used. Nothing was installed, notarized or published, and no live host was used: the remote timings use an in-process document fixture, not SSH. The installed app's interface check was not run here; another builder runs it on the installed app.

## Work items

| Item | Done | What proves it | Unproven |
|---|---|---|---|
| 1 One definition | Yes | `Motion` and `ContentSwap` in `Packages/AppComposition/Sources/HouseStyle`; `MotionTests` (timings, curves, Reduce Motion keeps fades and drops movement, the switch, the page's values); the Plugins map, the mobile plugin switch, the tunnel ring and glyph and the popover's editor take their numbers from it | Reduce Motion turned on in System Settings or on a device; the tests set the reading directly |
| 2 A file replaces another | Yes on the Mac for documents, images and a change of kind; partly for video and on mobile | `DocumentPreviewTests` (the page before stays until the next is drawn, locally and from a fixture host; the page learns how the app moves); `MotionTests` (a quick load never shows a spinner and keeps the old content; a slow one shows the spinner after the wait); `MotionFrameTests.testTheFileBeforeStaysUntilTheNextIsReady` (an image never leaves its place empty while the next decodes, a document replacing an image keeps the image until the page is ready); strips below | Video keeps no frame before: its player fades in and "Loading video…" waits 0.3 s. On iPad the top row arrives with the content, because the mobile reader builds it from the file it has read. iPhone opens a file with a navigation push, which keeps the system's motion. A mobile Markdown page is hidden until it is at its reading position, then fades in. |
| 3 Thumbnails fade in | Yes | `ThumbnailCard.pictureOpacity` through AppKit's animator; mobile thumbnails and iPad cards use `Motion.appearing` | Not caught in a frame strip: the fade runs in Core Animation, which `cacheDisplay` does not draw |
| 4 Parts that take space slide | Yes | Strips for the find bar and the folders column; `MotionFrameTests` checks the folders column comes back after a toggle within its slide | The details rail, "On this page", the operation strip and the error strip are not in a strip |
| 5 Parts that float fade with a small rise | Yes | Notice strip; Open Quickly, Go to and search overlays use `Motion.floating`; the Comment button and editor fade only | Open Quickly and the mobile overlays are not in a strip |
| 6 Small changes of state | Yes | Code: selection, the two switches, the host chevron, start page rows, Open Quickly's list height, the tunnel glyph, the popover's list and editor | Not in a strip; hover is the system's |
| 7 Start page and folder view | Yes, through the background | `ReaderRootView.swapPage`: out in 0.12 s, in in 0.18 s; at once with motion off | Not in a strip |
| 8 In the page | Yes | `DocumentPreviewTests.testThePageLearnsHowTheAppMoves`; the find, comments and outline scripts read `readerMotion` | Smooth scrolling itself is WebKit's and is not measured |
| 9 Reduce Motion | Yes | `MotionTests`; Reduce Motion strips below; the page script gets `smooth:false` | Real Reduce Motion on this Mac or a device |
| 10 Tests and the check | Yes | `QuietWindow.prepareTestProcess()` sets `Motion.setting = .off` for every test process and the mobile gallery; the interface check's copy sets it in `RelayBarApp.swift` | The interface check on the installed app |
| 11 Records | Yes | [Motion](../system-specs/shared/motion.md), rows in [UX parity](../system-specs/shared/ux-parity.md) and [reader behaviours](../system-specs/shared/reader-behaviours.md), four rows in the [mobile device checklist](mobile-device-checklist.md) | — |

What was left out on purpose: with Reduce Motion a part that takes space appears or goes at once, without a fade, so that the page beside it never slides. The folder tree and the search results are rebuilt whole and do not animate row by row.

## Frames

`MotionFrameTests.testRecordTheReadersMotion`, opted in with `MOTION_FRAMES_DIR`, draws the reader's window (1100 × 680 points) in a hidden window every 30 ms from the moment of the change. The main thread is busy for up to about 150 ms at some changes, so frames are sometimes further apart. Rows: full motion light and dark, then Reduce Motion light and dark. Each frame is labelled with its time from the change.

How the page gets into a frame: `cacheDisplay` draws everything but the web page. The recorder pictures the page with WebKit and lays it in only where the frame shows bare paper, so whatever is drawn over the page stays on top: a notice, or the picture of the page before that the reader holds during a swap. With a named target page, the page before is laid in until the renderer reports the target drawn; the new page is then laid in rising over 0.18 s on the arriving curve. That curve is the reader's own, but in these strips it is applied from the measured moment the page was drawn, not read from the screen.

A local document replacing another: no empty frame and no spinner. The page before stays until the next is drawn, then they cross-fade.

![Document replacing document](assets/119-motion/document-replaces-document.png)

An image replacing an image: the image before stays whole, the next fades in over it, and the stage takes the new shape.

![Image replacing image](assets/119-motion/image-replaces-image.png)

A document replacing an image, and an image replacing a document: a picture of the viewer before stays until the new one is ready, or for 0.3 s, then fades.

![Document replacing image](assets/119-motion/document-replaces-image.png)

![Image replacing document](assets/119-motion/image-replaces-document.png)

The find bar opening, a notice arriving, and the folders column closing:

![Find bar](assets/119-motion/find-bar.png)

![Notice](assets/119-motion/notice.png)

![Folders column](assets/119-motion/folders-column.png)

The strips show three faults that were fixed before this record:

- an image vanished as soon as the next one decoded, leaving the paper behind while the next faded in;
- a change of kind left the place empty until the new viewer was ready;
- the folders column could stay hidden after being hidden and shown again during its slide.

In the hidden window, AppKit's slide of the folders column runs late and unevenly: in some rows the column is still open at the last frame. That is why the folders strip has few frames, and why the slide itself is unproven on a screen.

Reduce Motion: the find bar, the notice and the folders column change place in a single frame, and swaps only change opacity.

## Selection to first content

Measured off screen by `DocumentPreviewTests.measureSwap`, five runs each. "Before" is when the page was committed, which is when the page used to be revealed; the spinner showed at once. "After" is when the new page is drawn and starts to fade in.

| File | Before | After |
|---|---|---|
| Local Markdown | 27.3 to 35.2 ms | committed 27 to 31 ms, drawn 28.7 to 31.9 ms |
| Fixture host (in process, not SSH) | 3.3 to 6.2 ms | committed 2 to 7 ms, drawn 3 to 17 ms |
| Slow fixture host (600 ms) | 606 ms, spinner from the start | committed 605 to 613 ms, drawn about 1 ms later; spinner after 300 ms |

The picture of the page before takes 2 to 4 ms and is always answered before the next page commits. With the window off screen WebKit is not throttled, so the drawn time is its first animation frame after layout. On a screen that frame waits for the next display refresh, up to about 8 ms on a 120 Hz display. The cross-fade adds 0.18 s of motion after the content is drawn but does not delay it.

## Pictures that changed

For RelayBar and the reader, the opt-in picture tests ran on the commit before this task's code and again on the finished branch: the reader, RelayBar and the shared package's picture tests, light and dark. The sources were swapped back for the first run and restored afterwards. 101 pictures exist in both runs; 78 are identical pixel for pixel.

- The reader's 090 scanning and skipped-notice pictures, and the comments list: only temporary folder names and times that differ from run to run.
- The popover's tunnel ring (ten pictures, about 20 by 20 points): the ring now stands still at one angle, because motion is off in tests, where before it was caught at whatever angle it had reached.
- The Plugins map beside the open reader: a few hundred pixels of the map's lines, as the map no longer animates in tests.
- `comment-smallest-light-3-saved`: in that one run the mark on the saved passage was missing. Two reruns of `CommentFlowSnapshotTests` on the finished branch drew it in all four sizes and appearances, with the same pixel count as before. The test waits a fixed 1.5 s after Save, and the full run was sharing the Mac with another builder's tests. The pre-task run of the reader's pictures also hung once at 0% CPU and was stopped after 27 minutes, so its later pictures are missing from the comparison.

For the mobile app, `ScreenGallery` drew all 196 pictures from the mobile and shared sources before this task and again after. 177 are identical. Of the rest, 16 differ only in run-to-run values: device keys, host identifiers and "last read" times. In three dark pictures the Markdown page's inline image was missing in the full run: `CommentsEmpty`, `LinkNotice` and `Outline`. Two runs of just those pictures drew it, light and dark. The gallery waits a fixed 0.3 s before its picture, and this is the same race under load as above. The Mac start page's turning chevron and the mobile image page's new layer draw the same as before at rest.

## Runs

`./scripts/test.sh all` (warnings are errors) on the final branch, exit 0, no failures:

| Suite | Tests | Skipped |
|---|---:|---:|
| `scripts/tests` (Python) | 21 | 0 |
| Packages/RelayTransport (Swift Testing) | 47 | 0 |
| Packages/AppComposition: MarkdownRenderingTests, DocumentReviewTests, CompositionTests | 59 + 8 + 99 = 166 | 4 |
| Apps/RelayBar: RelayBarTests, ReaderKitTests | 398 + 404 = 802 | 48 |
| Apps/RelayBarMobile: MobileCoreTests (XCTest), Swift Testing | 6 + 84 = 90 | 0 |
| Apps/RelayBarMobile `WebViewCheck` | every check PASS | — |

New tests: `MotionTests` (10, CompositionTests), `DocumentPreviewTests` (three swap and page tests), and `MotionFrameTests.testTheFileBeforeStaysUntilTheNextIsReady`. With the two image and change-of-kind fixes taken out, the last one fails: the place goes empty while the next image decodes, and the image does not stay while the document is prepared. Its check of the folders column passed even without that fix, so the folders fix rests on the strips and the code. The opt-in recorder `MotionFrameTests.testRecordTheReadersMotion` is skipped unless `MOTION_FRAMES_DIR` is set.

An earlier full run, with the picture switches set, also passed except for `ReaderHostTests.testTheKeeperPutsRelayBarsMenuBackWhateverReplacesIt` (the Services menu was not yet RelayBar's). That test passed alone and in two runs of all of RelayBarTests, and it passed in the final run. That run, the first, failed once in `ProductNameTests`: the recorder used the earlier app's name in identifiers. They were renamed. Its pictures are the "after" set above. Every change since then acts only while motion is on, and the picture tests run with motion off.

`./scripts/test.sh parity`: 48 ledger rows, 0 to fix, 36/36 shared fixture cases. `git diff --check` is clean. The mobile app builds for the iOS SDK without signing (`xcodebuild … -sdk iphoneos CODE_SIGNING_ALLOWED=NO build`: BUILD SUCCEEDED).

## Unproven

- Everything on a screen: smoothness, dropped frames and the first paint on a real display; the strips are drawn off screen.
- The installed app's interface check, and the owner opening files in the installed app.
- Real Reduce Motion in System Settings and on iPhone and iPad.
- The four Task 119 rows in the [mobile device checklist](mobile-device-checklist.md).
- A slow remote document and thumbnails arriving are not in a strip. Their behaviour rests on the tests named above and on the code.
- The mobile motion is not in a strip. The gallery draws still pictures with motion off, and the device rows cover it.
- Live SSH: only the in-process fixture was used.
