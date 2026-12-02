# Task 094 verification

The task is active. Two installed-app checks belong to the owner.

| Acceptance | Evidence |
|---|---|
| Library search glyph and text in both appearances, focused and unfocused | **Owner check pending.** The off-screen geometry test sets the library column to its 200-point minimum. For both fields it checks empty and populated text, the control frames and the focused field editor’s visible rectangle in both appearances. |
| Open a file three unexpanded folders down | The local palette keyboard test types `rpmd` and presses Return. The v7 client fixture opens a file in an unlisted third-level remote folder by its row. The live loopback helper returns that depth over SSH. |
| Empty field, recent files and local and linked folders | Store tests check order, missing files, persisted history, selecting local and remote libraries and entering a subfolder. Choosing the system folder action constructs an NSOpenPanel configured for directories only. Its modal response is intercepted in the test. |
| Literal ahead of ordered-letter match | Shared fixtures and a real local library put `rpmd.md` above `report.md`. Fixtures check ranks and original-character emphasis, including case-fold expansion. |
| Shortcut isolation and Backspace after dismissal | **Owner check pending.** Off-screen tests exercise the typing guard, field delegate, focus restoration and keyboard monitor. |
| Limited host library | The fixed helper walks a fixture with over 20,000 regular files, returns eligible paths within the cap and reports the file limit. Smaller injected limits cover directories and encoded output. |
| Earlier v7 RelayBar | The peer fixture advertises search and comments only. It browses, finds and opens a host text hit, saves a comment across a conflict, and displays the palette update instruction. |
| Suite, parity and whitespace | See the run results below. |

Screenshots are local artifacts in `Apps/Frame/.build/task094/`. The palette snapshots cover empty, typing, no matches, indexing and an older linked peer. The field snapshots show the library and document fields together. All use an off-screen window.

The compressed helper uses the existing SSH control connection. The disposable loopback fixture exercised names, search and comment operations and removed its files and listeners after the run.

## Reproduction

From the repository root, the full suite used the installed Python with Pillow and wrote the gallery beside Frame’s build products.

```sh
FRAME_HELPER_PYTHON="$(command -v python3)" FRAME_SNAPSHOT_DIR="$PWD/Apps/Frame/.build/task094" ./scripts/test.sh all
./scripts/test.sh parity
git diff --check
python3 scripts/verify-live-loopback.py --output .build/task094/loopback-final
```

The helper command measured 14,327 UTF-8 bytes. In the full-size file fixture, 20,000 regular files were visited, including a companion. The reply retained 19,999 primary files with matching timestamps and a limit notice. The compressed command also passed the real loopback transport test.

## Corrections during verification

- The library field’s Escape handler originally cleared the query before the native editor updated. It now clears the editor synchronously.
- At minimum width the focused AppKit editor extended into the five-point layout gap. The glyph and the editor’s visible rectangle touched. Increasing the layout gap to nine points passed the strict separation assertions.
- The broker fixture initially rejected the new helper action. The updated fixture verifies the connection-owned grant and checks that a caller-supplied root cannot redirect the names walk.
- A mobile WebKit fixture sampled the view title immediately after navigation. Instrumented runs observed an empty title at `didFinish` even when the document title was correct and the response was HTTP 200. The fixture now checks both titles, successful HTTP status and an invisible window, allowing the view title notification to arrive.

## Run results

| Final full run | Passed | Failed | Skipped |
|---|---:|---:|---:|
| Python script tests | 17 | 0 | 0 |
| Transport | 46 | 0 | 0 |
| Shared composition and Markdown rendering | 122 | 0 | 4 |
| RelayBar | 445 | 0 | 35 |
| Frame | 324 | 0 | 1 |
| Mobile | 64 | 0 | 0 |
| WebKit and passive listener assertions | 11 | 0 | 0 |
| Total | 1,029 | 0 | 40 |

The 100,000-name Quick Open test measured a longest main-actor gap of 6.4 ms. Parity reported 36/36 shared fixture cases and zero rows to fix. The whitespace check passed.

After correction, Escape passed five runs, field geometry four, and the connection-owned grant test two. The final title-timing instrumentation passed three standalone runs and the full suite. Each observed an empty view title at navigation completion. The loopback suite passed twice, seven tests per run. The final focused Frame run passed all seventeen tests with no skips.

```sh
FRAME_SNAPSHOT_DIR="$PWD/Apps/Frame/.build/task094" swift test --package-path Apps/Frame -Xswiftc -warnings-as-errors --filter "QuickOpen|SearchViewTests|RemoteReviewTests|testRemoteResultsSnapshot|WindowReopenTests"
python3 Apps/RelayBarMobile/Tests/WebFixtures/private_tls.py swift run --package-path Apps/RelayBarMobile WebViewCheck
```

## Local bundles

Both repository builds passed strict, deep Developer ID verification. RelayBar contains arm64 and x86_64. Frame contains arm64 only. Preflight caught a stale build 33 in RelayBar’s packaging plist before installation. The corrected plist passed all 17 packaging tests and the rebuilt bundle reported build 34.

RelayBar 2.0.0 (34) finished its background launch from Applications. Its prior build 33 and Frame build 29 were copied into `.build/app-backups/`, signature-checked and compared against the installed executables. Frame 29 remained running after normal quit requests with 30-second and 150-second waits. After the owner saved their work and authorized a force-quit, the installer swapped in Frame 2.0.0 (30) and launched it with `open -g /Applications/Frame.app`. The installed arm64 executable passed strict, deep Developer ID verification. Frame finished launching and both processes were confirmed running from Applications.
