# Task Specifications

Task specs are executable delivery contracts. Active specs live directly in this directory. Deferred proposals live under [`backlog/`](backlog/), and accepted specs move to [`archive/`](archive/).

## Required structure

Each new task should define:

- the intended outcome;
- the current authorities and constraints;
- what is included and excluded;
- the required work;
- observable acceptance checks;
- completion artifacts and explicitly deferred work.

Keep requirements in one place and keep future ideas outside the current acceptance boundary.
Application UI work also follows the
[RelayBar Interface Principles](../designs/interface-principles.md).

## Completion protocol

A task may be marked `Complete` only after:

1. every acceptance criterion has current evidence;
2. affected files under [`../system-specs/`](../system-specs/) describe the implemented behavior;
3. relevant automated and manual checks pass;
4. required evidence is recorded;
5. the spec is moved to [`archive/`](archive/).

Completion does not authorize a commit, push, release, or deployment. Follow [`AGENTS.md`](../../AGENTS.md) and obtain explicit deployment approval.

## Active tasks

- [Task 155 — Mobile navigation and session controls](155-mobile-navigation.md) · [Design guide](../designs/mobile-navigation.md) · [Visual review](../designs/media/155/top-bars.html) · [Verification](../verification/155-mobile-navigation.md)
- [Task 154 — Microphone from iPhone and iPad](154-mobile-screen-microphone.md)
- [Task 153 — Remote shortcuts and microphone on Mac](153-screen-input-on-mac.md) · [Verification](../verification/153-screen-input-on-mac.md)
- [Task 149 — Screen window](149-screen-window.md) · [Verification](../verification/149-screen-window.md)
- [Task 148 — Simplify the RelayBar popover](148-mac-popover.md) · [Verification](../verification/148-mac-popover.md)

- [Task 147 — Mac User sign-in on iPhone and iPad](147-mobile-mac-user.md) · [Verification](../verification/147-mobile-mac-user.md)

- [Task 146 — Mac User in Screen Sharing](146-mac-user-screen-sharing.md) · [Verification](../verification/146-mac-user-screen-sharing.md)

- [Task 145 — Amazon DCV for EC2](145-amazon-dcv-ec2.md) · [Verification](../verification/145-amazon-dcv-ec2.md)

- [Task 142 — Prepare RelayBar for the iOS App Store](142-ios-store-preparation.md) · [Verification](../verification/142-ios-store-preparation.md)

- [Task 141 — Duo layout with the sidebar hidden](141-duo-sidebar-layout.md) · [Verification](../verification/141-duo-sidebar-layout.md)

- [Task 132 — RelayBar 2.0.0 Beta 9](132-relaybar-2.0.0-beta-9.md) — Build 63 is [published](../verification/132-relaybar-2.0.0-beta-9.md). The installed interface run is pending.

- [Task 105 — Choosing a folder on a host by browsing](105-choose-a-host-folder-by-browsing.md) — implemented; installed as RelayBar 2.0.0 (41) on 2026-12-07; pointer use in the installed app open; Add Path… lists the folders of the host's home folder, narrows them as a name is typed and still opens a typed path; see the [verification record](../verification/105-choose-a-host-folder-by-browsing.md)

- [Task 107 — The installed app checks its own interface](107-the-app-checks-its-own-interface.md) — proposed; menu shortcuts do not arrive in the file window of RelayBar 2.0.0 (41); a check run from the bundle drives the real interface and proves each row, and the shortcuts are fixed

- [Task 108 — Nothing the separate reader did is lost](108-nothing-the-separate-reader-did-is-lost.md) — proposed; a list of everything the separate reader app did at its last build, each row proven in the installed app, and a fix for every row that differs

- [Task 109 — The file window does what the Remote Files window did](109-the-file-window-does-what-the-remote-files-window-did.md) — proposed; the comparison for Task 108 found nine things the earlier Remote Files window did that the file window does not, and more that lost a step; the owner's choices of 2026-12-08 are in it.

- [Task 110 — Closing the file window keeps the reader](110-closing-the-file-window-keeps-the-reader.md) — proposed; chosen by the owner on 2026-12-08: closing hides the window and the reader keeps its folder, view choices, undo history and running work until RelayBar quits.

- [Task 111 — The start page leads with the field](111-the-start-page-leads-with-the-field.md) — proposed; the layout the owner saw as a mock on 2026-12-08: the field first, Recent Files as its own section, where a folder lives beside its name, a bar at the bottom that stays put.

- [Task 112 — A comment marks the words selected](112-a-comment-marks-the-words-selected.md) — proposed; the owner reported marks on the wrong text; measure first, record a passage by where it was as well as by its words, and keep the button and the editor off the text.

- [Task 113 — One Mac package, and the confirmed defects](113-one-mac-package-and-the-confirmed-defects.md) — proposed; first of four reorganisation tasks the owner asked for on 2026-12-08: the reader's targets inside the RelayBar package, AppComposition at macOS 14, and the audit's defects that a second reading confirmed. Built after Tasks 107 and 109 to 112.

- [Task 114 — The Plugins screens tell the truth and share their parts](114-the-plugins-screens-tell-the-truth-and-share-their-parts.md) — implemented and installed as build 44, what it cut is now built by Task 120, installed-app acceptance open; second reorganisation task: the plan's kernel additions did not hold up when read against the code, so this fixes the five things the Plugins screens show wrongly and shares their map, inspector and legend.

- [Task 115 — The reader and the broker agree by type, not by wording](115-the-reader-and-the-broker-agree-by-type-not-by-wording.md) — implemented and installed as build 44, what it cut is now built by Task 120, installed-app acceptance open; third reorganisation task: most of the plan's seam rewrite did not hold up when read against the code, so this replaces five message compares with typed reasons, lets a ninth host open when idle, and shares the SSH master's options.

- [Task 116 — One viewer choice per file, and notebooks and tables on the Mac](116-one-viewer-choice-and-notebooks-and-tables-on-the-mac.md) — implemented and installed as build 44, what it cut is now built by Task 120, installed-app acceptance open; fourth reorganisation task: one place per app decides which viewer shows a file, RelayBar renders notebooks and tables as the mobile app does, and the find bar drives any viewer.

- [Task 118 — A PDF opens in the reader](118-a-pdf-opens-in-the-reader.md) — implemented and installed as build 44, what it left out is now built by Task 120, installed-app and device acceptance open; asked for by the owner on 2026-12-08: a PDF shows in RelayBar and on iPhone and iPad with find and its outline. Built on Task 116.

- [Task 119 — What loads or changes on screen moves smoothly](119-what-loads-or-changes-moves-smoothly.md) — proposed; asked for by the owner on 2026-12-08: one set of timings in RelayBar and the mobile app, a file replaces another by a cross-fade with no spinner on a quick load, and parts of the window slide or fade instead of cutting. Built after Task 113.

- [Task 122 — Typing straight after Find keeps every letter](122-typing-straight-after-find-keeps-every-letter.md) — active; built and installed as build 49: ⌘F stays in the full-screen viewer and the interface check passes; the owner's own typing and the iPad result are open

- [Task 120 — Lean shared architecture and plugin boundaries](120-a-new-capability-is-a-small-plugin.md) — active (revised 2026-12-11); keeps shared engines, one Plugins screen, PDF, and real security/plugin boundaries while retiring third-party-SDK ceremony, migrating `LibraryStore` to `@Observable`, finishing cross-app deduplication, and closing the two open parity rows.

- [Task 100 — One file window](100-one-file-window.md) — installed and tested on a live host without a click as RelayBar 2.0.0 (40) on 2026-12-06; what only the window shows is the owner's to see; the reader takes over upload, unlimited download and hosts without Python 3, and the Remote Files window is removed; see the [verification record](../verification/100-one-file-window.md)

- [Task 102 — JSON colour and saved-host removal on mobile](102-mobile-json-colour-and-host-removal.md) — implemented; device install open; the mobile JSON page and Remove Saved Host follow the reader's

- [Task 096 — Large libraries](096-large-libraries.md) — active; Frame build 33 installed. Every automated line is met except the first text search on the large library, which completes in about 2.6 s against 2.5 s; the owner's checks remain open in the [verification record](../verification/096-large-libraries.md)

- [Task 095 — Find, text search, Quick Open matching and comments on iPhone and iPad](095-mobile-find-search-comments.md) — proposed; brings Tasks 090 to 094 to the mobile app from one shared definition, with comments saved to the same files on the host

- [Task 094 — Quick Open and the search field](094-frame-quick-open.md) — proposed; Command-O opens a palette to jump to a file by a few letters of its name, local or on a linked host, or to open a folder; the library search field no longer draws its text under its glyph

- [Task 066 — Interface polish](066-interface-polish.md) — implemented; consistent button hierarchy, type, colour and spacing in both apps, with before-and-after captures; awaiting the owner's review

- [Task 065 — Public-readiness cleanup](065-public-readiness.md) — implemented; Frame bundle identifier, Open in Frame plugin and removal of personal details before the first commit; automated checks pass, native acceptance not run

- [Task 063 — One Markdown renderer](063-one-markdown-renderer.md) — implemented; one shared renderer with RelayBar's reading design, drawn by WebKit in both apps; automated gate passes, native acceptance not run

- [Task 062 — Three sample plugins](062-sample-plugins.md) — implemented; Reconnect on Wake and Service Labels in RelayBar, Prompt Search in Frame; automated gate passes, native acceptance not run

- [Task 061 — Plugin catalog and composer](061-plugin-catalog-and-composer.md) — implemented; feature graph, per-app plugin catalog and a shared Plugins window; automated gate passes, native acceptance not run

- [Task 060 — Lines reduction](060-lines-reduction.md) — implemented; 586 production and 301 test lines removed by concept, no behaviour change intended, no test case removed; three larger cuts left for the owner

- [Task 059 — Single-owner composition kernel](059-single-owner-composition.md) — in progress; all work implemented and the automated gate passes; the guard-count acceptance line is unmet against pre-058 numbers and native acceptance stays with Task 058

- [Task 058 — Composable architecture for RelayBar and Frame](058-composable-app-architecture.md) — in progress; existing RelayBar monorepo, all six phases, separate app releases and preserved Homebrew/Sparkle setup

- [Task 052 — Frame remote assets](052-frame-remote-assets.md) — implemented and installed; remaining native acceptance overlaps Task 058; superseded permission/cache requirements are historical

- [Task 032 — Release and Manual Acceptance](032-release-and-manual-acceptance.md)

## Backlog

No deferred tasks.

## Recent completed work

- [Task 151 — Organize Screen sign-in](archive/151-screen-login-layout.md) · [Verification](../verification/151-screen-login-layout.md)

- [Task 137 — Remember Screen logins on Mac](archive/137-mac-vnc-logins.md) · [Verification](../verification/137-mac-vnc-logins.md)

- [Task 150 — Screen readability](archive/150-screen-readability.md) · [Verification](../verification/150-screen-readability.md)

- [Task 152 — RelayBar 2.0.1](archive/152-relaybar-2.0.1.md) · [Verification](../verification/152-relaybar-2.0.1.md)
- [Task 140 — RelayBar 2.0.0](archive/140-relaybar-2.0.0.md) · [Verification](../verification/140-relaybar-2.0.0.md)

- [Task 139 — Swipe up for Home](archive/139-mobile-home-bar.md) — Mobile build 28 puts Home in a floating bar and document tools in More. [Verification](../verification/139-mobile-home-bar.md) covers the gestures, sidebar and Duo installation.

- [Task 138 — RelayBar logo on iPhone and iPad](archive/138-mobile-relaybar-logo.md) — Build 26 shares the Mac Route drawing across the Home Screen and mobile interface. [Verification](../verification/138-mobile-relaybar-logo.md) covers the artwork, layout and device checks.
- [Task 136 — Duo folders and saved VNC logins](archive/136-duo-folders-and-vnc.md) — Mobile build 25 aligns expanded folders and remembers VNC logins per trusted host and port. [Verification](../verification/136-duo-folders-and-vnc.md) covers both mobile layouts, Keychain and the Duo install.
- [Task 135 — Duo side toolbar](archive/135-duo-toolbar.md) — Mobile build 24 moves workspace controls to the Duo’s side. [Verification](../verification/135-duo-toolbar.md) covers navigation, tap targets and horizontal layouts.

- [Task 134 — Mobile Home](archive/134-mobile-home.md) — Mobile build 23 adapts Home to the Duo cover and expanded Start. [Verification](../verification/134-mobile-home.md) covers the cover display, window sizes and navigation.

- [Task 133 — Closed-lid mode](archive/133-closed-lid-mode.md) — Build 64 adds an administrator-approved system sleep setting. [Verification](../verification/133-closed-lid-mode.md) covers the closed MacBook and simulated authorization.

- [Task 131 — Keep Awake](archive/131-keep-awake.md) — Mac build 62 adds timed and indefinite idle sleep prevention, including AC-only sessions. [Verification](../verification/131-keep-awake.md) covers Mac and simulator tests at zero brightness.

- [Task 130 — Mobile sign-in recovery and sidebar](archive/130-mobile-sign-in-and-sidebar.md) — Correct a username without deleting saved work. Mobile build 22 keeps the sidebar compact and opens websites beside the reader. [Verification](../verification/130-mobile-sign-in-and-sidebar.md)

- [Task 129 — First connection on iPhone and iPad](archive/129-mobile-first-connection.md) — Mobile build 16 adds an illustrated SSH setup screen, connection examples and a keyboard layout tested on both iPhones. [Verification](../verification/129-mobile-first-connection.md)

- [Task 128 — Direct VNC and editing](archive/128-direct-vnc-and-editing.md) — Mac build 61 opens VNC beside Remote Files. Both apps support typing and text transfer. Mobile build 13 adds a mini keyboard and trackpad. [Verification](../verification/128-direct-vnc-and-editing.md)

- [Task 127 — VNC resolution and zoom](archive/127-vnc-resolution-and-zoom.md) — Mac build 60 and mobile build 11 add local zoom and optional remote sizing. VNC uses a fresh password field. The Mac tunnel menu opens single-rule actions directly. [Verification](../verification/127-vnc-resolution-and-zoom.md)

- [Task 126 — Motion and library icons](archive/126-motion-and-library-icons.md) — Mac build 59 and mobile build 9 share library artwork and updated motion and reader controls. [Verification](../verification/126-motion-and-library-icons.md)

- [Task 125 — Adaptive workspace and Liquid Glass](archive/125-adaptive-mobile-workspace.md) — Mobile build 4 preserves the selected page across size changes and adapts the split and VNC form to Duo’s fold. [Verification](../verification/125-adaptive-mobile-workspace.md)

- [Task 124 — Remember viewer passwords](archive/124-viewer-passwords.md) — Introduced in build 58. Task 127 removed viewer password storage and lookup. [Verification](../verification/124-viewer-passwords.md)

- [Task 123 — Open a live server desktop over SSH](archive/123-server-viewers.md) — Installed in build 57. VNC over SSH with opt-in mouse and touch control. [Verification](../verification/123-server-viewers.md)

- [Task 103 — RelayBar's names on disk](archive/103-names-on-disk.md) — complete as built; installed as RelayBar 2.0.0 (40) on 2026-12-06; RelayBar's own names on disk stay, and [Task 106](archive/106-remove-migration.md) removed its renaming of earlier names; see the [verification record](../verification/103-names-on-disk.md)

- [Task 104 — Testing the installed app without a click](archive/104-installed-check-without-clicks.md) — complete; installed as RelayBar 2.0.0 (40) on 2026-12-06; `RelayBar --check-remote-files <host> <folder>` tests the installed app's remote files against a host with no window, and the log says when the file window is shown; see the [verification record](../verification/104-installed-check-without-clicks.md)

- [Task 106 — Removing the migration from the earlier beta](archive/106-remove-migration.md) — complete; installed as RelayBar 2.0.0 (41) on 2026-12-07; RelayBar renames nothing an earlier build wrote and carries nothing over from the separate reader app; what RelayBar 40 wrote keeps opening; see the [verification record](../verification/106-remove-migration.md)

- [Task 099 — The reader inside RelayBar](archive/099-reader-inside-relaybar.md) — complete; installed as RelayBar 2.0.0 (39) on 2026-12-06; the reader runs inside RelayBar in one process under one plugin kernel, what a person had was carried over, and no second app is built or installed; see the [verification record](../verification/099-reader-inside-relaybar.md)

- [Task 101 — After the merge](archive/101-merge-cleanup.md) — complete; installed as RelayBar 2.0.0 (39) on 2026-12-06; one Settings page, a typed in-process interface in place of the bridge, and names and records that describe one app; see the [verification record](../verification/101-merge-cleanup.md)

- [Task 098 — A start page behind Remote Files…](archive/098-start-page.md) — complete as built; its start page stays, and Task 099 replaced its request between two apps

- [Task 050 — Frame viewer handoff](archive/050-frame-viewer-handoff.md) — superseded by Task 099; the handoff between two apps no longer exists
- [Task 037 — Implement Remote Files Workspace](archive/037-implement-remote-files-workspace.md) — superseded by Task 100; the Remote Files window no longer exists

- [Task 097 — Paired macOS Beta 6](archive/097-paired-macos-beta-6.md)

- [Task 093 — Search and comments on linked SSH hosts](archive/093-remote-search-and-comments.md)
- [Task 092 — Inline comments](archive/092-frame-inline-comments.md)
- [Task 091 — Find in the document and search the library](archive/091-frame-search.md)
- [Task 090 — Folder opening](archive/090-frame-folder-opening.md)

- [Task 064 — Paired-app release preparation](archive/064-release-preparation.md) — complete; universal Frame packaging, app-specific notarization, README/site refresh and a verified review patch sequence; no publication

- [Task 055 — Frame batch Delete and companion groups](archive/055-frame-batch-delete.md) — complete; RelayBar 1.6.0/17 and Frame 0.1.0/11 installed

- [Task 057 — HTML preview](archive/057-html-preview.md) — complete; installed as 1.6.0/20, tests pass, user confirmed it works.

- [Task 056 — Frame document workspace](archive/056-frame-document-workspace.md) — complete; RelayBar 1.6.0/18 and Frame 0.1.0/14 installed and running; native remote documents verified

- [Task 054 — Development version correction](archive/054-development-version-correction.md) — Complete; release labels restored, builds 16/10 retained, both apps updated.

- [Task 053 — Frame direct Delete](archive/053-frame-direct-delete.md) — Complete; development labels corrected by Task 054.

- [Task 051 — Explicit Frame folder history](archive/051-explicit-frame-history.md) — Complete; local 1.7.1/13 and Frame 0.5.1/7 installed.
