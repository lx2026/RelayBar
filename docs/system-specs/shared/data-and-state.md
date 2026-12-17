# Data and State

## Persisted forwarding profile

`Tunnel` stores a stable UUID, name, optional group tag, SSH destination, allowed connection arguments, ordered typed forwarding rules, optional Remote SOCKS policy, and Unix-socket settings. Each rule has a stable UUID, explicit kind, tagged TCP-or-Unix listener, and an optional tagged fixed destination.

- Storage: JSON array in `UserDefaults` under `savedTunnels.v2`.
- A group tag is either absent or a normalized string of at most 32 user-visible characters. Normalization trims surrounding whitespace and collapses internal whitespace runs. Line breaks and control characters are invalid.
- Group matching uses a locale-independent case-folded key and retains the first saved spelling. Groups are derived from profile tags; there is no separate group collection, empty-group record, index, or cache.
- Section derivation buckets profiles in one pass, sorts only distinct named groups with localized standard ordering, preserves profile order inside each bucket, and appends Ungrouped last.
- When v2 is absent, the entire `savedTunnels.v1` array must decode before each legacy tunnel is converted to one equivalent Local TCP rule and the v2 collection is written. The legacy value is retained.
- Legacy UUID, name, optional group tag, SSH host, bind, ports, destination, and allowed arguments are preserved. Missing `groupTag` decodes as ungrouped, and missing `additionalArguments` still decodes as an empty array.
- Runtime phase, processes, errors, retries, control paths, browser requests, owned-socket identities, and allocated remote ports are not persisted.

## Runtime ownership

The global forwarding retry limit lives in the versioned preference document
(`preferences.json`), separately from profiles. Its one-time import reads
`sshRetryLimit.v1` from UserDefaults: missing or non-integer values default to
10, and integers clamp to 0–100, preserving 0 as disabled. The legacy value is
retained for recovery. Settings saves the document before the retry-limit
feature applies the new value to the active store. Failed saves leave retry waits intact; successful
changes preserve running processes and allowed retry deadlines. Attempts,
deadlines and monotonic connection-start times remain runtime-only.

`TunnelStore` is main-actor isolated and publishes saved tunnels plus phase by UUID. Each composed profile owns its process lifecycle; the store aggregates:

- desired active profiles;
- master and control processes plus bounded output buffers;
- retry attempts and scheduled tasks;
- pending browser URLs.
- allocated remote ports by profile UUID and rule UUID;
- private control locations and app-owned local socket identities.

The desired-active state lets a retrying profile remain stoppable while no process exists. A metadata-only group mutation updates both the saved and desired-active profile copies without replacing any runtime state. The host catalog derives SSH connections from profile-level host and argument data and continues deduplicating equivalent connections regardless of rule count or group tag.

## Amazon DCV desktops

On Mac, the `dcv.savedAddresses.v1` preference stores normalized direct addresses, most recent addition first. `screen.dcv.labels` holds optional names. Removing a desktop leaves its SSH profile and server untouched. The stream adapter keys optional names and login choices by tunnel and rule identifiers in `screen.vnc.labels` and `screen.vnc.login`. It reads each route from the current saved forward. DCV addresses contain no passwords or query tokens.

On iPhone and iPad, `Preferences.dcvDesktops` holds normalized direct HTTPS addresses, optional names and session fragments. Bookmarks are independent of SSH hosts. The SSH route keeps its port and session ID in the open form only.

## Screen Sharing credentials

Mobile keeps a device-only Keychain record per SSH profile. A Mac login is nested separately from a classic password. Existing classic port records still decode. A store checks the profile and pinned identity again before returning a secret. Clearing Update uses a typed password once. Forget removes the selected port and login method. Removing a profile clears the record. The [Mac store](../modules/server-viewers.md#saved-logins-on-mac) scopes credentials to a forward and checks the current master before reuse.

## Remote host catalog

- Connect to Host keeps a typed address in memory until the broker validates its first listing. A matching SSH host and arguments reuse the existing record. Selecting an SSH alias or a forwarding profile preserves its settings and creates no standalone copy.

- Hosts saved in RelayBar are JSON records in `UserDefaults` under `remoteFiles.savedServers.v1`. Each stores a stable UUID, bounded display name, validated SSH host, and safe connection arguments. The collection is capped at 128 records.
- Hosts of successfully opened folders are JSON records under `remoteFiles.recentServers.v1`. The newest connection is first, equivalent connections collapse by SSH host and arguments, and the collection is capped at eight records.
- Successfully opened remote folders are JSON records under
  `remoteFiles.recentLocations.v1` (the keys keep the names they had when the Remote Files window wrote them). Each stores a stable UUID, normalized
  absolute path, exact SSH connection identity, bounded host display
  metadata, and when the folder was last opened (`openedAt`, absent from
  records written before Task 111), which the catalog hands the reader so its
  start page can order host folders with this Mac's. Equivalent connection-and-path pairs collapse and move to the
  front, and the collection is capped at 16. The reader records a folder once
  per open, only after RelayBar has listed it; failed opens are not recorded.
- Location history stores no listing, listed file name, remote bytes,
  credential, connection state, or upload state. Removing a saved host removes
  its recent host and folder records only; forwarding profiles and OpenSSH
  config remain unchanged. Remove from Recents removes one folder record and
  Clear Recent Locations removes them all; host records stay.
- Forwarding profiles and concrete aliases discovered from `~/.ssh/config` remain external inputs to the catalog. Config aliases are read on refresh and are not persisted as standalone RelayBar hosts.
- The broker's listings are session-only and bounded ([Reader bounds](../modules/reader.md#bounds)); no listing or downloaded content enters `UserDefaults`.
- Fetched originals, transfer byte measurements, deletion fingerprints and
  outcomes are session-only. RelayBar persists no file content, transfer
  history, deletion history, remote filename, or deletion telemetry.
- The pending-deletion deadline and task exist only in memory. Undo invalidates
  the task generation and cancels its five-second wait; it never persists a
  queue or restores a file after server submission.
- The combined picker order is recent, standalone saved host, forwarding profile, then OpenSSH config. The first connection at each SSH-host-and-arguments identity wins.

## Reader comments

Comments on a local or linked document are kept beside it on the machine that holds the document in `.relaybar/comments/<document name>.json`, written only when the person changes a comment and read by any program; the format is in [Reader](../modules/reader.md#comments). The reader keeps no copy: the comments shown, where each was found and the document's hash are held in memory for the document on show and dropped when it changes or the plugin is switched off. Nothing about comments is stored in `preferences.json` other than the plugin choice.
