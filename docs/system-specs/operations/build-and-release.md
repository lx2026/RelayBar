# Build and Release

## Requirements

- macOS 14 or newer (the current source; published builds up to 2.0.0 Beta 6 run on macOS 13)
- Xcode 27.3 (27C47) with Apple Swift 6.4.4 and the macOS SDK for release builds. `RelayBar.xcodeproj` is in project format 77: its
  `objectVersion` went from 56 to 77 in Task 120 (commit `6025f6f`) so that `Sources/RelayBar/Plugins` is a folder
  the target keeps in step with the disk, and format 77 with synchronised folders needs Xcode 16 or newer (built
  here with Xcode 27.3). `XcodeProjectSourcesTests` exempts that one folder, by its path, from the check that every
  other source file is listed in the project.
- Developer ID Application certificate for packaged builds
- Sparkle's EdDSA private key in the login Keychain under account
  `com.lx2026.RelayBar`

On the maintainer's current Mac, the saved notarization profile is `AC_NOTARY`.
Use `NOTARY_PROFILE=AC_NOTARY ./scripts/notarize-release.sh`. Confirm access
with `xcrun notarytool history --keychain-profile AC_NOTARY`; this profile's
history includes the accepted RelayBar 1.5.1 submission. The profile name is
configuration, while its credentials remain in Keychain. Sparkle's
`com.lx2026.RelayBar` account is a separate update-signing key.

## Commands

- `./scripts/test.sh` runs the shared packages, RelayBar, the reader's libraries and the mobile app; pass `relaybar`, `reader` (the reader's libraries), `shared`, `transport` or `mobile` to select one. `ProductNameTests` scans every tracked text file and path for the earlier reader app's name ([Verification](verification.md#product-name)); with `RELAYBAR_BUILT_APP` set to a built `RelayBar.app` it also scans that bundle's Info.plist values, file names and string tables.
- `./scripts/build-app.sh` builds and signs `.build/RelayBar.app`.
- `RelayBar.app/Contents/MacOS/RelayBar --check-remote-files <ssh-host> <remote-folder>` is the installed test of the reader's remote files. It starts no app (no status item, window or Dock icon) and runs beside a running RelayBar. Through a broker session made the way the reader's is, over a host list kept in memory, it connects to a new address, lists home, verifies that the host was saved, lists the requested folder, uploads a Markdown file it generates under a name the listing does not hold, lists again and finds it, fetches it and downloads it through the unlimited path comparing the bytes each time, then deletes it and lists again to find it gone. It prints one line per step with its outcome and time, says whether the host answered through the helper or over SFTP alone, and exits 0 only when every step passed. A host that does not answer gives one line and exit 1; other arguments to the flag print its usage and exit 64. After a failed step it deletes its file if a fresh listing still holds it. It removes its local temporary folder and its SSH connection before it exits. A run that has not finished after 300 seconds exits 1.
- `RelayBar.app/Contents/MacOS/RelayBar --check-interface [--pictures <folder>]` is the installed test of the interface. It waits until the keyboard and pointer have been idle for 300 seconds (`--now` skips the wait and is only for a Mac nobody is using), refuses behind a locked screen or an asleep display (exit 3), then copies the bundle into a new temporary folder, gives the copy the identifier `com.lx2026.RelayBar.interface-check`, signs it ad hoc and starts it with its own home, temporary folder and generated library. A running RelayBar and the person's preferences, catalog, defaults and files are not touched. The copy drives itself and prints one line per row with `passed`, `failed` or `skipped` (a row nothing in the copy can drive, counted as unproven) and what it found; the check exits 0 only when no row failed and every stage ran, 1 when one failed or when the copy crashed, ended without its summary or left a stage out (a line then names the stages that did not run), and 4 with an `interrupted` line when the keyboard or pointer is used during the run, after closing the copy's windows. Each failed row gets a picture of the app's own window, every row with `--pictures`; the copy's own log is `copy.log` in the same folder. Afterwards it deletes the copy, its folder and its preferences files and removes it from Launch Services. See [Verification](verification.md#the-running-interface).
- `./scripts/package-release.sh [relaybar]` creates `.build/RelayBar.zip`.
- `./scripts/notarize-release.sh [relaybar]` builds RelayBar, submits its archive, requires an Accepted result, staples, rebuilds the ZIP and validates a clean extraction. Submission JSON is retained as `.build/notarization-relaybar.json`. Any other app name fails before building.
- `./scripts/update-appcast.sh <final ZIP> <immutable HTTPS URL>` first checks
  a clean extraction of the archive: a strict deep signature that satisfies
  RelayBar's designated requirement (Apple anchor, the bundle identifier
  from the production Info.plist, and the Developer ID team the script names),
  the stapled ticket, Gatekeeper, and
  RelayBar's identity, version and build through `release-plan.py`. It then
  requires the archive's `SUFeedURL` and `SUPublicEDKey` and the signing
  account's public key to match the production Info.plist, verifies the
  published archive byte-for-byte, preserves full-update history, and signs
  the appcast in a staging directory. Only after the production-feed verifier
  accepts the staged feed does it copy the feed beside `docs/appcast.xml` and
  rename it into place.
- `./scripts/verify-update-feed.sh` downloads and verifies every retained full
  update enclosure against its declared length and EdDSA signature.
- `./scripts/stage-private-update.sh <final ZIP> <port> <new directory>` creates
  a one-build signed appcast and byte-identical archive for a private loopback
  rehearsal without reading or changing the production appcast.
- `./scripts/verify-private-update-feed.sh <appcast> <ZIP> <port>` requires one
  loopback enclosure, the embedded/keychain EdDSA key match, the declared byte
  length, a positive build number, and valid feed and archive signatures.

RelayBar source and its Xcode project live in `Apps/RelayBar`, one Swift package with the app's targets and the reader's libraries (`ReaderKit` and `ReaderViews`, Swift 5 language mode without strict concurrency, as before). The Xcode project names that package by its own folder (`relativePath = .`) and links the two libraries from it; it does not build the package's executable product. Shared contracts are local Swift package dependencies under `Packages/AppComposition`. Root distribution commands and public Pages/feed paths are unchanged.

There is one app bundle. Since Task 099 no second app is built: the earlier reader app's executable, its `AppBundle` folder, its bundle script, `bundle-renderer-resources.sh`, and its branches of the packaging and notarization scripts, the Makefile and CI are gone. The reader's only bundle resources are the Markdown renderer's two SwiftPM resource bundles (`Highlighter_Highlighter.bundle` and `SwiftMath_SwiftMath.bundle`), which RelayBar's Xcode build already packages once and prunes; their licences are in `THIRD_PARTY_NOTICES.txt`. The reader's other lookup in the main bundle, the bundled verification library, belongs to the Debug-only Verification menu and does nothing when it is absent.

Distribution commands require explicit approval for the selected release. After that approval, set `RELAYBAR_PUBLICATION_APPROVED=yes` and `NOTARY_PROFILE=AC_NOTARY` for the notarization invocation. Unknown app names and extra arguments fail before building. The script stops on a failed submission or any status other than Accepted; it never staples a rejected submission. Final verification covers strict signatures, stapled tickets and Gatekeeper on both the original bundle and a clean extraction, then archive identity/version/build and SHA-256 through `release-plan.py`. Local workflow tests substitute Apple tools and do not submit anything.

On a busy Mac, `SWIFT_JOBS=2 nice -n 12 ./scripts/test.sh all` caps Swift build parallelism for the package tests and WebKit check. The default uses SwiftPM’s own job limit. Set `XCODE_JOBS=2` to apply the same cap to `build-app.sh`, including the build invoked by the local notarization script.

CI runs on `xcode-27`. Before testing, `scripts/select-ci-xcode.sh --hosted` prefers the release toolchain. It can also select Xcode 27.2 (27B52) with Swift 6.4.2 on older images. The setup step reports the selected versions. Without `--hosted`, the selector requires the release toolchain. The selected `DEVELOPER_DIR` applies to this job alone. The Mac app and its tests compile first. Separate steps run script tests, transport, shared code, Mac and reader, mobile packages and WebKit before building the unsigned Release target. The application deployment target remains macOS 14. [CI guide](../../designs/continuous-integration.md)

The mobile package stage runs tests serially on macOS so unrelated WebKit and UI work cannot delay the main actor during time-sensitive checks. Build parallelism is unchanged. The SSH desktop fixture limits each packet read to five seconds and permits the connection to stay idle between actions.

The job has a 35-minute execution limit. Each test stage runs in its own process session. On a 14-minute timeout, the runner attempts to record the active XCTest names before stopping that session, including any separate process groups SwiftPM started. GitHub Actions enforces a 15-minute backup limit per test step. Time waiting for a runner is separate.

The Xcode target pins Sparkle 2.9.4 exactly. SwiftPM deliberately omits it so
unit tests cannot initialize an updater or contact the network. The application
property list fixes the stable HTTPS feed, public EdDSA key, seven-day interval,
automatic checks off by default, and automatic downloads/installs disabled.
It also requires a signed feed and verification before extraction. The updater
delegate sends no system-profile fields.

Private update staging is deliberately separate from production publication.
Its appcast may use only `http://127.0.0.1:<explicit-port>/RelayBar.zip`, is
served from a new local directory, and is selected by the guarded maintainer
launch argument described in the application-shell specification. It never edits
`docs/appcast.xml`, accepts a network host, or weakens production HTTPS and
signature requirements. Launch the prior build with `open --args
--maintainer-update-feed http://127.0.0.1:<port>/appcast.xml`; stop the loopback
server when the rehearsal ends.

The Xcode target prunes unused renderer resources from the generated app bundle. It retains Highlighter's formatter and the two themes RelayBar selects, plus SwiftMath's default Latin Modern font, metrics, and bundled font licenses. It removes the other highlight themes, alternate math fonts, and SwiftMath's package-development conversion script. Source dependencies remain unchanged and every clean build reproduces the same pruning step.

Release builds generate a dSYM and then apply non-global symbol stripping to the installed executable. Debug builds remain unstripped. The dSYM and executable UUIDs must match before a release artifact is accepted.

The app is distributed outside the Mac App Store, uses the hardened runtime, and is intentionally not sandboxed. It is signed with no entitlements.

## Stable GitHub release

[RelayBar 2.0.1](https://github.com/lx2026/RelayBar/releases/tag/v2.0.1) is the stable universal Mac app for macOS 14 or later. GitHub, the signed feed, the website and the Homebrew tap point to the same notarized ZIP. [RelayBar 1.6.0](https://github.com/lx2026/RelayBar/releases/tag/v1.6.0) remains available for macOS 13. [Release checks](../../verification/152-relaybar-2.0.1.md)

A stable release starts from a clean commit with consistent marketing version,
monotonic build number, bundle identifier, and deployment target. Any
post-freeze application change requires a new build number and a complete
rebuild and notarization.

Before tagging, run the complete tests, a warnings-as-errors Release
build, property-list and license checks, resource-pruning checks, executable
and dSYM UUID comparison, and `git diff --check`.

`./scripts/notarize-release.sh` submits the pre-staple archive, waits for Apple,
staples and validates the app, then replaces the submitted ZIP with a final
archive containing the stapled app. Compute the published SHA-256 only after
that final rebuild. Verify the final ZIP through clean extraction, the supported
architectures (arm64 and x86_64), version and
build, timestamped hardened-runtime signature,
stapled ticket, Gatekeeper, bundled notices and resources, and launch.

`build-app.sh` re-signs Sparkle's Installer and Downloader XPC services,
Autoupdate tool, Updater app, and framework inside-out before signing RelayBar.
Every nested boundary and the final bundle must pass strict code-signature
verification. Appcast generation accepts only the final archive rebuilt after
stapling; never sign a pre-notarization or pre-staple ZIP. `update-appcast.sh`
refuses an archive without a valid stapled ticket, from another team, or with
other updater settings, and a signing key that differs from `SUPublicEDKey`,
before Sparkle signs anything. Script tests with stand-in tools cover those
refusals and an unchanged `docs/appcast.xml` after a failed feed verification
or a failed copy. Production
verification checks the feed signature before downloading and validating every
retained enclosure.

Create an annotated version tag on the verified release commit. A stable GitHub
release contains one immutable `RelayBar.zip`, is neither a draft nor a
prerelease, and must not have its asset replaced in place. Independently
download the public asset without repository credentials, compare its SHA-256
and bytes with the verified local archive, and repeat signature, ticket,
Gatekeeper, metadata, and architecture checks before updating public links or
the Homebrew cask.

Publication order is strict:

1. verify, notarize, staple, and rebuild the final ZIP;
2. create the immutable stable GitHub release asset and independently compare
   it byte-for-byte with the final ZIP;
3. run `update-appcast.sh` against that public URL, review the retained entries,
   and publish the signed `docs/appcast.xml`;
4. verify the public feed and complete a prior-build update before changing
   website claims or the Homebrew cask; and
5. update Homebrew to the same URL and SHA-256, then repeat install, update,
   signature, Gatekeeper, and uninstall checks.

Build numbers in the appcast are monotonic. Published assets and feed entries
are immutable; corrections use a higher build and a newly notarized archive.
Release notes, direct download, appcast enclosure, and cask must resolve to the
same version and bytes.

RelayBar 1.3.0 and older have no updater. The first Sparkle-enabled release is
a manual bridge advertised through the website, GitHub release, and Homebrew;
only that release and newer can use the in-app path.

### Update-signing key custody and recovery

The private EdDSA key stays in the maintainer's login Keychain under account
`com.lx2026.RelayBar`; only its public key is committed. Before publishing the
first update, export one encrypted offline recovery copy with Sparkle's
`generate_keys --account com.lx2026.RelayBar -x <secure-path>`, verify a restore
on an isolated maintainer environment, and record its custodian without putting
the path, key, or Keychain password in the repository or CI logs.

If the EdDSA key is lost but uncompromised, restore that backup. If it is
suspected compromised, stop appcast publication immediately, generate a new
key, and ship a higher build that embeds and signs with the new key while
retaining the same valid Developer ID identity; Sparkle's code-signing
continuity establishes the rotation. If both trust paths are compromised,
disable the feed and require a manually downloaded notarized recovery build.
Never remove an EdDSA key from a build that already participates in the update
chain.

## One app

RelayBar 2.0.0 is the first stable release with the reader inside the Mac app. It uses the existing bundle identifier, Sparkle feed and Homebrew cask. The earlier separate reader is no longer needed. RelayBar leaves its folders, settings, comments and archives in place and does not import them.

## Homebrew cask

The maintainer-owned `lx2026/homebrew-tap` repository publishes
`Casks/relaybar.rb`. The cask installs the same immutable, versioned
`RelayBar.zip` attached to the stable GitHub release and pins its SHA-256. It
uses the standard `app "RelayBar.app"` artifact plus
`uninstall quit: "com.lx2026.RelayBar"`, declares the real macOS minimum, and
does not bypass quarantine, re-sign the bundle, run custom lifecycle scripts,
or remove RelayBar user data. During an upgrade, Homebrew quits and records a
running registered RelayBar, replaces and registers the bundle, then reopens
only that successfully quit app. An initially stopped app stays stopped, and
`brew upgrade --cask --no-quit` remains an explicit user override. Homebrew
captures uninstall artifacts in the receipt at install time; changing the tap
does not retrofit a legacy receipt, so an installation made before the quit
directive needs one reinstall or a manual quit for its first later upgrade.

After publishing and independently verifying a stable release:

1. update the cask version and SHA-256 to that exact release archive;
2. confirm its URL, homepage, macOS requirement, and app artifact;
3. run Homebrew style plus strict online and signing audits;
4. test install, launch, version, Gatekeeper, running-app upgrade/relaunch,
   stopped-app upgrade, and uninstall behavior; and
5. confirm the extracted archive and cask installation contain the same signed
   application.

The cask must not declare `auto_updates true` until a Homebrew-installed
Sparkle-enabled build passes the complete in-app flow. Until then users update
with `brew upgrade --cask lx2026/tap/relaybar`. Once enabled, the cask still
pins and audits the same immutable stable archive; the updater never invokes
Homebrew or guesses the installation source.

## Project Website

The GitHub Pages site is a build-free static site under `docs/`. Its
`index.html`, `styles.css`, and local image assets are sufficient to render the
page; it does not require a generated page runtime or third-party font request.
The primary and secondary downloads and the Homebrew command point to stable RelayBar 2.0.1. The site lists the macOS minimum, the in-app update path and release notes. Screenshots use sample data. Pages serves the publishing branch’s `docs/` directory.

## iPhone and iPad development

The [Duo verification](../../verification/155-mobile-navigation.md#duo-installation) covers the mobile upgrade and launch.

The mobile target uses `Apps/RelayBarMobile/App/Version.xcconfig` for both build configurations. From the repository root, build it against the installed iOS Simulator SDK without launching a device:

```sh
xcodebuild -project Apps/RelayBarMobile/RelayBarMobile.xcodeproj -scheme RelayBarMobile \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath .build/mobile-ios \
  CODE_SIGNING_ALLOWED=NO build
```

Run `./scripts/test.sh mobile`, `./scripts/test.sh transport` and `./scripts/test.sh shared` on the Mac. The transport tests bind chosen port numbers on the one loopback port space, so the script runs that suite one test at a time. Generate the off-screen phone and iPad gallery with `swift run --package-path Apps/RelayBarMobile ScreenGallery .build/screens`. Record physical-device results in the [mobile checklist](../../verification/mobile-device-checklist.md).

The `RelayBarMobileUITests` scheme exercises Continue, PDF search, rotation, hidden files, sidebar transitions, scrolling and split resizing with the in-process demo host. The sidebar and divider tests record `XCTHitchMetric` separately on a physical iPad. The compact outline check covers the full, reduced and off app settings. Simulator runs check interaction and geometry only. Set `IPAD_SIMULATOR_UDID` to an existing compatible iPad from `xcrun simctl list devices available`. This command runs the test on that device without cloning it.

```sh
xcodebuild -project Apps/RelayBarMobile/RelayBarMobile.xcodeproj -scheme RelayBarMobileUITests \
  -destination "platform=iOS Simulator,id=${IPAD_SIMULATOR_UDID}" -parallel-testing-enabled NO test
```

Preview the archive step with `./scripts/archive-mobile.sh --dry-run`. For a signed archive, the maintainer supplies the confirmed boolean encryption declaration in the app’s Info.plist, sets `DEVELOPMENT_TEAM` and installs the appropriate local signing assets. Run `./scripts/archive-mobile.sh` to create `.build/RelayBarMobile.xcarchive`. Export, upload, TestFlight distribution and App Store publication require explicit maintainer approval. [Export compliance](../../release/mobile/export-compliance.md)

Keep automatic build-number management off. Check the signed archive against the export compliance declaration before uploading.

Use a local copy of the [release status template](../../release/mobile/status.html). Keep the upload and review milestones separate.

### iOS App Review checklist

- Check the exported app’s entitlements and embedded extensions against the [review notes](../../release/mobile/review-notes.md). RelayBar forwards individual connections over SSH. It has no VPN feature and collects no VPN data.
- Keep that clarification and the sample walkthrough in App Review Information → Notes. Reload the version and verify the saved text, build number and manual release setting.
- If Apple flags VPN functionality, also reply in the submission’s message thread. Verify the posted reply and record Apple’s review status separately from public release.

## Going back to an earlier build

A build with Task 120's plugin kernel reads every saved file build 44 wrote. Going back the other way loses
settings: after a newer build has run, build 44 shows every RelayBar preview limit as its default, and the mobile app
of build 44 drops pinned places, websites, certificates and prompts the next time it saves. Nothing converts the
files back; keep a copy of the preferences before installing a newer build if going back may be wanted.

## Release and installation history

Local builds 64–80 covered Screen, Files and the menu bar. See the [verification index](../../verification/README.md) for test coverage. Installation receipts stay local.

On 2026-12-15, **RelayBar 2.0.1 (79)** replaced local candidate 78 after a backup and normal quit. The installed app passed strict signature, ticket, Gatekeeper, launch, saved profile and all eight broker checks. [Task 152 verification](../../verification/152-relaybar-2.0.1.md)

On 2026-12-15, **RelayBar 2.0.1 (78)** replaced local candidate 76 after a backup and normal quit. The installed app passed strict signature, ticket, Gatekeeper, launch, saved profile and all eight broker checks. [Task 152 verification](../../verification/152-relaybar-2.0.1.md)

On 2026-12-13 the development MacBook installed **RelayBar 2.0.0** from the stapled universal archive after a backup and normal quit. Signature, ticket, Gatekeeper, launch, profile checksums and all eight SSH broker checks passed. [Release and interface verification](../../verification/140-relaybar-2.0.0.md)

On 2026-12-12, **RelayBar 2.0.0 Beta 9 (63)** replaced build 62 locally and shipped as a [manual download](https://github.com/lx2026/RelayBar/releases/tag/v2.0.0-beta.9) from `15394d1d`. It adds Keep Awake and VNC. The notarized public archive matched the local ZIP and the installed app passed all eight broker checks with the interface check pending. [Release verification](../../verification/132-relaybar-2.0.0-beta-9.md)

On 2026-12-12, **RelayBar 2.0.0 (62)** replaced build 61 on the owner’s Mac for [Task 131](../../verification/131-keep-awake.md). The universal app adds Keep Awake. Apple accepted the submission and the installed app passed signature, staple, Gatekeeper and all eight remote file checks. The nine saved profiles were unchanged. Nothing was published.

On 2026-12-11, **RelayBar 2.0.0 (61)** replaced build 60 on the owner’s Mac for [Task 128](../../verification/128-direct-vnc-and-editing.md). Apple accepted the universal Developer ID build from the working tree based on `869d2285`. The verified backup is `.build/app-backups/RelayBar-build60-20261211-233819.app`. Build 60 quit normally. Build 61 relaunched in the background with both preference hashes unchanged. Signature, ticket, Gatekeeper, dSYM, renderer resources and eight installed broker checks passed. The installed interface check exited 0 with 177 passed, zero failed and 14 skipped as unproven. Nothing was published.

On 2026-12-11, **RelayBar 2.0.0 (60)** replaced build 59 on the owner’s Mac for [Task 127](../../verification/127-vnc-resolution-and-zoom.md). Apple accepted the universal Developer ID build from the working tree based on `869d2285`. The verified backup is `.build/app-backups/RelayBar-build59-20261211-221648.app`. Build 59 quit normally and build 60 relaunched in the background. Both preference files matched their original hashes. Signature, ticket, Gatekeeper, dSYM, renderer resources and all eight installed broker steps passed. The installed interface check exited 0 with 177 passed and 14 skipped as unproven. Nothing was published.

On 2026-12-11, **RelayBar 2.0.0 (59)** replaced build 58 on the owner’s Mac for [Task 126](../../verification/126-motion-and-library-icons.md). Apple accepted the universal Developer ID build from the working tree based on `869d2285`. The verified backup is `.build/app-backups/RelayBar-build58-20261211-212857.app`. Build 58 quit normally and build 59 relaunched in the background. Both preference files matched their original hashes. Signature, ticket, Gatekeeper, dSYM, renderer resources and all eight installed broker steps passed. The installed interface check exited 0 with 177 passed and 14 skipped as unproven. Nothing was published.

On 2026-12-11, **RelayBar 2.0.0 (58)** replaced build 57 on the owner’s Mac for [Task 124](../../verification/124-viewer-passwords.md). Apple accepted the universal Developer ID build from the working tree based on `869d2285`. The verified backup is `.build/app-backups/RelayBar-build57-20261211-180715.app`. Build 57 quit normally. Build 58 relaunched in the background with preferences unchanged. Signature, ticket, Gatekeeper, dSYM, renderer resources, three product-name tests and all eight live broker checks passed. The installed interface check passed 177 rows with 14 skipped as unproven. Nothing was published.

On 2026-12-11, **RelayBar 2.0.0 (57)** replaced build 55 on the owner’s Mac for [Task 123](../../verification/123-server-viewers.md). The build uses the working tree based on `869d2285`. Apple accepted the universal Developer ID build. The clean archive and installed copy passed signature, ticket and Gatekeeper checks. Both executable UUIDs matched the dSYM. The verified build 55 backup is `.build/app-backups/RelayBar-build55-20261211-173859.app`. Build 55 quit normally and build 57 relaunched in the background. Both preference files were unchanged. All eight live broker checks and three product-name tests passed. The installed interface check passed 177 rows with 14 skipped as unproven. Nothing was published.

On 2026-12-11, **RelayBar 2.0.0 (55)** replaced build 54 on the owner’s Mac for [Task 120](../../verification/120-a-new-capability-is-a-small-plugin.md). This local build uses the working tree based on `869d2285`. Build 54 was backed up and verified at `.build/app-backups/RelayBar-build54-20261211-150047.app` and quit normally. Apple accepted the universal Developer ID build. Both executable UUIDs matched the dSYM. The installed copy matched the signed executable, passed strict signature, stapled ticket and Gatekeeper checks, and relaunched in the background. Both preference JSON files matched their pre-install hashes. All eight live SSH steps passed through the helper. All three product-name tests passed. The installed interface check exited 0 with 176 passes, no failures and 14 unproven rows listed in the verification record. No release was published.

A record of what was published and installed, newest first. It names the separate reader app the betas up to 2.0.0 Beta 6 shipped beside RelayBar, and is left as written.

On 2026-12-11, **RelayBar 2.0.0 (54)** replaced build 53 locally (working tree on `codex/phase-1b-2b-sleeps-and-store-cleanup`, based on `origin/main` `2bda51d4`). It lands the first major slice of the revised Task 120: migrates `LibraryStore` to Swift `@Observable` (removing `OperationActivity`, forwarding accessors, and manual `objectWillChange` sinks, with `StoreObservationTests`), unifies local folder children onto `localFolders.results` and retires `FolderTreeBuilder`, removes confirmed-dead code and unused kernel primitives (`TypingFields`, `Slot.drained`, `ActionNeed.session`, `PluginDescriptor.requires`, `Plugin.settings`, `PreferenceStore.settings/update`, dead `ReaderScanningFeature.scan`, unread `HostAssetResult.companions`), shares comments/PDF/thumbnail/clipboard/shortcut helpers in `Packages/AppComposition`, deduplicates `ObsidianMarkdownCompatibility.swift` (byte-for-byte identical rendered PNGs) and Mac/mobile UI/transport boilerplate, closes both open UX parity rows (mobile notebook/table fallback to text when their preview node fails; shared switchable Comments plugin), moves `RemoteFileBroker` to session-lifetime listing retention without client stale-renewal churn, replaces static `GiveActions` fibers with `FeatureRuntime.registerStatic` (guarded by `ActionPlacementGoldenTests`), collapses the seven `Session*` keys into `RelaySession`, and wires Comments directly without `PageTools` — reducing total production Swift (`Sources/`) to 70,390 lines (−5,254 vs `a277a317`'s 75,644 lines; −2,798 vs `origin/main`'s 73,188 lines). Apple accepted the notarization submission, and the stapled copy in `/Applications/RelayBar.app` passed strict `codesign`, `stapler validate`, Gatekeeper (`Notarized Developer ID`), and `ProductNameTests`. Build 53 is backed up under `.build/app-backups/` and quit normally; RelayBar relaunched in the background with identical owner defaults and untouched preference files. From the installed copy, `--check-remote-files` passed all 8 steps against a live host (answered through the helper) and exited 1 for a non-existent host. `--check-interface` was not started while the owner was active at the Mac and remains unproven on build 54 until run. Nothing was published.

On 2026-12-10, **RelayBar 2.0.0 (53)** replaced build 52 locally. It collapses the reader's `LibraryStore` wrapper layer (removing the five separate environment-object store parts, `LibraryServices`, `LibraryPlaceServices`, `StoreParts`, and unused `ViewEvaluations` while keeping high-frequency operation-strip updates isolated on `OperationActivity`) for a net reduction of 756 production Swift lines in `Apps/RelayBar/Sources/`, and replaces racy bare `Task.sleep` and `Thread.sleep` waits across eleven RelayBar and ReaderKit test suites with deterministic gates and condition waits. Apple accepted the submission, and the stapled copy in Applications passed the strict signature, stapled-ticket, Gatekeeper and `ProductNameTests` checks. Build 52 is backed up under `.build/app-backups/` and quit normally. The owner's preference documents and defaults were identical before and after. From the installed copy, `--check-remote-files` passed all eight steps against a live host (answered through the helper) and exited 1 for a non-existent host. `--check-interface` was not started while the owner was active at the Mac and remains unproven on build 53 until run. Nothing was published.

On 2026-12-10, RelayBar 2.0.0 (51) shipped as Beta 8 from `e25e6582`. Its app code is build 50's: an ordinary deinit where the isolated one aborted the process on macOS 14 and 15, ⌘F staying in the full-screen viewer with every letter typed after it kept, the app's own shortcuts ahead of the page's, and the image viewer's fade. It is the archive installed locally the same day, a notarized manual download for macOS 14 or later; stable 1.6.0, the update feed and the Homebrew cask are unchanged. [Release verification](../../verification/123-relaybar-2.0.0-beta-8.md)

On 2026-12-10, **RelayBar 2.0.0 (52)** replaced build 51 locally. It fixes the start-page library/selection race by initializing start libraries synchronously on mount and updating synchronously on revision changes, separates library-search throttle sleeps from debounce waits, adds `SO_REUSEADDR` to `RelayWebRoutes` listeners, serializes `RelayTransportTests` under `RelayTransportSuite`, removes the leftover source-code scanner (`SwiftOutline`, `SourceScans`) and Task 120 migration goldens, moves test/gallery support targets out of `Sources/`, and gates wall-clock/hardware perf budgets behind `RELAYBAR_BENCH=1`. Apple accepted the submission, and the stapled copy in Applications passed the strict signature, stapled-ticket, Gatekeeper and `ProductNameTests` checks. Build 51 is backed up under `.build/app-backups/` and quit normally. The owner's preference document and defaults were identical before and after. From the installed copy, `--check-remote-files` passed all eight steps against a live host (answered through the helper) and exited 1 for a non-existent host. `--check-interface` was not started automatically while the owner was active at the Mac and remains unproven on build 52 until run. Nothing was published.

On 2026-12-10, RelayBar 2.0.0 (48) shipped as Beta 7 from `071d4190`, the first beta that is one app. It is the archive installed locally the same day, a notarized manual download for macOS 14 or later; stable 1.6.0, the update feed and the Homebrew cask are unchanged. [Release verification](../../verification/121-relaybar-2.0.0-beta-7.md)

On 2026-12-01, Frame 2.0.0 (34) and RelayBar 2.0.0 (35) shipped as Beta 6 from `e5979d8`. Both are notarized manual downloads. [Paired release verification](../../verification/097-paired-macos-beta-6.md)

On 2026-12-10, **RelayBar 2.0.0 (50)** replaced build 49 locally from `a8ab8e3c`. It ends an observation of a plugin collection from an ordinary deinit, because the isolated one aborted the process on macOS 14 and 15 (seen in the test process on the build machine, which runs macOS 15; not seen in the app); the image viewer drops the image beneath when the fade over it ends; and the transport's deadlines read one clock, which is real time in the app. Apple accepted the submission, and the stapled copy in Applications passed the strict signature and Gatekeeper checks. Build 49 is under `.build/app-backups/` and had quit the ordinary way. The owner's preference documents and defaults were the same before and after. From the installed copy, `--check-remote-files` passed all eight steps against a live host, and `--check-interface`, started by the idle rule, exited 0 with 176 rows passed, none failed and 14 skipped as unproven (the status item's popover, rows that need a host, a refused link and a file with no preview). Nothing was published.

On 2026-12-10, **RelayBar 2.0.0 (51)** replaced build 50 locally from `e25e6582`, with the same app code and a new build number, as the archive published as Beta 8. Apple accepted the submission, and the stapled copy in Applications passed the strict signature and Gatekeeper checks and holds the archive's executable byte for byte. Build 50 is under `.build/app-backups/` and had quit the ordinary way. The owner's preference documents and defaults were the same before and after; the reader's catalog database was rewritten when the app opened it. From the installed copy, `--check-remote-files` passed all eight steps against a live host, and `--check-interface`, started by the idle rule, exited 0 with 176 rows passed, none failed and 14 skipped as unproven (the status item's popover, rows that need a host, a refused link and a file with no preview).

On 2026-12-10, **RelayBar 2.0.0 (49)** replaced build 48 locally from `2bbe3d12` for Task 122: ⌘F stays in the full-screen viewer, the app's own shortcuts run before WebKit asks the page, and thirteen tests no longer race real time. Apple accepted the submission, and the stapled copy in Applications passed the strict signature and Gatekeeper checks. Build 48 is under `.build/app-backups/` and had quit the ordinary way. The owner's preference documents and defaults were the same before and after. From the installed copy, `--check-remote-files` passed all eight steps against a live host and exited 1 for a host that does not exist. `--check-interface` ran under its idle rule and exited 0: of 190 rows 176 passed, none failed and 14 were skipped as unproven (the status-item popover, rows that need a host, a refused link, a file with no preview). Beta 7 (build 48) remains the published release. [Record](../../verification/122-typing-straight-after-find-keeps-every-letter.md)

On 2026-12-10, **RelayBar 2.0.0 (48)** replaced build 47 locally from `071d4190`: the same plugins with a smaller composition kernel, fewer layers between the reader and its store and hosts, and lighter tests. Apple accepted the submission, and the stapled copy in Applications passed the strict signature and Gatekeeper checks. Build 47 is under `.build/app-backups/` and had quit the ordinary way. The owner's preference documents and defaults were the same before and after. From the installed copy, `--check-remote-files` passed all eight steps against a live host and exited 1 for a host that does not exist. `--check-interface` then ran under its idle rule and exited 1: of 190 rows 171 passed, 5 failed and 14 were skipped. The four menu-key rows build 45 failed pass; the five failures are the ones known before Task 120 (typing at once after ⌘F in four stages, and opening RelayBar again taking 5.0 s). The owner chose to publish with those two listed as known issues.

On 2026-12-10, **RelayBar 2.0.0 (47)** replaced build 46 locally from `d7a1c3bc`, adding comments as a tool on a page. Build 46 (`418e8c1d`: search sources as plugins, menu items present as soon as the window is key, and typing after ⌘F) had replaced build 45 twenty minutes earlier. For both, Apple accepted the submission, the stapled copy in Applications passed the strict signature and Gatekeeper checks, the build before is under `.build/app-backups/`, the owner's preference documents and defaults were the same before and after, and `--check-remote-files` passed all eight steps against a live host and exited 1 for a host that does not exist. Build 46 was not running when it was installed over 45; build 46 quit the ordinary way for 47. `--check-interface` has not run on either: on build 47 it refused with exit 3 because the screen was locked. Build 47 is installed but not done, and the fixes for the rows build 45 failed are unproven on screen. Beta 6 remains the published release.

On 2026-12-09, **RelayBar 2.0.0 (45)** replaced build 44 locally from `52bc20c0` for the first stages of Task 120: viewers behind one slot, PDF as a plugin and the file actions written once. Apple accepted the submission, and the stapled copy in Applications passed the strict signature and Gatekeeper checks. Build 44 is under `.build/app-backups/`; RelayBar was not running when the copy was made. The owner's preference documents and defaults were the same before and after. From the installed copy, `--check-remote-files` passed all eight steps against a live host and exited 1 for a host that does not exist. `--check-interface` then ran and exited 1: of 190 rows 167 passed, 9 failed and 14 were skipped. Four failures were new (no menu item for ⇧⌘O right after the window opened, and none for ⌘W or ⌘Z right after it reopened) and five were known (typing at once after ⌘F in four stages, and opening RelayBar again taking 5.0 s). Beta 6 remains the published release.

On 2026-12-08, **RelayBar 2.0.0 (44)** replaced build 42 locally from `375855e` for Tasks 113 to 116, 118 and 119 and the fix for an SSH child's last output being lost to its own exit. Build 43 was built and never installed. Apple accepted the submission, and the stapled copy in Applications passed the strict signature and Gatekeeper checks. Build 42 is under `.build/app-backups/`; RelayBar was not running when the copy was made. The owner's preference documents and defaults were the same before and after. From the installed copy, `--check-remote-files` passed all eight steps against a live host and exited 1 for a host that does not exist. `--check-interface` has not run on this build: it waits for five minutes without keyboard or pointer use and the owner was at the Mac, so the build is installed but not done, and nothing of these tasks is proven in the installed app. Beta 6 remains the published release.

On 2026-12-08, **RelayBar 2.0.0 (42)** replaced build 41 locally for Tasks 107 and 109 to 112 and the shared wording of Task 117. Apple accepted the submission, and the stapled copy in Applications passed the strict signature and Gatekeeper checks. Build 41 is under `.build/app-backups/` and had quit the ordinary way. The owner's preference documents and defaults were the same before and after. From the installed copy, `--check-remote-files` passed all eight steps against a live host and exited 1 for a host that does not exist. `--check-interface` exited 1 and did not finish: its copy crashed after four of its ten stages, and of the 121 rows that ran 105 passed, 12 failed and 4 were skipped, so the build is installed but not done. Beta 6 remains the published release. [Installed checks](../../verification/107-the-app-checks-its-own-interface.md#second-fix-on-screen)

On 2026-12-07, **RelayBar 2.0.0 (41)** replaced build 40 locally for Tasks 105 and 106. Apple accepted the submission, and the stapled copy in Applications passed the strict signature and Gatekeeper checks; it is signed with no entitlements. Build 40 is under `.build/app-backups/` and was not running when the install began. From the installed copy, `--check-remote-files` passed all eight steps against a live host, its new `home` step first, and exited 1 for a host that does not exist. The owner's catalog, preference documents, saved tunnels and hosts were the same before and after. Beta 6 remains the published release. [Installed checks](../../verification/105-choose-a-host-folder-by-browsing.md#installed-app)

On 2026-12-06, **RelayBar 2.0.0 (40)** replaced build 39 locally for Tasks 103 and 104. Apple accepted the submission, and the stapled copy in Applications passed the strict signature and Gatekeeper checks. Build 39 is under `.build/app-backups/` and had quit the ordinary way. From the installed copy, `--check-remote-files` passed all seven steps against a live host and exited 1 for a host that does not exist, and opening RelayBar again logged `shown asked=reopen`. Beta 6 remains the published release. [Installed checks](../../verification/104-installed-check-without-clicks.md#installed-app)

On 2026-12-06, **RelayBar 2.0.0 (39)** was installed locally for Tasks 099 to 101 and the separate reader app left `/Applications`. Apple accepted the submission; the stapled copy in Applications passed the strict signature and Gatekeeper checks and launched in the background as a menu bar app. Build 36 and the reader app's build 35 are under `.build/app-backups/` in dated directories; both had quit the ordinary way. On its first launch RelayBar copied the reader's settings and catalog (11 library folders, 4 favourites) into its own folder and left the originals as they were. Notarization waited until the Mac's screen was unlocked, because `notarytool` cannot read its keychain profile behind a locked screen. Beta 6 remains the published pair. [Installed checks](../../verification/099-reader-inside-relaybar.md#installed-app)

On 2026-12-05, **RelayBar 2.0.0 (36)** and **Frame 2.0.0 (35)** were installed locally for Task 098. Apple accepted both submissions. The stapled Applications copies passed strict signature and Gatekeeper checks and launched in the background, RelayBar first. The previous installed RelayBar 34 and Frame 33 are under `.build/app-backups/` in dated directories. Beta 6 remains the published pair. [Installed checks](../../verification/098-start-page.md#local-installation)

Public pre-releases on 2026-11-17: **RelayBar 2.0.0 Beta 1, build 26**, published as `v2.0.0-beta.1` with `RelayBar.zip`, and **Frame 2.0.0 Beta 1, build 20**, published as `frame-v2.0.0-beta.1` with `Frame.zip`. Both tags are annotated and point at `5ca8d77`, the commit the archives were built from. Frame was published and checked first, and an anonymous download of each asset equals the verified archive byte for byte. Neither is the repository's latest release: `v1.6.0` remains stable, and the Sparkle feed, `docs/appcast.xml` and the Homebrew cask were not changed, so a 1.6.0 installation is not offered the beta. The owner asked for the beta ahead of native and live-host acceptance, which stays open. See [Task 071 verification](../../verification/071-2.0.0-beta-1-pre-releases.md).

On 2026-11-30, **Frame 2.0.0 (33)** replaced build 32 for local testing of large libraries. Build 32 quit normally in 0.255 s and its signed backup is in `.build/app-backups/2026-11-30-Frame-build-32/Frame.app`. The arm64 build 33 passed strict Developer ID verification and relaunched hidden from Applications. It was installed without notarization. RelayBar remained at build 34. The mobile app built for the iOS SDK. The paired phones and tablets were disconnected. [Large-library verification](../../verification/096-large-libraries.md)

On 2026-11-24, **Frame 2.0.0 (31)** replaced build 30 from the uncommitted Task 095 working tree. The arm64 Release bundle, installed copy and build 30 backup passed strict, deep Developer ID verification. Build 30 quit normally in 0.354 seconds. Its backup is in `.build/app-backups/2026-11-24-Frame-build-30/Frame.app`. Build 31 relaunched in the background from Applications. RelayBar continued running build 34. **RelayBar Mobile 1.0.0 (3)** built for the generic iOS device SDK. The paired iPad was unavailable for installation. [Mobile search, comments and quit verification](../../verification/095-mobile-find-search-comments.md)

On 2026-11-24, **RelayBar 2.0.0 (34)** and **Frame 2.0.0 (30)** replaced builds 33 and 29 from the uncommitted Task 094 working tree. The installer backed up both prior bundles under `.build/app-backups/`. Frame 29 stayed running after two normal quit requests. After the owner saved their work and approved a force-quit, the installer replaced it with build 30. Both installed bundles passed strict, deep Developer ID verification and completed background launches from Applications, RelayBar first. RelayBar is universal and Frame is arm64 only. [Quick Open verification](../../verification/094-frame-quick-open.md)

On 2026-11-24, **RelayBar 2.0.0 (33)** and **Frame 2.0.0 (29)** replaced local builds 32 and 28 from the uncommitted review fixes on `codex/frame-folder-search-comments`. The plain Release scripts produced a universal RelayBar and arm64-only Frame. Both installed bundles passed strict, deep Developer ID verification. Their previous bundles are in `.build/app-backups/`. RelayBar and then Frame completed background launch from Applications. This was a local signed installation without notarization or publication. [Review verification](../../verification/093-remote-search-and-comments.md#review-build-checks)

On 2026-11-24, **RelayBar 2.0.0 (32)** and **Frame 2.0.0 (28)** were installed locally from the uncommitted working tree on `codex/frame-folder-search-comments`. The RelayBar build included `ReaderRemoteReview.swift` through a local Xcode build setting. Both apps were Developer ID signed without notarization and passed strict signature verification in Applications.

On 2026-11-20, notarized universal RelayBar 2.0.0 (31) replaced build 30 on the maintainer's Mac. To launch the installed copy in the background, use `open -g /Applications/RelayBar.app`. The additional `-j` flag requests a hidden launch. [Build 31 verification](../../verification/067-switchboard-popover-settings-window-icon.md#local-installation-build-31)

The earlier installation that day paired universal RelayBar 2.0.0 (30) with Apple-silicon Frame 2.0.0 (27). The paired iPad has the development-signed mobile app 1.0.0 (2). [Verification](../../verification/088-089-ux-parity.md#november-20-reliability-and-interaction-checks)

Local installation on 2026-11-17: **RelayBar 2.0.0, build 26** and **Frame 2.0.0, build 20**, both built from commit `5ca8d77`: merged Tasks 050–070 with only the build numbers raised. Both are universal, Developer ID signed, **notarized and stapled**, passed Gatekeeper after replacement in Applications, and completed launch. They are the archives prepared for the 2.0.0 Beta 1 pre-releases; see [Task 071 verification](../../verification/071-2.0.0-beta-1-pre-releases.md). Builds 25 and 19, from commit `3d140fa` (Tasks 067–069), were installed earlier the same day and are backed up, as are RelayBar build 24 and Frame build 17 before them. The commit ids in these records are those of the pushed history: builds 25 and 19 were made just before a documentation-only edit of the then unpushed commits, from identical application sources. Frame build 19 was installed without a catalog backup, by the owner's decision, because the catalog lives in the shared App Group container, which the installing session cannot read. Frame 2.0.0, build 18, was notarized on 2026-11-16 and never installed. The initial bundle ID change gave Frame a fresh sandbox container; later installations retain it. Native interaction and live-host acceptance remain open. See [RelayBar build 25 evidence](../../verification/067-switchboard-popover-settings-window-icon.md#local-installation-build-25), [Frame build 19](../../verification/068-frame-reader-layout.md#local-installation-build-19) and [2.0.0 installation evidence](../../verification/066-local-notarized-install.md#200-follow-up); earlier installations are recorded in the same records and under [Task 063](../../verification/063-one-markdown-renderer.md#local-installation).

Local-only update on 2026-10-23: **1.6.0, build 17**, paired with Frame **0.1.0, build 11**, uses bridge v5 for batch deletion and arbitrary companion groups. Frame adds session-only temporary cache, native remote video playback, favorite-and-next and smoother review. Permanent Delete remains immediate, Archive/Restore separate and Frame navigation history-neutral. Both signed apps are installed in Applications; they are **not notarized or published**. Release versions and public channels are unchanged. App Group and nested Sparkle signing boundaries are retained. See [Task 055](../../task-specs/archive/055-frame-batch-delete.md); prior deliveries remain in [Task 053](../../verification/053-frame-direct-delete.md), [Task 051](../../verification/051-explicit-frame-history.md) and [Task 050](../../verification/050-frame-viewer-local-install.md).

Task 058's local refactor staging retains RelayBar 1.6.0/20 and Frame 0.1.0/15.
Separate signed archives, a clean universal RelayBar build and an isolated
prior-build Sparkle update have passed. The archives are not notarized for
distribution and have not replaced the Applications bundles or any public
artifact. Homebrew upgrade/relaunch and final native acceptance remain open;
see [Task 058 verification](../../verification/058-composable-app-architecture.md).

### The separate reader app's releases

Frame’s public prerelease is **2.0.0 Beta 6, build 34**, for macOS 14 or later on Apple silicon. It updates by manual download and uses bridge v7 for remote libraries. Each Frame release has its own annotated tag and immutable `Frame.zip` in the shared repository. GitHub lists it as a prerelease. [Frame Beta 6](https://github.com/lx2026/RelayBar/releases/tag/frame-v2.0.0-beta.6)

Beta 3, build 23, is the last Intel-compatible Frame release. [Verification](../../verification/075-frame-2.0.0-beta-3.md)

Starting with build 24, run Frame QA natively on Apple silicon and verify that the executable extracted from `Frame.zip` reports exactly `arm64` and matches the arm64 dSYM UUID. The minimum macOS version is 14.0.
