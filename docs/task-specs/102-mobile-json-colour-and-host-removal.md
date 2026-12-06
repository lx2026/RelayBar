# Task 102: JSON colour and saved-host removal on mobile

Status: Implemented; device install open
Depends on: Task 100 package A

## Outcome

The mobile app shows JSON as the Mac reader does and can remove a saved host.

## Delivery Boundary

Included: the mobile reader's JSON page, the Hosts list, their tests and snapshots, the ledger rows "JSON view" and "Adding and removing hosts".

Excluded: uploading, downloading folders and deleting several files at once on mobile; any Mac change.

## Other apps

- **RelayBar.** Already has both (Task 100). No change.

## Work

1. **JSON.** A `.json` file up to 2 MiB that parses shows through `MarkdownRenderer.jsonDocument`: pretty-printed, keys sorted, coloured in light and dark as on the Mac. A larger file, or one that does not parse, shows as its own text instead of an error.
2. **Hosts.** A saved host can be removed from the Hosts list, with its saved places, recents and stored credentials, after a confirmation that uses the Mac's words ("Remove this saved host?", "Remove Saved Host").

## Acceptance

- The two ledger rows read Same and `./scripts/test.sh parity` reports no row to fix for them.
- Mobile tests cover a sorted, coloured page, the 2 MiB edge, invalid JSON as text and a removed host leaving nothing behind; snapshots light and dark on iPhone and iPad.
- The mobile suite and `git diff --check` pass; the app is installed on the owner's devices as `AGENTS.md` and the device notes say.

## Verification

- `./scripts/test.sh mobile`: 76 Swift Testing tests, 5 XCTests and 17 script tests pass, and so does the WebView check. `JSONAndHostRemovalTests` covers the sorted, coloured shared page, the 2 MiB edge (formatted at exactly 2 MiB, text one byte over, 10 MiB reader limit), invalid JSON as text, and a removed host leaving nothing in preferences, trust pins, Keychain, cache, search index or website data while a second host keeps its own.
- `./scripts/test.sh shared`: 125 XCTests, 2 opt-in skips, no failures, including `testPrettyJSONSortsWithinTheLimit`.
- `./scripts/test.sh parity`: 0 rows to fix. `git diff --check` is clean. The iOS Simulator build of `RelayBarMobile` succeeds.
- `swift run --package-path Apps/RelayBarMobile ScreenGallery .build/screens-102` writes `JSON`, `PadJSON`, `RemoveHost` and `PadRemoveHost` in light and dark, off screen.
- Open: installing on the owner's iPhone and iPad and trying both changes there.
