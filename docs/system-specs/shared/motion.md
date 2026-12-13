# Motion

What loads or changes on screen moves from one state to the next instead of cutting, in RelayBar and the mobile app on iPhone and iPad ([Task 119](../../task-specs/119-what-loads-or-changes-moves-smoothly.md)). One definition, `Motion` in the `HouseStyle` module of `Packages/AppComposition`, holds the timings; changing a number there changes it in both apps and in the document page.

## Timings

| Name | Value | Used for |
|---|---|---|
| `Motion.state` | 0.12 s | A small change of state: selection, the Rendered/Source and Files/Icons switches, a host's chevron, Show All and Show Less, the start page's rows, Open Quickly's list height, a tunnel's status glyph, the popover's list giving way to its editor, and the leaving half of a fade |
| `Motion.content` | 0.18 s | Content replacing content, or appearing: a file's cross-fade, thumbnails, notices, Open Quickly, Go to and search, the Comment button and editor, the mark after Save |
| `Motion.space` | 0.24 s | A part that takes or gives up space: the find bar, the folders column, the details rail, "On this page", the operation strip, the error strip, an image's stage |
| `Motion.spinnerDelay` | 0.3 s | How long a load may take before its spinner shows |
| `Motion.rise` | 6 points | How far a floating part rises as it arrives |

What arrives eases out, what leaves eases in, and what moves or changes in place eases both ways (cubic Bézier 0.3, 0, 0.2, 1). There are no springs, no bounce, no overshoot and no shimmer. SwiftUI reads the curves as `Animation`s (`Motion.fade`, `Motion.movement`, `Motion.floating`, `Motion.appearing`), AppKit and UIKit as a `CAMediaTimingFunction` and a duration (`Motion.timing`, `Motion.fadeDuration`, `Motion.movementDuration`), and the page as `window.readerMotion`.

## Reduce Motion and the switch

`Motion.systemReducesMotion` is the only place either app reads the system's Reduce Motion. With it on, fades stay and nothing slides, rises or scrolls by itself: movement animations are nil, so a part that takes space appears or goes at once; floating parts only fade; the page scrolls at once. SwiftUI tracks changes to the motion settings. The Mac renderer and mobile review web views forward `Motion.didChangeNotification` to the current page in WebKit’s isolated client world. Reattaching a mobile reader also refreshes the page’s setting.

`Motion.setting` is the one switch: `system` (the default), `reduced`, `full`, or `off`. With `off` the app skips its own animations and the page neither scrolls smoothly nor fades its mark. System presentations still follow the device setting. The environment variable `RELAYBAR_MOTION` sets it at launch. Every test process turns it off when it prepares its quiet windows (`QuietWindow.prepareTestProcess`), the mobile screen gallery with it, and the interface check's copy of RelayBar starts with it off, so no picture catches a fade half done. A test of motion sets it back for itself.

## A file replacing another

`ContentSwap` decides what a viewer shows while a file loads. The name, kind and position in the top row change at once. What was on show stays until the new content can be drawn, and then the new content fades in over it in `Motion.content`. Only if the new content is not ready after `Motion.spinnerDelay` does the old content fade out and the spinner, with its progress line and Cancel where there is one, fade in. A quicker load never shows a spinner and never leaves the viewer empty. A failure stops keeping the old content.

- **Documents on the Mac.** The one web view keeps showing the page before. Just before the next page is asked for, the reader takes a picture of the page on show (`WKWebView.takeSnapshot`; it is answered in 2 to 4 ms, before the next page's load starts) and lays it over the web view, drawn at its own size from the top so a column that changes width does not stretch it. The renderer reports a page as drawn (`isShowing`) at its first animation frame after layout, or when it finishes loading, whichever comes first; until then the picture stays and the page cannot be clicked. A view that has no page before, such as the first document after an image, keeps the web view hidden until the page is drawn. "On this page" keeps its headings while the next page loads and fades to the new ones.
- **Images on the Mac.** The image before stays until the next is decoded; the new image fades in over it while the image before stays whole beneath, and the stage takes the new image's shape in `Motion.space` (at once with Reduce Motion). The incoming image fades in with its paper margins, including when a narrow portrait replaces a landscape. The previous image goes when the fade ends. A different file starts decoding immediately. Requests to sharpen the same file during a resize coalesce for 50 ms.
- **Video on the Mac.** The player fades in with its first frame, and "Loading video…" shows only after the wait. The picture before is not kept while a video loads.
- **Between kinds on the Mac.** When a document replaces an image, or an image a document, the file view first takes a picture of the viewer on show (`cacheDisplay`, with the page added from `takeSnapshot` when it was a document, a few milliseconds) and lays it over the place, then shows the viewer of the new kind beneath it. The picture fades out in `Motion.content` once the new viewer says through `contentSwap` that its page is drawn, its image decoded or its file failed, or after `Motion.spinnerDelay` if it has not, when the new viewer's own spinner takes over. The picture cannot be clicked. With motion off the new viewer is shown at once.
- **Expanded mobile workspace.** `HeldSwap` keeps the reader page before (documents and images) under the next until the next says it is drawn through `contentSwap`; then the next fades in over it. When another selection interrupts a load, the last drawn page stays in the stack. Hidden layers take neither clicks nor accessibility focus. A Markdown or text page says so once it is at its reading position, an HTML page once it has loaded, an image once decoded, a video and a failure at once. The mobile reader builds its top row from the file it has read, so on iPad the top row arrives with the content rather than at once.
- **Mobile Markdown.** A page is hidden until it has scrolled to its reading position and then fades in, on iPhone and iPad, so its top is never shown first.

## Parts of the window

Mac toolbar presses shrink only the icon to 92% and keep the pointer target in place. Hover fills and the tunnel row’s actions use the state fade. The start page switches to the library at the end of the outgoing animation. Reversing direction restores the visible page. Both apps use the same connecting arc, which stays still with Reduce Motion.

The compact reader outline uses a native sheet above the location bar. Custom bottom panels on mobile slide from the bottom over a separately fading shade. Reduce Motion keeps only opacity changes. A keyboard resize follows the system transition. Mobile reader, HTML and website loading indicators wait for the shared spinner delay. On supported iPhones the app enables the full display refresh range and leaves pacing to the system.

In an expanded mobile window, showing or hiding the sidebar and opening or closing a second pane use `Motion.space`. Reduce Motion removes the slide. Dragging the divider follows the finger without an easing curve. The transient offset stays in the view and the scene saves its fraction once on release.

- **Parts that take space** slide in `Motion.space` and the content beside them makes room with them: the find bar and the error strip slide down from the top row, the operation strip up from the bottom, the details rail and "On this page" in from the side. The folders column collapses through AppKit's own animator (`NSSplitViewItem`), never SwiftUI's, keeping its 224-point minimum; a second toggle during the slide is compared with what was last asked for, and the column ends where it was last asked to be. A notice above the operation strip moves up with it rather than jumping.
- **Parts that float** fade in rising `Motion.rise` and fade out quicker: notices, Open Quickly (its backdrop only fades), the mobile notice, Go to and search. The Comment button and the comment editor only fade, since their place follows the page.
- **Thumbnails** fade in as each arrives: in Icons a tile draws its picture with a growing alpha (a sharper copy of one on show replaces it at once); on mobile the row and card thumbnails.
- **The start page and the folder view** cannot both be alive without rebuilding the split view, so the one on show fades to the window's background in `Motion.state`, eased in, and the other fades in in `Motion.content`, eased out.

## In the page

`window.readerMotion` is `{smooth, fade}` in the reader's own script world. The scroll to a heading from "On this page" (and from the mobile outline) and to a comment's passage is smooth unless motion is reduced. Stepping through find matches leaves a match in view where it is and scrolls smoothly to one out of view; typing a query still brings the first match in at once. The mark after Save fades in over the plain mark in `Motion.content` on display frames, holds, and fades out within the same 1.2 s. A single timeout completes each ramp if a hidden window stops receiving frames. Cancelling clears both the pending frame and timeout. At full strength the mark uses the chosen tint.

## Left alone

Sheets, popovers, alerts, full screen and navigation pushes keep the system's motion. The Plugins map keeps its own motion and takes the shared timings. The folder tree and the search results are rebuilt whole and do not move row by row.
