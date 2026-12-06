# Security Boundaries

- RelayBar invokes `/usr/bin/ssh` directly and never invokes a shell.
- Forwarding input becomes typed Local, Local SOCKS, Remote, or Remote SOCKS rules. Persisted profiles and structured settings are validated again immediately before launch.
- Optional group tags are bounded, single-line local display metadata. They are never passed to SSH, SFTP, a shell, or Remote Files connection identity.
- The managed master clears SSH-config forwarding declarations, and its `-F none` control helpers add only the rules visible in RelayBar. Normal connection, identity, host-key, agent, and jump-host configuration remains available to the master.
- Remote Files invokes one owned foreground `/usr/bin/ssh` master and bounded `/usr/bin/sftp` children directly with structured arguments and batch input; it also never invokes a shell.
- Host values cannot be empty, option-shaped, whitespace-separated, or contain control characters.
- Additional arguments must match the explicit allowlist in `SSHArgumentPolicy`; values must be nonempty and contain no control or newline characters.
- Options that execute commands, choose arbitrary config files, or write logs are blocked.
- Remote Files reads at most 1 MiB from `~/.ssh/config` and exposes at most 256 concrete `Host` aliases. Wildcard, character-pattern, and negated aliases are ignored; RelayBar does not modify the config.
- SSH uses batch mode; password prompts are unsupported.
- Private control sockets live in short, random app-owned directories that are atomically created with `0700` permissions below the user's private macOS temporary directory. Their Unix-socket path check reserves OpenSSH's temporary bind suffix and Darwin's terminating NUL. Control output is bounded and operations time out.
- The Remote Files master clears forwarding declarations, has no forwards of its own, uses `ControlPersist=no`, and accepts channels only through the exact socket path RelayBar passes to its SFTP children. It does not discover, reuse, or alter user-managed multiplexing or forwarding-profile runtime state.
- Host-key verification and authentication occur when that master is established. Multiplexed SFTP children reuse the authenticated transport while retaining the existing path, output, staging, preview, and cancellation bounds.
- Normal SSH configuration, known hosts, identity files, and the user's SSH agent remain available.
- Remote paths must be absolute, single-line, and no more than 32 KiB of UTF-8. SFTP batch values escape quotes and backslashes. Listing basenames containing path separators or control characters are ignored; absolute listing names are accepted only when they resolve to direct children of the requested folder.
- Remote listings are capped at 10,000 supported entries, 32 KiB per line, and 4 KiB per entry name; negative sizes are rejected. Captured SFTP output is capped at 32 MiB, captured SFTP diagnostics at 1 MiB, image previews at 100 MiB, Markdown previews at 10 MiB, JSON previews at 2 MiB, and video previews at 512 MiB. These are the Remote Files window's own preview limits; an original the reader fetches through the broker is bounded by the broker's 100 MiB per-file limit.
- Command output and previews use private temporary directories. A preview's local file takes the requested file's own name, the last component of its remote path, inside a new private folder. Any other name, such as a path-shaped name in a helper or host reply, is refused before transfer, so a reply cannot choose where RelayBar writes, and cleanup removes exactly the folder RelayBar created. Downloads use a hidden `0700` staging directory beside the chosen destination and replace existing content only after success.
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
- Remote deletion accepts the current previewed regular file or a browser
  selection containing only currently presented regular files. It processes a
  browser selection sequentially, revalidating exact path, regular-file kind,
  size, and presented modification value through the required owned master
  immediately before submitting one quoted SFTP `rm` per file. Directories,
  links, indirect entries, parallel deletion, wildcards, recursion, shells,
  quarantine, recovery after submission, and automatic retry are absent.
  A five-second client-side Undo window precedes every single or bulk deletion;
  Undo or window/app shutdown during that wait submits nothing. Only acknowledged SFTP
  success is called deleted; server rejection, pre-submission failure, and an
  unknown post-submission outcome remain distinct.
- Cancellation, failure, preview exit, window close, and app quit clean up owned temporary content.
- Markdown accepts UTF-8 without NULs. HTML-looking spans, including multi-line tags and tags in link labels, are escaped before parsing so raw tags stay literal and never execute; images and embeds never load; Mermaid never executes. The rendered page is static HTML with no script, shown in a web view that runs no page script, keeps no data, has no scheme handler, allows only the load of that page, and applies a content policy that permits no network or remote resource (`default-src 'none'`, inline styles and `data:` images only). The page names no link destination: every link is an opaque per-preview reference that RelayBar resolves itself, so a click cannot make WebKit contact a server, and it never navigates the view; each click goes to the link policy below.
- The reader's document view gives each library its own custom-scheme host and serves a request only from the library whose host it names, so a page still on show while another library loads cannot read that library's files.
- JSON accepts UTF-8 with an optional BOM and rejects NULs, invalid encoding,
  malformed input, and content above 2 MiB. It renders in a native read-only
  text view and never executes content, resolves references, or fetches a
  document-controlled resource.
- MP4 bytes stay in an app-owned private temporary directory. A known oversize
  is refused before transfer, an in-flight transfer that crosses 512 MiB is
  cancelled, and only an AVFoundation-playable asset with a video track reaches
  AVKit. RelayBar does not transcode or contact a document-controlled endpoint.
- Only clicked absolute HTTP, HTTPS, and email links without credentials or raw/percent-decoded control characters reach macOS. Relative Markdown references apply the same decoded-control rejection. Private wiki, tag, footnote, math and Copy references require a random per-preview capability token; remote-authored forgeries remain blocked.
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

- **The broker.** The reader still asks for remote files with typed requests, now as calls to `FrameBridgeBroker`, which applies the same checks as before: host ids are digests of saved hosts and nothing else, every path is absolute, single-line and checked against the library root, request and reply counts are bounded, and the limits in [Reader bounds](../modules/frame-viewer.md#bounds) hold (100 MiB per original fetched for viewing, 8 MiB of helper output, 10,000 listing entries, four active jobs). Upload and download, which have no size limit, reach only a folder or file RelayBar has listed on that host, and go through the Remote Files window's staged SFTP upload and download; the local path is the one the person chose in the reader's panel, written with RelayBar's rights. Adding a host goes through the same checks as the window's Add SSH Host. The reader still rejects a reply that repeats a path or names one it did not ask for. SSH configuration, keys and arguments stay inside RelayBar's SSH code; the reader's code is given none of them, though nothing but the code's structure now keeps it from asking.
- **The web views.** Documents render as before: Markdown as a static page with no script, HTML in an ephemeral, non-persistent web view whose content policy forbids frames, objects, forms and a base URL, with each library under its own custom-scheme host. Page scripts run in WebKit's own content process, which macOS sandboxes whatever the app is. The page's only message handler reports a blocked resource; the outline and comment handlers live in a separate script world the page cannot reach. No handler reads files, runs commands or writes the clipboard.
- **The helper.** Remote work runs in the fixed Python helper RelayBar starts over its own SSH connection, with JSON on standard input and no shell. It keeps every path inside the library root, follows no symbolic link below it, and runs under 30 seconds of CPU, 50 seconds of wall time and, on Linux, 2 GiB of address space. On a host whose shell cannot find `python3` the broker uses the window's SFTP commands instead: `ls -la` for a listing, an SFTP stat before and after `sftp get`, and an SFTP stat before each `sftp rm` of a listed regular file. The same listing checks and limits apply, a folder is never removed, and every request that needs the helper is refused without an SSH call.

What is plainly weaker:

- A fault in the reader's own code that hostile remote bytes can reach (the image, video, PNG-text, JSON and Markdown readers, the archive and listing parsers) now runs with everything RelayBar can do: the person's files, the SSH agent, saved hosts and the ability to start `ssh` and `sftp`. Before, the sandbox held it to chosen folders.
- Any saved host is reachable from the reader as soon as it is open. There is no consent step and no Revoke; turning off Show remote folders in the Viewer settings is the only switch.
- Local folders are read with the person's own rights. The reader still opens only what a person chooses, but nothing outside its code enforces that. macOS still asks before RelayBar first reads Documents, Desktop, Downloads, removable volumes and network volumes, with the reasons in RelayBar's Info.plist.
- Local library roots are still kept as security-scoped bookmarks, which no longer restrict anything; they only keep a folder found after it moves.

RelayBar keeps the old app group in its entitlements for one reason: at the first launch of build 37 it copies the reader's catalog out of that group's container ([Reader stores](../modules/frame-viewer.md#stores-and-carry-over)). It reads that container and the old app's own container and writes neither; a place it cannot read fails that part, which is tried again at the next launch, and is never taken for one with nothing in it. It looks at no folder the person chose: the catalog's bookmarks are copied as they are, and each folder is first looked at when the reader lists or opens it. Its log carries fixed words and counts, never a name or a path.

## Mobile document comments

The mobile reader derives the sole writable document sidecar from the displayed file’s absolute path. For a document named `report.md` it targets `.frame/comments/report.md.json` beside that document. The API takes a document and one change by comment ID. It rejects traversal, reserved path components, a noncanonical document or a nonregular document. Each metadata directory must resolve to itself and pass LSTAT as a directory. The target must be absent or a regular, readable version 1 file of at most 1 MiB. The reader’s page receives quote anchors only. The handler checks the content world, main frame, web view and document URL. Document resources cannot read through reserved paths.

A save runs on a single authenticated SFTP subsystem. New directories request mode 0700. The writer exclusively creates a random sibling with mode 0600, writes and optionally syncs it, closes it and rechecks the directories and destination size, modification time and bytes. A detected conflict gets one reread and reapplication. Failed replacement leaves the old target in place and attempts guarded cleanup of the temporary file. Plain SFTP v3 has no atomic compare-and-swap or directory-handle-relative rename. A concurrent change after the final check can still win or be overwritten, and an adversarial directory swap during a path operation can defeat the preceding check. A lost connection can leave a temporary file. The client runs no remote commands.

## Mobile service browser

A verified host profile owns its WebKit data store, private name and authenticated SOCKS destination list. ATS permits local networking and insecure HTTP for localhost and its subdomains. A separate HTTP exception covers the reserved demo hostname `reference.invalid`. The demo routes it through a loopback proxy with failover disabled. The app enables no arbitrary-load exception. Top-level navigation stays on the selected origin.

Exact localhost requires a user decision for the service. Each visible exact page holds a fresh grant. The gate strips the user-agent component and reserved cookies before forwarding. The page itself can read its user agent, and a server serving its subresources can receive it. A content rule blocks literal loopback destinations outside the page’s granted port. The app releases the token and its session cookie when the page leaves the screen or the scene becomes inactive. The saved tab address in the preference document contains only scheme, port and path, plus the destination name for a Host's Network page. iPad scene storage also strips user information, queries and fragments from each service URL.

The exact-route content rule matches literal loopback addresses and localhost names. A public name that resolves to loopback can reach another local listener with the user-agent token. The service page can already read and disclose its token, so the DNS alias adds no new holder beyond those the page can choose. It does give the page a path to a local listener that can receive and replay the token. This DNS limitation is accepted.

Detailed threat review: [Security review](../../SECURITY_REVIEW.md).
