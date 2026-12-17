# Verification

## Continuous integration

The [workflow](../../../.github/workflows/ci.yml) runs on pull requests, pushes to `main` and manual dispatch. A newer run for the same PR or ref supersedes the previous run. `./scripts/test.sh` runs all test stages locally. Use `./scripts/test.sh --stage NAME` for one stage from the [CI guide](../../designs/continuous-integration.md). The original focused commands below still include the script tests.

The job has a 35-minute limit after it starts. Each test step has a 15-minute limit. After 14 minutes the stage runner attempts a short sample of a descendant XCTest process, reports only test symbols and stops processes in the stage’s own session. The runner asks `pgrep` for short names owned by the current user and checks session membership with `getsid`. This includes workers in a separate process group after their launcher exits. The cleanup fixture keeps an unrelated session alive on a pipe through the final assertion. The summary records durations, available counts, the first error line and the last test reported on failure. An interrupted stage and a stage that never started have distinct results. The fake SSH master exits when the process that launched it disappears.

## Required checks

- Run `./scripts/test.sh relaybar` for the complete forwarding parser matrix, migration,
  typed-profile and group-tag validation, grouping and metadata-only mutation
  behavior, group lifecycle batching, control sequencing, rollback and
  timeout, runtime port mapping, socket refusal, retry, cancellation, browser
  URL behavior, login-item state mapping, bundle-about behavior, update-state
  mapping through the injected no-network boundary, the remote file service's
  connection reuse and cleanup, path/argument handling, listing parsing,
  upload byte progress and exact-path deletion, and the broker's requests from
  the reader's session. The shared Markdown compatibility pass and renderer
  limits are tested in `./scripts/test.sh shared`. Tests never read
  or change the real login-item registration and never start Sparkle.
- `./scripts/test.sh relaybar` runs both test targets of RelayBar's package,
  `RelayBarTests` and the reader's `ReaderKitTests`, in one process; a test
  that changes shared state (the house palette, standard defaults, the
  activation policy) restores it. `./scripts/test.sh reader` runs
  `ReaderKitTests` alone.
- Build the Xcode app target with complete Swift strict-concurrency checking and warnings treated as errors.
- Run `plutil -lint` against the application property list.
- Run `git diff --check` before committing.
- Tests for transient published UI state observe the required state transition
  and await a bounded expectation; they do not assume a short wall-clock sleep
  determines main-actor scheduling order.
- Retry coverage verifies saved limits including 0, exact SSH-master launch
  counts, exponential delay and cap, retained budgets across brief reconnects,
  reset after 60 stable seconds, manual restart, live limit changes, and stop
  cancellation. Fake SSH processes and an injected monotonic clock exercise
  these cases without deliberately triggering a server's connection ban.
  `SettingsWindowTests` verify that a typed retry limit reaches the store only
  when committed and is clamped into 0–100.
- `SettingsWindowTests` also verify that the Settings window is 480 points
  wide, follows its content's fitting height as rows appear while keeping its
  title bar in place, and closes on Command-W, Escape and Cancel.
  `VisualSnapshotHarness/testCaptureSettingsWindowSnapshots` captures the
  window's content in Aqua/Dark Aqua by default, with the Launch at Login
  approval note, with an update result, and with a deferred update and a
  three-digit retry limit; each
  capture must equal the content's fitting height and contain no scroll view.
  `PopoverPresentationTests` cover the popover header's summary and issue
  text, each row state's second-line detail and tooltip, the group header's
  single action, the contrast of the orange and red row text, and, with the
  legacy scroller put on the scroll views before they are shown and around
  `NSScroller.preferredScrollerStyleDidChangeNotification`, that the list's and
  the editor's scroll views return to the overlay scroller, span the full
  width and hold a document no wider than the viewport.
  `PopoverScrollingTests` hold the list and the editor, including long names,
  hosts, messages and field values and a hovered row, on the legacy scroller
  and back, and check that the document is exactly as wide as the clip view,
  that no wheel, swipe or direct scroll moves it sideways, and that every
  AppKit control sits between the balanced insets.
  `testCaptureSwitchboardPopoverSnapshots` captures the popover in Aqua/Dark
  Aqua: the mock's grouped list with every row state and one hovered row, the
  same list flat, six rows and two headers (asserting that all six rows are
  inside the viewport), the overflowing list at its top and bottom with scroll
  bars set to Always, the empty list, and the top of the new and edit profile
  editor. Point `RELAYBAR_SNAPSHOT_DIR` at `.build/task-067-design/popover/`
  to keep them with the task's other captures. The captures draw switches and
  prominent buttons inactive, because the test process is not the active app.
  `StatusItemGlyphTests` cover the menu-bar glyph's state, accessibility label,
  sizes and drawing, and `testCaptureStatusItemGlyphSnapshots` draws the three
  states on light and dark strips at actual size and enlarged.
- Tests never show a window, take focus or activate the test process. Every
  window RelayBar's and the shared package's tests make is a `QuietWindow`
  from `CompositionFixtures` (or, for Settings, `QuietSettingsWindow`, which
  adds the same rules to RelayBar's own Settings window): frames are moved far
  off every screen, the window is never key or main, ordering it in puts it
  behind everything, full screen is refused, and making one sets the process's
  activation policy to prohibited. The reader's tests use the same window
  through a subclass that only adds the reader's drawing stage timings; with it
  every picture the reader's snapshot tests write is pixel-identical to the
  pictures its earlier window of its own drew.
- Every panel, alert, sheet, menu or popover shown from code, Finder, a URL
  opening and another app go through one seam per app (`ScreenEffects`), whose
  live form refuses in a test process (`ScreenEffectRefusals`). A refusal is
  recorded and written to standard error, naming what was asked, and unit tests
  in each app verify the seam refuses live calls in a test process.
- The transport package's tests run inside one serialized Swift Testing suite
  (`RelayTransportSuite`), and both the transport and mobile test suites share
  `OpenSSHFixture` in RelayTransport's `OpenSSHTestServer` test-support library
  (under `TestSupport/`, never linked by an app). Wall-clock and hardware
  instruction performance budgets are opt-in behind `RELAYBAR_BENCH=1`, while
  correctness and cooperative-yield checks always run in CI. It waits for every
  process it starts through a termination handler, and stopping it gives the
  server three seconds, then kills it and reports a server that still will not
  exit. Each RelayBar test target waits through one helper per kind (`waitUntil`,
  and `assertEventually` in `RelayBarTests`), every call naming its own time
  limit, and test recorders shared across threads hold their values in the
  system's `OSAllocatedUnfairLock`.
- `HousePaletteTests` check every text token against the surfaces and fills it
  is drawn on, in both forms and both appearances, at 4.5:1 or more; that the
  paper form keeps the reader's values and the standard form follows macOS; that
  applying a form changes what the tokens draw and posts the change; and, in an
  off-screen window, that an AppKit view draws again and a SwiftUI view redraws
  in the new form without being made again, through Observation, also where
  the colour is read through a value's computed property in a `ForEach` and
  through a button style's default tint. RelayBar's `PluginTests` and the reader's
  `PaperAppearanceTests` switch Paper Appearance through each composition,
  check that no feature comes or goes, that the choice is stored and applied
  before the next launch's first window, that the reader draws exactly as before
  with the plugin on, that a Markdown page on show takes the new paper without
  loading again, and that a page made before a switch takes it when it loads. `VisualSnapshotHarness/testCaptureTask069PaperAppearanceSnapshots`
  writes the popover, profile editor, Settings and Plugins window
  with the plugin on and off in both appearances, and the reader's
  `PaperAppearanceTests/testWritesPaperAppearanceDocumentSnapshots` the
  Markdown page, when their snapshot folders are set.
- Deletion tests verify that the reader sends nothing during the five-second
  Undo window and that Undo, leaving the library and quitting prevent
  submission, and that a wait running when the window closes still sends its
  batch (`ClosingTheFileWindowTests`). The service's acknowledged, stale, rejected and
  unknown-outcome cases run against the fixture SFTP executable.
- Presentation coverage preserves full SSH/copy values while testing compact
  endpoint summaries, IPv6, allocated ports, and actionable rule-validation
  reasons.
- `./scripts/test.sh parity` reads the UX parity ledger: each behaviour table
  has exactly the columns Behaviour, RelayBar, Mobile, Where decided, Status
  and Direction, and it prints the definitions, the shared fixture cases and
  the rows to fix. `scripts/tests/test_parity.py` checks that shape and that
  the ledger has nothing to fix.

## The running interface

The files stage runs Pin Folder through the generated subfolder’s accessibility action. It checks that the row offers Unpin Folder, the shortcut appears once in Quick Open and the selection stays put. After Unpin Folder it checks the row offers Pin Folder again.

After minimizing the reader, the check waits for a restored, visible key window before posting the next shortcut. It still requires the menu action and the visible result. The power rows test the three session choices and open the Closed-Lid Mode review for the current system state. They cancel before requesting privileges and verify the sleep flag is unchanged.

A claim about a key, a menu, a click or what a window shows is proven only by a
row of `RelayBar --check-interface` run against the built or installed bundle,
or by the owner. A test in a window that is never shown, or one that reads that
a menu item has its key, does not prove it. A report says "unproven" for any
such claim no row has shown.

For Screen, run `swift test --package-path Packages/AppComposition --filter ServerViewersTests` and `swift test --package-path Apps/RelayBar --filter ScreenMicrophoneTests`. Set `DCV_SNAPSHOT_DIR` to an existing folder for offscreen light and dark toolbar pictures. The microphone fixture uses generated samples and a fake permission response. Record physical shortcut interception and remote app input separately in [Task 153](../../verification/153-screen-input-on-mac.md). On iPhone and iPad, run `ScreenFlowTests` and the VNC checks in `FolderInteractionTests`. [Task 147](../../verification/147-mobile-mac-user.md) distinguishes synthetic sign-in from a physical Mac session.

The installed interface check opens the DCV form from the live menu content inside a test window. It captures a generated HTTPS request using an injected opener. The check never contacts an EC2 instance. The desktop’s actual sign-in and display need a configured DCV server.

The installed `--check-remote-files` home step connects to a new address, lists home and checks that the host reached the temporary catalog. The interface driver checks the empty popover’s Browse Remote Files… action and the first responder in the reader’s host field. Mounted reader tests exercise keyboard selection and retry with a controlled host.

`--check-interface` ([Build and release](build-and-release.md#commands)) waits
for five minutes without keyboard or pointer use, then starts a copy of the
bundle under the identifier `com.lx2026.RelayBar.interface-check`, signed ad
hoc, with `HOME`, `CFFIXED_USER_HOME` and `TMPDIR` pointing into a new folder
and a library it writes there. The separate identifier is what keeps the copy
off the person's preferences: a fixed home moves files but not
`UserDefaults`, which macOS keeps under the bundle identifier. The copy uses no
update service and changes no login item. Its driver posts key and pointer
events to the copy's own queue, so they take the path a person's events take
from `NSApplication.sendEvent` on. A key event is made by the system from the
key code and modifiers, as a keyboard's is, so its characters follow the
current layout; a menu matches a shifted shortcut only on such an event. The
status item is clicked with a posted click first, then with one sent straight
through the app, and only then with the button's own click, which fails the
row; the copy's log says what each did. On macOS 27 none of the three shows
the popover: the menu bar is drawn by the system and its click reaches the app
through the status item's scene, not as an event. The rows that need the
popover are then printed as `skipped` with that reason, count as unproven,
and Remote Files… and Settings are asked for through the calls their buttons
make. What SwiftUI does when the popover closes is done directly instead: the
main menu it gave the app is set again, and the menu rows that follow must
find RelayBar's. The driver asks for no Accessibility
or Screen Recording permission, and it finds SwiftUI's controls through the
copy's own accessibility tree. Rows are judged by the main menu AppKit holds, the first
responder, the windows that are key and visible, and what the views show; a
key passes only when the menu reported sending its item's action and the window
showed the result. The points are: after the status item and Remote Files…
opened the window, with a folder open, after the popover was opened and closed
three times, after Settings (from the popover) and Plugins were asked for while
another app was in front, after another app came forward and RelayBar was
opened again by a reopen event, and, from [Task 110](../../task-specs/110-closing-the-file-window-keeps-the-reader.md),
with the window closed by ⌘W. The closed rows check that closing the window
leaves no Dock icon and keeps the reader; that Remote Files… brings it back
on the start page with the folder first and Return opens that folder as it
was left; that Source chosen before ⌘W is still chosen after it comes back;
that ⌘Z after it comes back undoes a Trash made before it closed (the
library's picture goes to the Trash and comes back); and that an export the
window closes on, closed as its red button closes it the moment the export
starts, finishes with the window closed and its notice is shown when the
window comes back. Source is chosen and the Trash and export are started by
the calls their controls make; the keys, Return and the window's coming back
are events. Hide Others, Quit, Cut, Copy, Paste and Paste
and Match Style are checked by their items, not pressed, because pressing them
would reach the person's other apps or pasteboard; the line says whether each
is enabled, which rightly depends on the focus. Undo and Redo while a comment
is typed are taken by the comment editor, which keeps its own undo, before the
menu; those rows pass on the effect with the editor focused and say so. The
menu rows also require the Help menu as the app's `helpMenu`, and the app
menu's Services item to open RelayBar's own services menu with AppKit's items
in it; the line also says what `servicesMenu` reads, which in the running app
is another, empty menu. A key row waits up to five seconds until its item can
be enabled and reports the item's state at the press; keys wait while the
window enters or leaves full screen, and the full-screen row passes only once
the window has entered it and fails while it is still in full screen after
leaving. Two rows try what a person might meet: ⇧⌘O pressed the moment the
window is key, and ⌘F in the full-screen viewer with the word typed at once.
Opening RelayBar again is asked by `/usr/bin/open` on the copy's own bundle,
another process, as the Dock asks, after Finder has been brought forward: a
copy that only deactivates itself stays the active app with no key window and
cannot make one key again. After undoing a Trash the check waits for the
"Restored" notice before it starts the export whose notice it reads next. A copy that crashes, ends without its
summary or leaves a stage out fails the run, and a line names the stages that
did not run. It refuses to start behind
a locked screen or with the display asleep, and stops with `interrupted` (exit
4) the moment the idle count falls. Exit 0 means no row failed; the last line
counts the rows skipped as unproven.

`InterfaceCheckTests` cover what needs no screen: the arguments, the idle
rule, the refusals, the copy's identifier, home and temporary folder, the
generated library, that only the copy's preferences domain is removed, the
closed rows' judgements on the reader driven off screen, how a run that ended
early is judged, and that a key row reports its item's state at the press.

## Product name

RelayBar is one app with the reader inside it. `ProductNameTests` is the one
check that nothing names the reader's earlier separate app:

- it lists every tracked path with `git ls-files` and reads every tracked file
  that is UTF-8 without a zero byte: the Mac and mobile sources, the shared
  packages, scripts, project files, property lists, the website and the
  documents. The name as a word or the start of an identifier, as an
  environment variable, or in a lowercase identifier fails it;
- one allowlist, `ProductNameTests.ProductName.records`, holds the records left
  as written: task specs, verification records, the earlier app's own records
  under `history/reader/docs` and the scripts that drew its mock (`history/reader/Scripts`), the changelog's
  released sections, the release guide's dated history, and the check's own
  file. Nothing in code, tests, resources or system specs is excepted: what the
  earlier app wrote on disks, on hosts and in defaults, and its identifiers,
  fail it like the name, the reserved folder's earlier name included where it
  stands in a path or a quoted name. The ordinary word and system names that
  hold it (frame rate, `frameRect`, `frame-src`) are not the name;
- with `RELAYBAR_BUILT_APP` set to a built `RelayBar.app` it also scans the
  bundle's file names, Info.plist values and string tables.

## Optional live check

`python3 scripts/verify-live-loopback.py` creates a disposable OpenSSH server on
127.0.0.1:2222, an HTTP target on port 8765, and isolated keys/configuration/known
hosts. The same server on port 2223 stands in for a host whose bash has no
`C.UTF-8` locale: it accepts `LANG` and `LC_*`, records the locale each session is
given, and prints bash's `setlocale` warning; its client configuration sends them as
macOS's `ssh_config` does. Ports 2222, 2223, 8765 and 9876 must be free. Run it as an ordinary macOS user;
it does not modify system SSH settings or the user's SSH files. It removes the
fixture and stops both servers, retaining logs under `.build/live-loopback-*`.
Pass `--output <new-directory>` to choose the evidence directory.

These opt-in tests exercise composed tunnel restart/traffic, literal SFTP names,
Archive/Restore and batch Delete, hard-link upload publication, approved POSIX
replacement, and real staged-upload cancellation during window withdrawal. A
client wrapper can withhold an actual successful SSH mutation response to verify
retirement after a remote commit without replay on reconnect. It does not change
the fixed remote helper or synthesize a server response. This controlled loopback
evidence supplements native-app and representative remote-host acceptance.

Set `RELAYBAR_LIVE_TEST=1` and `RELAYBAR_LIVE_SSH_HOST` to test a real SSH forward and HTTP response on local port 3000.

Set `RELAYBAR_FLEXIBLE_LIVE_TEST=1` with `RELAYBAR_LIVE_SSH_HOST` to verify that a real RelayBar-managed Local Unix listener reaches Running with the configured mode and is removed on stop.

Flexible-forwarding changes additionally require a live OpenSSH control workflow. Exercise Local SOCKS with client-side hostname delegation, Remote SOCKS with allowed and denied `PermitRemoteOpen` destinations, repeated remote port-`0` allocation, and each server-supported fixed TCP/Unix matrix. Record server-controlled `GatewayPorts` or Unix-socket limitations instead of silently skipping them.

Set `RELAYBAR_REMOTE_FILES_LIVE_TEST=1`, `RELAYBAR_LIVE_SSH_HOST`, and
`RELAYBAR_LIVE_REMOTE_PATH` to run the opt-in SFTP path test against a
real saved-server target. Add `RELAYBAR_LIVE_SSH_IDENTITY_FILE` when that saved
connection uses an explicit identity. Use `RELAYBAR_LIVE_REMOTE_EXPECT_NONEMPTY=1`
for a nonempty folder or `RELAYBAR_LIVE_REMOTE_EXPECT_FILE=1` for a nonempty
file, which the test fetches as the reader fetches an original.

Remote file changes should additionally exercise that server and path in the reader: nested navigation, Refresh, opening an image, a document and a video, Upload… (new name, approved replacement, Cancel during staging), Download Folder…, Export Exact Copy… of a file over 100 MiB, Delete with Undo (Undo, and a deletion that goes through), connection loss, closing the reader during a transfer, and representative failures. For transport-reuse changes, record cold initial-open and at least five warm uncached nested-folder timings against a genuinely high-latency server, and confirm the warm operations reuse one master without another key exchange or authentication.

Upload and deletion changes additionally use an isolated writable remote directory: record the server's exact hard-link and POSIX-rename advertisements; verify a hard-link target race, an unsupported extension, master loss, a stale replacement before deletion, permission denial, literal metacharacter names, and excluded directory and link cases. Use unique test names and remove only those exact names. Never use production data as a deletion fixture, and never treat a skipped or unreachable live target as passing live evidence.

Start a DEBUG build with `--preview-window --flexible-forwarding-preview` to review rule-aware profile rows and the editor without reading or changing the user's saved profiles. Review add, type switching, duplicate, reorder, remove, automatic ports, Unix fields, exposure warnings, reverse-SOCKS policy, scrolling, keyboard focus, and accessibility labels in light and dark appearance.

Start a DEBUG build with `--preview-window --grouping-preview <scenario>` to review saved-profile grouping without reading or changing the user's saved profiles. Supported scenarios are `empty`, `zero-tag`, `all-untagged`, `one-bucket`, `mixed`, `all-tagged`, `long-tag`, and `many-sections`. Review the flat-list threshold, section order, Ungrouped placement, long-label truncation, scrolling, picker and row-menu parity, inline Return/Escape behavior, rename, ungroup-all, the single Start All or Stop All action, menu-only Restart All, keyboard focus, and accessibility labels in light and dark appearance. The Task 038 offscreen matrix additionally captures stopped, active, mixed, and long-name group headers at 380 × 440 so state enablement and horizontal containment are deterministic without creating SSH processes.

Homebrew lifecycle changes require two real cask-managed upgrades from a
previous-version fixture whose installed receipt contains the current quit
directive: one while RelayBar is running and one while it is stopped.
For the running case, record the old process exit, new process identity,
relaunch count, installed version/build, immutable release checksum, signature,
stapler, and Gatekeeper evidence. For the stopped case, confirm the upgrade
does not launch RelayBar. Hash preferences and inventory Application Support
before and after both paths; the cask must preserve them. Separately exercise a
legacy receipt without the directive and record that Homebrew cannot apply a
new uninstall artifact retroactively; do not count that transition as a pass.

Launch at Login changes require a signed packaged build verified manually for enable, login relaunch as the menu-bar-only app with every saved profile stopped, disable without quitting the running app, and state synchronization after changes made directly in System Settings. Use the offscreen snapshot harness for the Settings window and its approval-required note in light and dark appearance.

Markdown changes should exercise a local fixture in light and dark appearance for GFM, properties, callouts, code highlighting/copy, math, footnotes, blocked images/embeds, wiki links, inert tags, Mermaid source, raw HTML, keyboard return, and accessibility reading order.

Changes to bundled renderer resources should build the Xcode app in Debug and Release, verify that Highlighter retains only its formatter and the `github`/`github-dark` themes, verify that SwiftMath retains only Latin Modern metrics/font and licenses, record the Release app and executable sizes, match the stripped executable to its dSYM UUID, and exercise the affected renderer in the native fixture.

Release changes should additionally verify the code signature and notarized app with the scripts in [Build and release](build-and-release.md).

Updater changes additionally require `scripts/verify-update-feed.sh`, nested
Sparkle signature inspection, and a staged prior-to-newer production-equivalent
flow. Exercise manual and opted-in scheduled checks, current/offline/malformed/
bad-signature/missing-archive/downgrade cases, active-tunnel proceed and defer,
preference preservation, relaunch, and Homebrew install/update/uninstall. Feed,
release, and cask publication remain deployment actions requiring approval.
Before publication, use `scripts/stage-private-update.sh` and the guarded
loopback maintainer feed to exercise the signed prior-to-newer flow without a
public asset. Verify that a manual check fetches once, presents the standard
Sparkle UI, installs the newer notarized build, and restores the prior build
after the rehearsal. Use macOS UI automation where it can
observe and operate the installed app; record any unautomated acceptance item
in Task 032 rather than treating it as completed.
