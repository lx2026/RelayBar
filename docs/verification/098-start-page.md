# Task 098 verification

## Start page

Offscreen Frame tests opened a remembered local Markdown file and a linked Markdown file through the page’s field. Both ended in Files mode with their parent folders expanded. The remote fixture also checked that the intermediate folder appeared in the outline. Removing a file between listing and opening preserved its library and showed the missing-file state.

On first run, an empty catalog and empty local history produce no section headings. A loading or error line retains its Recent Folders heading. Add Path… is disabled with an empty host catalog. The fixtures also cover last-library ordering, the four-folder disclosure, two recent files per folder, the six-host limit, matching beyond the visible files, emphasis, missing local files, hidden remote folders, a missing RelayBar, catalog loading and access errors. The Add Path sheet’s native field accepted an absolute path on the selected host and rejected a relative path.

## Requests and compatibility

The bridge tests check the running plugin, listener, existing grant, signature, protocol version, installed capability and launch failure. Frame accepts a canonically formed nonce URL and redeems it over the authenticated socket. Redemption accepts only the nonce and consumes it once. The broker rejects a forged or reused nonce and a request with extra payload. Tests keep a comment draft and an in-progress deletion open across a valid request. Browse in RelayBar… uses the window route directly, including when its URL arrives before startup finishes.

The previously installed Frame build 33 advertised bridge v7 without the start-page capability. The previously installed RelayBar build 34 had no Remote Files URL scheme. Both passed the application signature requirements. Compatibility fixtures exercise the new RelayBar’s window fallback and the new Frame’s legacy application-launch decision.

Ten successive reads of the open popover’s hint left bundle lookups and signature validations at one each. A click verified again. When the signature check began failing with the popover still open, the next click opened the Remote Files window. Advancing the broker clock accepted redemption at 59 seconds and refused it at 60 and 61 seconds.

Three cold launches used the same saved local folder. An ordinary launch restored its root and listing. With redemption first, the folder stayed closed. In the other order the test held redemption until the restore had installed its folder tree, and held the first directory read until the request had focused the page. Completing startup left the page focused and the folder closed.

## Visual evidence

The six images in each appearance use the filename pattern `frame-098-{rest,typing,no-matches,local-only,catalog-error,add-path}-{light,dark}.png` under `FRAME_SNAPSHOT_DIR`. The capture uses the full Frame root view and the actual Add Path sheet content in non-key windows outside every screen. The light and dark images were compared with the design mock. The revised error captures omit the empty Recent Hosts heading and show Add Path… disabled. Typing and no-matches captures send individual native key events. The keyboard test requests Open Quickly… between the first two letters of “report” and checks the insertion point after every letter. The installed-pair popover click, foreground focus and appearance check remain for the owner.

## Commands

Run from the repository root on Apple silicon. Export `RELAYBAR_LIVE_SSH_HOST` with the authorized test host. The test artifacts were written under `/private/tmp/task-098`.

```sh
mkdir -p /private/tmp/task-098/frame /private/tmp/task-098/relaybar
swift build --package-path Apps/Frame --disable-sandbox -Xswiftc -warnings-as-errors
swift build --package-path Apps/RelayBar --disable-sandbox -Xswiftc -warnings-as-errors
FRAME_SNAPSHOT_DIR=/private/tmp/task-098/frame swift test --package-path Apps/Frame \
  -Xswiftc -warnings-as-errors --filter 'StartPageTests|WindowReopenTests'
swift test --package-path Apps/RelayBar -Xswiftc -warnings-as-errors \
  --filter 'FrameStartPageRequestTests|PluginTests.testRemoteFiles'
./scripts/test.sh mobile
FRAME_SNAPSHOT_DIR=/private/tmp/task-098/frame ./scripts/test.sh all
FRAME_HELPER_PYTHON="$(mise where python@3.12)/bin/python3" \
  RELAYBAR_SNAPSHOT_DIR=/private/tmp/task-098/relaybar FRAME_SNAPSHOT_DIR=/private/tmp/task-098/frame \
  RELAYBAR_LIVE_TEST=1 RELAYBAR_REMOTE_FILES_LIVE_TEST=1 \
  RELAYBAR_LIVE_REMOTE_PATH="$(ssh -o BatchMode=yes -o ConnectTimeout=5 "$RELAYBAR_LIVE_SSH_HOST" pwd)" \
  ./scripts/test.sh all
./scripts/test.sh parity
git diff --check
./scripts/build-app.sh release
./Apps/Frame/Scripts/build-app.sh release
```

Local release packaging checked both application signatures and the nested Sparkle components. Frame’s executable has the arm64 architecture. A separate strict signature check passed for both built bundles and both earlier installed bundles. The live checks ran a loopback HTTP request through the configured SSH forward and read the remote home through both SFTP and the Frame helper.

## Results

| Check | Result |
| --- | --- |
| Script tests | 17 passed |
| RelayTransport | 47 passed |
| AppComposition | 135 tests across three targets, 4 opt-in skips, 0 failures |
| Frame with snapshots | 332 tests, 1 optional library performance probe skipped, 0 failures |
| Mobile | 5 XCTest and 72 Swift Testing cases passed, plus 11 offscreen WebKit checks |
| RelayBar with snapshots, Pillow and live switches | 487 tests, 15 skipped, 0 failures. All 34 Frame helper tests passed. The snapshot directory contains 154 PNGs. |
| Focused checks | 8 Frame start-page tests and 2 window-reopen tests passed. All 4 RelayBar request tests and both routing tests passed. All 12 requested images were captured and inspected. |
| UX parity | 4 definitions outside AppComposition, 36/36 shared fixtures covered, 0 ledger rows to fix |
| Working tree | `git diff --check` passed. New files also passed a whitespace check. |

The remaining 15 RelayBar skips cover disposable loopback fixtures, performance measurements, a flexible Unix-socket live configuration and the test that requires a key window. The Remote Files model suite ran 58 tests, including that one key-window skip, with zero failures.

## Issues found during verification

- The first sandboxed run passed the script tests and stopped at SwiftPM manifest compilation. The Mac run had access to the compiler sandbox, local socket fixtures, security-scoped bookmarks, SSH and signing services.
- Treating compiler warnings as errors caught a launch callback missing its concurrency annotations and a teardown closure capturing a non-Sendable preferences object. A test target also needed its search-matching import.
- The new local fixture timed out on the temporary-directory alias. Using a canonical directory URL made its bookmark resolution deterministic. The sheet test now submits through the native text editor in an offscreen window.
- Recording the most recently shown library changes the preferences document and rotates its backup. The persistence tests now verify that field explicitly and create the intended backup write failure directly.
- Delivering Open Quickly… between two characters originally selected the field contents again. The next character replaced the first. The start page now retains the selection in its active field editor. The regression test reproduced the replacement before the fix and passed afterward.

## Local installation

On 2026-12-05 the local pair moved from RelayBar 34 and Frame 33 to RelayBar 36 and Frame 35. The version of both apps is 2.0.0. The build numbers exceed the published Beta 6 pair. The two notary submissions, in installation order, were:

| App | Accepted submission | Stapled ZIP SHA-256 |
| --- | --- | --- |
| RelayBar 36 | `afb23fc4-1b3d-4918-b833-5167e76ccd07` | `0dd3a7267510065ae54af28229f6efc8ced05e074f469aa201a65c393fe0d0df` |
| Frame 35 | `fc113a36-c8fe-4f9c-a66d-f68fce26e470` | `80cccf145bfc2cbe4011e4dd10b6b4be4cb1d80fd87ecf1a75db6cfab49a863b` |

Both built apps, clean ZIP extractions and installed copies passed strict signature, stapled-ticket and Gatekeeper checks. Gatekeeper reported `Notarized Developer ID`. The installed RelayBar has arm64 and x86_64 slices. Frame has only arm64.

The old bundles were copied to `.build/app-backups/2026-12-05-RelayBar-build-34/RelayBar.app` and `.build/app-backups/2026-12-05-Frame-build-33/Frame.app`. Their deep signatures verified and each executable matched its original byte for byte. Both apps were already stopped before replacement. Verified staged copies were swapped into Applications and compared with the signed build executables. RelayBar launched first. Both processes finished launching from their respective bundles in `/Applications`. No new crash report appeared for either.

**Tunnels and grant.** The on-disk RelayBar preferences held nine saved tunnels and nine forwarding rules. The profiles and grant file was last modified on December 4, before the swap, and retained that timestamp after the URL check. The saved configuration’s canonical SHA-256 was `9bdafb0e7eb07c25a96717519effae2d5ebdb35e1c22ab6ee352c0cba57eac3b`. The Open in Frame plugin is explicitly enabled and the existing read grant is true. A shell defaults export returned an older domain view showing zero tunnels. The installed checks used the physical plist, the plugin choice document and the running bridge.

**Catalog.** The installed Frame and RelayBar processes retained opposite ends of the same authenticated `viewer.sock` connection across multiple observations. Frame sent 116 bytes and received 1,996 bytes. RelayBar recorded the reciprocal counts. The outgoing count matches two 58-byte framed v7 catalog calls. On startup Frame retains this connection only after its catalog request succeeds and the returned entries pass validation. The unified log contained no catalog event. The separate socket fixture does not read the installed catalog.

**Window delivery.** Launch Services resolved the URL to `/Applications/RelayBar.app`. A single `open -g relaybar://remote-files` exited successfully and the installed RelayBar went from zero visible normal windows to one new 920 × 632 window, the size of the Remote Files workspace and title bar. The window list withheld the title. Music was frontmost beforehand and returned to the foreground. The new window was left open. Accessibility and Screen Recording permission checks were both false. The popover was not clicked and no Frame window image was captured. With the plugin and grant enabled, the owner should see Frame come forward on its start page with the insertion point in “Open a file or folder”.

**Post-increment regression.** The ordinary full run exited zero. It ran 17 script tests, 47 transport tests, 135 shared cases (4 skipped), 487 RelayBar cases (38 skipped), 332 Frame cases (10 skipped), 77 mobile cases and 11 offscreen WebKit checks. There were zero failures. The opt-in run above used the preceding build numbers. Parity reported 36/36 shared fixtures and zero ledger rows to fix. The diff passed its whitespace check.

### Installation commands

The local verification helpers, command logs and window observations are under `/private/tmp/task-098/installed`. The install helper verifies both backups, stages copies on the same volume, swaps the bundles, compares the installed executables and rolls back on a failed swap or comparison. The window helper wraps the single URL command with window-list and foreground checks.

```sh
NOTARY_PROFILE=AC_NOTARY RELAYBAR_PUBLICATION_APPROVED=yes ./scripts/notarize-release.sh relaybar
NOTARY_PROFILE=AC_NOTARY RELAYBAR_PUBLICATION_APPROVED=yes ./scripts/notarize-release.sh frame
./scripts/test.sh all
./scripts/test.sh parity
git diff --check

proof=/private/tmp/task-098/installed
for entry in RelayBar:34 Frame:33; do
  app_name=${entry%:*}
  old_build=${entry#*:}
  old_path="/Applications/$app_name.app"
  backup_dir=".build/app-backups/2026-12-05-$app_name-build-$old_build"
  mkdir "$backup_dir"
  ditto "$old_path" "$backup_dir/$app_name.app"
  codesign --verify --deep --strict "$backup_dir/$app_name.app"
  cmp "$old_path/Contents/MacOS/$app_name" "$backup_dir/$app_name.app/Contents/MacOS/$app_name"
done
"$proof/installed-check" quit Frame
"$proof/installed-check" quit RelayBar
python3 "$proof/install-pair.py"
open -g /Applications/RelayBar.app
open -g /Applications/Frame.app

for app_name in RelayBar Frame; do
  bundle="/Applications/$app_name.app"
  plutil -extract CFBundleShortVersionString raw "$bundle/Contents/Info.plist"
  plutil -extract CFBundleVersion raw "$bundle/Contents/Info.plist"
  codesign --verify --deep --strict --all-architectures \
    -R="anchor apple generic and identifier \"com.lx2026.$app_name\" and certificate leaf[subject.OU] = \"39HYFR5Z65\"" "$bundle"
  xcrun stapler validate "$bundle"
  spctl --assess --type execute --verbose=4 "$bundle"
  lipo -archs "$bundle/Contents/MacOS/$app_name"
done
"$proof/installed-check" state
python3 "$proof/verify-state.py"
lsof -nP -a -p "$(pgrep -x RelayBar),$(pgrep -x Frame)" -U
netstat -anv -f unix
"$proof/installed-check" handler
"$proof/installed-check" url
python3 "$proof/crash-count.py"
```
