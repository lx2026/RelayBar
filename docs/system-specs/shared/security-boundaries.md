# Security Boundaries

- RelayBar invokes `/usr/bin/ssh` directly and never invokes a shell.
- Forwarding input becomes typed Local, Local SOCKS, Remote, or Remote SOCKS rules. Persisted profiles and structured settings are validated again immediately before launch.
- Optional group tags are bounded, single-line local display metadata. They are never passed to SSH, SFTP, a shell, or a remote host's connection identity.
- The managed master clears SSH-config forwarding declarations, and its `-F none` control helpers add only the rules visible in RelayBar. Normal connection, identity, host-key, agent, and jump-host configuration remains available to the master.
- The reader's remote file service invokes one owned foreground `/usr/bin/ssh` master per host and bounded `/usr/bin/sftp` children directly with structured arguments and batch input; it also never invokes a shell. An `sftp` child gets `LC_CTYPE=C.UTF-8` when RelayBar's environment has no UTF-8 character type, so it prints names as their bytes rather than octal escapes; nothing else in its environment is added.
- Host values cannot be empty, option-shaped, whitespace-separated, or contain control characters.
- Additional arguments must match the explicit allowlist in `SSHArgumentPolicy`; values must be nonempty and contain no control or newline characters.
- Options that execute commands, choose arbitrary config files, or write logs are blocked.
- The host catalog reads at most 1 MiB from `~/.ssh/config` and exposes at most 256 concrete `Host` aliases. Wildcard, character-pattern, and negated aliases are ignored; RelayBar does not modify the config.
- SSH uses batch mode; password prompts are unsupported.
- Private control sockets live in short, random app-owned directories that are atomically created with `0700` permissions below the user's private macOS temporary directory. Their Unix-socket path check reserves OpenSSH's temporary bind suffix and Darwin's terminating NUL. Control output is bounded and operations time out.
- The remote file service's master clears forwarding declarations, has no forwards of its own, uses `ControlPersist=no`, and accepts channels only through the exact socket path RelayBar passes to its SFTP children. It does not discover, reuse, or alter user-managed multiplexing or forwarding-profile runtime state.
- Host-key verification and authentication occur when that master is established. Multiplexed SFTP children reuse the authenticated transport while retaining the existing path, output, staging, size, and cancellation bounds.
- Normal SSH configuration, known hosts, identity files, and the user's SSH agent remain available.
- Remote paths must be absolute, without control characters, `.` or `..` components, and no more than 16,384 bytes of UTF-8: `RemoteFileRules.validPath` applies this on both sides of the reader's calls and the helper applies the same byte limit. RelayBar's SFTP batch layer has its own, wider limit of 32 KiB. SFTP batch values escape quotes and backslashes. Listing basenames containing path separators or control characters are ignored; absolute listing names are accepted only when they resolve to direct children of the requested folder. Every one of these checks, and every check that a path is inside a root or names the same file as another, works on the UTF-8 bytes and the byte `/` (`PathBytes` in DocumentReview), never on Swift characters: as characters a `/` and a combining mark after it are one, which hid that separator, and two Unicode spellings of one name are equal, though the host holds them as two names. A path is inside a root when its bytes begin with the root's and a `/`, something follows, and no part of what follows is `.` or `..`; the root itself is not inside it. A listing's `ls -la` fields are split at ASCII spaces and tabs.
- Remote listings are capped at 10,000 supported entries, 32 KiB per line, and 4 KiB per entry name; negative sizes are rejected. Captured output is capped at 8 MiB for the broker's services and captured SFTP diagnostics at 1 MiB. An original the reader fetches to show is bounded by the broker's 100 MiB per-file limit; a download or an export has no size limit.
- Command output and fetched originals use private temporary directories. An original's local file takes the requested file's own name, the last component of its remote path, inside a new private folder. Any other name, such as a path-shaped name in a helper or host reply, is refused before transfer, so a reply cannot choose where RelayBar writes, and cleanup removes exactly the folder RelayBar created. Downloads use a hidden `0700` staging directory beside the chosen destination and replace existing content only after success.
- Upload accepts one local regular non-symbolic-link file, validates the complete
  remote path, and uses a unique exact same-directory staging name. A new name
  is published only with the advertised SFTP hard-link extension; an explicitly
  approved regular-file replacement is published only with advertised POSIX
  rename. Observed directories and symbolic links, missing extensions, master
  replacement before publish, and raced-in hard-link targets fail closed.
- Upload capability detection parses only exact extension-advertisement lines
  from an app-controlled debug-level-2 probe tied to the current owned master.
  Debug lines are removed from user-visible errors and are not persisted or
  logged by RelayBar.
- Upload cleanup removes only the exact app-generated staging path, without a
  shell, wildcard, recursion, or remote arbitrary command. Confirmed
  publication wins over a late cancellation; otherwise cancellation reports
  no publication, and cleanup uncertainty is explicit. App termination waits
  for in-flight upload cleanup before retiring the SSH master.
- Upload staging progress measures only the exact app-generated staging path
  through the required owned master. Measurements are serialized, bounded,
  limited to twice per second, advisory only, and cannot determine upload
  success or weaken publication and cleanup guarantees.
- Remote deletion accepts only regular files from a listing the broker keeps.
  A five-second Undo in the reader precedes every deletion; Undo, leaving the
  library or quitting during that wait submits nothing. Closing the window
  leaves the reader running, so the wait goes on and its batch is sent.
  The helper checks each file against its listing fingerprint before
  unlinking it ([Reader](../modules/reader.md#host-behavior)); on a host
  without Python 3 the broker revalidates exact path, regular-file kind, size
  and printed modification time with an SFTP stat immediately before one
  quoted SFTP `rm` per file. Directories, links, wildcards, recursion, shells,
  recovery after submission, and automatic retry are absent. Only an
  acknowledged result is called deleted; server rejection, pre-submission
  failure, and an unknown post-submission outcome remain distinct.
  The companions deleted or archived with a picture are grouped by the
  picture's own bytes (`AssetCompanionNames`, shared with the mobile app): a
  sidecar spelled in another Unicode form of the picture's name is another
  file and stays out, and two pictures whose names differ only in spelling
  both get no companions.
- Cancellation, failure and app quit clean up owned temporary content; closing the reader window ends nothing, so its content stays until the work that owns it ends or RelayBar quits.
- Markdown accepts UTF-8 without NULs. HTML-looking spans, including multi-line tags and tags in link labels, are escaped before parsing so raw tags stay literal and never execute; Obsidian embeds never load. Both readers pass ordinary Markdown images through (`images: .passthrough`), so an image loads as the document view's content policy allows: in RelayBar from the document's library and over HTTP or HTTPS, in the mobile app only from the document's host or as data. Mermaid never executes. The rendered page is static HTML with no script.
- The reader's document view gives each library its own custom-scheme host and serves a request only from the library whose host it names, so a page still on show while another library loads cannot read that library's files.
- JSON is data: the reader pretty-prints a file up to 2 MiB that parses and otherwise shows its text; it never executes content, resolves references, or fetches a document-controlled resource.
- In the reader's document view a clicked HTTP, HTTPS or mail link is handed to macOS; the page itself never navigates. Private wiki, tag, footnote, math and Copy references carry a random per-page capability token; remote-authored forgeries remain inert.
- Syntax highlighting is limited to 64 KiB from an explicit supported language and 128 labelled blocks per document, using a bundled highlighter without DOM or network access.
- Math is syntax-validated and limited to 4,096 characters per formula, 256 formulas per document, 32 levels of nesting, and bounded output dimensions; formulas using colour commands are not typeset, because the typesetter can stop the process on them. Named and inline footnotes, internal links, and embed placeholders are also count-bounded; invalid and overflow content remains readable source.
- Rendering dependencies use exact package versions and their notices are bundled with the app.
- RelayBar never reads, copies, logs, or stores private-key contents.
- Newly imported and manually created TCP listeners default to explicit loopback. Each explicit non-loopback listener is called out with its local or remote location.
- Local SOCKS lets reachable clients request outbound TCP connections from the SSH server. RelayBar does not provide SOCKS UDP association or control whether clients delegate hostname resolution.
- Remote SOCKS lets reachable server-side clients request outbound TCP connections from the Mac. Every such profile requires and displays an effective validated `PermitRemoteOpen` policy.
- Remote non-loopback listeners may expose Mac-side destinations and require compatible server `GatewayPorts` policy.
- Unix paths are absolute and single-line. RelayBar forces OpenSSH's broad `StreamLocalBindUnlink` behavior off, refuses every pre-existing local filesystem entry, and removes a created local socket only while its recorded device, inode, and socket type still match. An imported or selected unlink request permits only another app-owned cleanup attempt during the current run. Remote socket cleanup is controlled by OpenSSH and the server.
- Browser launch fixes the scheme to HTTP, falls back to `localhost` for wildcard local binds, and is unavailable for SOCKS, Unix, or remote listeners.
- Website Labels (a plugin, off by default) is the only code in RelayBar that sends a request through a forwarded port without a click. While a profile is running it sends one plain HTTP GET to each rule that Open Website supports, when the profile starts running and every 30 seconds after. It asks only `127.0.0.1`, `localhost` and `::1`; a rule bound to any other address is not asked, and HTTPS is never used, so no certificate is evaluated and nothing is fetched on a certificate's behalf. The request carries no cookies, no credentials, no cached state and no user information from the URL; its `User-Agent`, `Accept` and `Accept-Language` are fixed values that do not name the app, its version, the system or the person's languages. It bypasses any configured proxy, is given three seconds, and reads at most 64 KiB. A redirect is followed only as a new request of the same kind to the same host and port, at most three times; the request a server proposes is never sent. No authentication or trust challenge is answered: a server that asks for credentials counts as an answer and is not asked again. The page title is treated as remote text: control and invisible formatting characters are removed and it is cut to 40 characters. Nothing read is stored. At most four requests run at once, each request's session is torn down before the request is considered finished, and a result that arrives after its profile stopped or the plugin was switched off is dropped.

## The reader in RelayBar's process

Since Task 099 the reader runs inside RelayBar, in one process that is not sandboxed. Until then it was a separate app, and two boundaries stood between it and RelayBar.

- **What the sandbox gave.** The separate reader could read only the folders a person chose in an open panel (kept as security-scoped bookmarks), its own container and its app group. It could not read `~/.ssh`, the SSH agent's socket or any other file, and it could not start a process. A fault in its own code while it decoded a hostile image, parsed a document or read a reply from a host was held to that much.
- **What the pairing gave.** RelayBar served remote files to it over a private Unix socket. RelayBar checked the peer's code signature on each connection, asked once before the reader could reach remote folders, and offered Revoke in Settings. The reader saw opaque host ids, never credentials, aliases or SSH arguments.

Both are gone. The socket, the signature checks, the consent prompt, Revoke, the handoff and start-page nonces, the version and capability checks and both URL schemes were removed, not kept behind a shim. What guards remote content now:

- **The broker.** The reader asks for remote files with typed calls on its session with `RemoteFileBroker` (`RemoteFileHost`), which applies the same checks as before: host ids are digests of saved hosts and nothing else, every path is absolute, single-line and checked against the library root by byte (a root in another Unicode spelling is another folder, and a listed entry is found only under its own spelling), call and reply counts are bounded, and the limits in [Reader bounds](../modules/reader.md#bounds) hold (100 MiB per original fetched for viewing, 8 MiB of helper output, 10,000 listing entries, four active calls). Upload and download, which have no size limit, reach only a folder or file RelayBar has listed on that host, and go through RelayBar's staged SFTP upload and download; the local path is the one the person chose in the reader's panel, written with RelayBar's rights. Adding a host goes through the same checks as RelayBar's Add SSH Host. `home(sourceID:)` runs one SFTP `pwd` on a saved host, on hosts with and without Python 3, and returns the folder SFTP starts in, the login's home, only when it is a valid absolute path; it lists nothing and opens no library. Add Path…'s folder list is the reader's own listing of the folder the person typed, under the same checks and limits as any other listing. The reader still rejects a reply that repeats a path or names one it did not ask for. SSH configuration, keys and arguments stay inside RelayBar's SSH code; the reader's code is given none of them, though nothing but the code's structure now keeps it from asking.
- **The web views.** Documents render as before: Markdown as a static page with no script, HTML in an ephemeral, non-persistent web view, with each library under its own custom-scheme host. The content policy RelayBar sends with every document allows scripts (inline, `eval`, and from the library, HTTP or HTTPS), styles, images, fonts and media from the library, HTTP and HTTPS (images and media also from data or blob URLs, fonts from data URLs), connections to the library, HTTP, HTTPS and WebSocket (`ws:`, `wss:`) servers, and workers only from blob URLs; it forbids frames, objects, form submission and a base URL, and anything else it does not name. Page scripts run in WebKit's own content process, which macOS sandboxes whatever the app is. The page's only message handler reports a blocked resource; the outline and comment handlers live in a separate script world the page cannot reach. No handler reads files, runs commands or writes the clipboard.
- **The helper.** Remote work runs in the fixed Python helper RelayBar starts over its own SSH connection, with JSON on standard input and no shell. It keeps every path inside the library root, follows no symbolic link below it, and runs under 30 seconds of CPU, 50 seconds of wall time and, on Linux, 2 GiB of address space. On a host whose shell cannot find `python3` the broker uses the window's SFTP commands instead: `ls -la` for a listing, an SFTP stat before and after `sftp get`, and an SFTP stat before each `sftp rm` of a listed regular file. The same listing checks and limits apply, a folder is never removed, and every request that needs the helper is refused without an SSH call.

What is plainly weaker:

- A fault in the reader's own code that hostile remote bytes can reach (the image, video, PNG-text, JSON and Markdown readers, the archive and listing parsers) now runs with everything RelayBar can do: the person's files, the SSH agent, saved hosts and the ability to start `ssh` and `sftp`. Before, the sandbox held it to chosen folders.
- Any saved host is reachable from the reader as soon as it is open. There is no consent step and no Revoke; turning off Show remote folders in Settings is the only switch.
- Local folders are read with the person's own rights. The reader still opens only what a person chooses, but nothing outside its code enforces that. macOS still asks before RelayBar first reads Documents, Desktop, Downloads, removable volumes and network volumes, with the reasons in RelayBar's Info.plist.
- Local library roots are still kept as security-scoped bookmarks, which no longer restrict anything; they only keep a folder found after it moves.

RelayBar has no entitlements. It reads nothing the reader kept when it was a separate app: not that app's containers, its app group or its preferences ([Task 106](../../task-specs/archive/106-remove-migration.md)).

## The remote files check

`RelayBar --check-remote-files <ssh-host> <remote-folder>` reaches only what the person's own `ssh` configuration already reaches: it runs the same `ssh` and `sftp` as the reader, as the person, with the host named on the command line and no saved host, alias or argument from RelayBar. Its host list is kept in memory, so it adds nothing to saved hosts, recent locations, preferences or the catalog, and it starts no app, so the running RelayBar's windows, defaults and support folder are untouched. Its first step asks for the host's home folder and lists it, and prints only how many folders it found, never the path. On the host it changes only the one file it made: a new name checked against the listing, uploaded without replacing anything, and deleted through the reader's own delete only while the listing shows it. On this Mac it writes only its own temporary folder and removes it.

## Mobile document comments

The mobile reader derives the sole writable document sidecar from the displayed file’s absolute path. For a document named `report.md` it targets `.relaybar/comments/report.md.json` beside that document. The API takes a document and one change by comment ID. It rejects traversal, reserved path components, a noncanonical document or a nonregular document. Each metadata directory must resolve to itself and pass LSTAT as a directory. The target must be absent or a regular, readable version 1 file of at most 1 MiB. The reader’s page receives quote anchors only. The handler checks the content world, main frame, web view and document URL. Document resources cannot read through reserved paths.

The mobile app takes names and paths from the host on their bytes, as RelayBar does. The transport's directory listing (`SFTPClient.list`) drops a name that holds the byte `/` anywhere, is `.` or `..`, is empty, longer than 4,096 bytes or holds a control character, so a host cannot list `../` followed by a combining mark, which is one Swift character and not a `/`. File Search takes a folder a browse listing shows into a place only when its path is the place's own bytes or begins with them and a `/` with no `.` or `..` part, and lists a pinned place or reads a document for its text only when the host resolves it to the same bytes; a place or file that resolves to another Unicode spelling of its path is left out. Its index is keyed by bytes; a hit's id is its path as characters, so of two paths that differ only in Unicode spelling it offers one hit, which opens the path it names.

A save runs on a single authenticated SFTP subsystem. New directories request mode 0700. The writer exclusively creates a random sibling with mode 0600, writes and optionally syncs it, closes it and rechecks the directories and destination size, modification time and bytes. A detected conflict gets one reread and reapplication. Failed replacement leaves the old target in place and attempts guarded cleanup of the temporary file. Plain SFTP v3 has no atomic compare-and-swap or directory-handle-relative rename. A concurrent change after the final check can still win or be overwritten, and an adversarial directory swap during a path operation can defeat the preceding check. A lost connection can leave a temporary file. The client runs no remote commands.

## Mobile service browser

A verified host profile owns its WebKit data store, private name and authenticated SOCKS destination list. ATS permits local networking and insecure HTTP for localhost and its subdomains. A separate HTTP exception covers the reserved demo hostname `reference.invalid`. The demo routes it through a loopback proxy with failover disabled. The app enables no arbitrary-load exception. Top-level navigation stays on the selected origin.

Exact localhost requires a user decision for the service. Each visible exact page holds a fresh grant. The gate strips the user-agent component and reserved cookies before forwarding. The page itself can read its user agent, and a server serving its subresources can receive it. A content rule blocks literal loopback destinations outside the page’s granted port. The app releases the token and its session cookie when the page leaves the screen or the scene becomes inactive. The saved tab address in the preference document contains only scheme, port and path, plus the destination name for a Host's Network page. iPad scene storage also strips user information, queries and fragments from each service URL.

The exact-route content rule matches literal loopback addresses and localhost names. A public name that resolves to loopback can reach another local listener with the user-agent token. The service page can already read and disclose its token, so the DNS alias adds no new holder beyond those the page can choose. It does give the page a path to a local listener that can receive and replay the token. This DNS limitation is accepted.

Detailed threat review: [Security review](../../SECURITY_REVIEW.md).
