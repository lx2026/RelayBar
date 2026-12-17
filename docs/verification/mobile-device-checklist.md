# Mobile device checklist

Use physical devices and disposable accounts. For each row record the device, OS build, app revision, route and observed result. Redact host identities, paths, credentials and gate tokens from shared evidence.

## Connection and sign-in

See the [phone test limits](155-mobile-navigation.md#phone-testing) before planning a physical test.

Enter an address, open **Connection examples → Set up a Mac**, expand **Having trouble?** and go back. Verify the address is intact. With VoiceOver, follow the three steps, listen for the example address and verify Back returns to the form. Open the same instructions before SSH setup and after a refused Mac login.

In [build 26](138-mobile-relaybar-logo.md) or later, check the Route mark beside the host in light and dark appearance. Tap the mark to open Hosts. Confirm the connection indicator remains visible and Settings shows the mark beside the version.

[Task 129](129-mobile-first-connection.md) verified first launch through username entry and cancellation on the physical iPhone Duo cover display and iPhone 16 Pro Max in build 16. Both used an isolated empty library. The real sign-in checks below remain separate.

| Exercise | Pass criterion | State |
| --- | --- | --- |
| Add a Tailscale SSH host on iPhone. Compare its fingerprint out of band. | The displayed fingerprint matches. After trust, the server accepts SSH `none` with no device key or password. | Not yet run |
| Use ordinary sshd with public-key authentication. Authorise the copied public key and relaunch. | Sign-in succeeds and the same public key appears after relaunch. | Not yet run |
| Use ordinary sshd with a password. Try once without saving, then opt to remember it. | A fresh session asks again after one-time use. After a successful remembered password, a fresh session signs in without prompting. | Not yet run |
| Replace a pinned test host’s key. | Sign-in stops before any credential prompt or offer to the changed host. | Not yet run |
| Enter a bare host, an account-qualified host, a custom port and a pasted SSH invocation, including just after closing Settings. | Each resolves to the intended endpoint. Missing account, trust and password prompts follow in one sheet with usable keyboard focus. | Not yet run |
| Submit a wrong username, retry and cancel. Edit a saved username, enter an invalid value, then correct it on a custom port. | No failed draft in Hosts after relaunch. Existing accounts keep their data. The matching saved login is reused. | [Task 130](130-mobile-sign-in-and-sidebar.md) passed on both phones with isolated hosts. Local OpenSSH and persisted profiles were checked on Mac. Live phone SSH pending. |

## Files and readers

| Exercise | Pass criterion | State |
| --- | --- | --- |
| Browse folders using Back and the system gesture. Enter a path and switch hosts in Open Location. | Each returns to or opens the expected folder on the chosen host. | Not yet run |
| Inspect a linked directory, thumbnails, timestamps and change dots in list and grid. Filter changed files and search by name. | The link opens its directory. Both layouts show the expected metadata and matching results. | Not yet run |
| Favourite a file and open an image with an indexed prompt. | The favourite reopens from Home and a prompt search finds the opened image. | Not yet run |
| Open Markdown with a relative image, outline and fenced code. | The image appears, the outline jumps to the heading, Source shows the original text and copying the code yields its contents. | Not yet run |
| Scroll continuously into a section, leave, then use Continue Reading. Move the heading remotely and repeat. Then remove it. | The reader restores the offset within the heading, follows the moved heading and falls back to the saved absolute offset when it disappears. | Not yet run |
| Change an opened file on the host. | The file shows its change mark and reopening displays the updated contents. | Not yet run |
| Read UTF-8 text, formatted JSON and an image with PNG text, EXIF or sidecar details. Try text over 2 MiB and an image over 100 MiB. | Characters, formatting and available image details match the samples. The reader enforces the size limits. | Not yet run |
| Preview an HTML file with a script, a remote image and a link to the gated service. | Scripts run in an isolated store without service credentials. The remote image loads only after permission for this host. Another host still requires permission. | Not yet run |
| Play a remote video, seek beyond read-ahead, then try AirPlay with a compatible receiver. | Playback resumes at the requested position, range requests serve the seek and the selected receiver plays the media. | Not yet run |
| Clear cached files for one of two hosts in Settings. Disconnect both. | Only the second host’s saved copies remain readable. | Not yet run |
| Tap a wiki link, a link to a missing file, a link to a file beside the page, a heading link and an HTTPS link in Markdown and in HTML, on iPhone and iPad, with VoiceOver on for one of them (Task 117). | The refused links show RelayBar's notice for seven seconds and VoiceOver reads it; the file opens in the reader, the heading scrolls into view and the HTTPS link opens in the system browser. | Not yet run |
| Download a slow video with “Streaming is slow. Download and play”, then Cancel; repeat and let it finish (Task 117). | “Loading video…” shows a rising percentage and bytes; Cancel stops it with no error and offers the download again; a finished download plays. | Not yet run |
| Pin a folder, remove it on the host, open it from Places, then try Retry, Unpin and Dismiss on iPhone and iPad (Task 117). | “Remote folder unavailable” shows the reason; Retry lists the folder once it is back; Unpin removes the place and goes back; Dismiss goes back to the page shown before. | Not yet run |
| In Open Location enter the path of a file, then a path that does not exist (Task 117). | The file opens over its folder and Back shows the folder; the missing path leaves Open Location up with the text and “No such file or folder.”. | Not yet run |

## Web routes and gate

Use a service reachable on the VPN, one bound only to host loopback and one requiring the exact localhost name. Use disposable service pages that can report request headers without logging credentials.

| Exercise | Pass criterion | State |
| --- | --- | --- |
| Open the VPN-reachable port. | The page opens directly at the host and port over the VPN. | Not yet run |
| Open the loopback-only service under its private name. Inspect the route and secure-context flag. | The private name goes through the authenticated proxy to the SSH host. WebKit reports a secure context. Missing or incorrect proxy credentials and unlisted destinations fail without direct fallback. | Not yet run |
| Request the exact-name service. Decline the offer, then reopen it from the page menu and accept. Inspect both device loopback address families. | Declining opens no listener. With consent the page uses device loopback at the same port, bypassing the configured proxy. An occupied address prevents either listener from remaining open. | Not yet run |
| Load a page, image, media range, scripted fetch and WebSocket on the exact route. Override the user-agent header in a fetch. | Each request needs a valid token in the user agent or cookie. A stripped header alone grants no access. Playback, seeking and the upgrade work with valid credentials. The upstream receives neither token carrier’s secret. | Not yet run |
| Inspect the page’s own user agent. Repeat a request from another browser, including a cross-site subresource and a navigation. | The service page can read its token. Foreign origins, wrong hosts, cross-site subresources and requests without a token are refused. Navigation alone grants no access. Inspect the actual Origin and fetch metadata sent by iOS. | Not yet run |
| Open two profiles using the same service port. Close one page, then background the app. | Each page reaches only its profile. Closing revokes its token and sockets. Backgrounding closes remaining listeners and sockets. Old tokens fail on return. | Not yet run |

## Lifecycle

| Exercise | Pass criterion | State |
| --- | --- | --- |
| Background an open reader, disconnect, return and retry. Restore connectivity. | The cached page remains readable. Status shows the interruption and suggests checking Tailscale and retrying. Reconnection restores browsing. | Not yet run |
| Leave a host idle and silently drop replies. Restore the network or foreground the app during backoff. | After 30 idle seconds the client probes. Two missed ten-second intervals interrupt the session. Retries back off with jitter in the one-to-30-second range. Foreground return triggers an immediate attempt. Switch between Wi-Fi and cellular with a service form partly filled. A healthy path probe keeps the session. A failed probe or a switch during backoff starts a reconnect immediately. The page retains its form contents and scroll position. | Not yet run |
| Interrupt a connection with a service tab open. | The tab survives reconnection and retains page state. | Not yet run |

## iPad

| Exercise | Pass criterion | State |
| --- | --- | --- |
| Open two scenes on one host. Background one, then both. Repeat with different hosts. | A shared session lives until its last scene leaves. With different hosts, each session follows its own scenes. Returning reconnects the visible host. | Not yet run |
| Use the sidebar, host switcher, file tree, outline rail and two pages with the divider. Compare a document with Frame at the same width. | The correct pane navigates, both pages remain usable after resizing and the document matches Frame’s layout. | Not yet run |

## iPhone Duo

The [Duo upgrade check](155-mobile-navigation.md#duo-installation) covers launch. Check hardware interactions separately.

Use the [thumb reach exercises](../designs/mobile-navigation.md#check-reach-on-a-real-duo) with the same tasks on each display. Record grip changes, wrong taps and comfort separately for each hand. While connected, cancel a disconnect once, then confirm it. Verify the SSH workspace stays usable.

Open the sidebar over Home and a document with a long host name, first without websites and then with several. Confirm the leading panel scrolls when needed, Settings is reachable and tapping outside returns to the same page. From Open beside reader, cancel, reopen, try 65536 and correct it to a working port. Check the page and report together, then close the website and verify the reading position. [Task 130](130-mobile-sign-in-and-sidebar.md) checked an empty website list, picker cancellation, port validation, two live pages and the return to Home on both phones. Several sites, dismissal outside the drawer and the exact scroll position still need a device check.

Use Device Hub’s pose controls with the demo host. Open the report, add Run monitor beside it and select the website. Close and reopen Duo. Check the charts on the outer display and again beside the report. Repeat with the reader selected and check its section on the outer display. In Partially Open, rotate between book and tabletop. Both panes should clear the fold and the adjustable divider should return when flat.

Open Screen, choose Screen Sharing, enter a different port and repeat the fold with larger text. Check the port, password field and Connect button on the same side of the fold. The [Task 125 record](125-adaptive-mobile-workspace.md) covers the simulator. Physical Duo performance remains unmeasured.

## Appearance and accessibility

| Exercise | Pass criterion | State |
| --- | --- | --- |
| Install the review build, check its icon in standard, dark and tinted Home Screen appearances, then cold-launch it. | Each icon shows the route mark. The launch screen is plain paper. Settings shows the version and build of the installed app. | Not yet run |
| Launch with `--demo-host`. Compare Hosts, First Connection, Home, Folder, Document, Image, the reconnecting reader and Open Location with the gallery in light and dark appearance. | Layout and contrast hold in both appearances. The live reader renders its Markdown assets and restores the heading after scrolling. | Not yet run |
| Try the largest accessibility text sizes and VoiceOver on each screen. Operate controls, navigate sheets and dismiss the keyboard. | Text and actions remain reachable. Labels and focus order describe the task. Status marks differ by shape. Tap targets are at least 44 points and focus returns predictably after dismissal. | Not yet run |

## Motion

On 2026-12-11, the 13-inch iPad Pro (M4) on iPadOS 27.2.1 ran RelayBar Mobile 1.0.0 builds 5 through 9 in Release. The device reported build 9 after testing. The final check also opened a PDF from Start and reached Open VNC in the header without scrolling. Both the sidebar and divider exercises recorded zero hitches over two measured iterations each on the final artwork. These checks used demo content.

Run `testReaderMotionOnIPad` for the sidebar and swipes and `testReaderSplitMotion` for repeated divider drags with the reader and web dashboard visible. Only a hardware run measures hitches. The compact outline exercise checks that the location bar is unavailable under the native sheet and usable after dismissal in all three app motion modes. Use the [Task 126 record](126-motion-and-library-icons.md) to distinguish measured performance from functional checks.

## Performance targets

| Exercise | Pass criterion | State |
| --- | --- | --- |
| Repeat a cold document open, folder listing and media seek over direct and confirmed relayed VPN paths. Record round-trip time, file size, time to readable content and seek delay. | Both paths complete with intact content. Record timings for both. The design gives no fixed latency or throughput threshold. | Not yet run |
| Read a large file while requesting a page. Inspect outstanding reads and buffered bytes. | At most 16 reads of up to 32 KiB are outstanding and read-ahead stays within 2 MiB per host. Waiting page traffic gets priority. | Not yet run |
| List a directory with more than 10,000 eligible entries. | Files and the iPad sidebar keep the partial listing and show “Showing the first 10,000 items”. Repeat at exactly 10,000 eligible entries and verify the notice disappears. | Not yet run |

## Server viewers

For [build 25](136-duo-folders-and-vnc.md) or later, use a disposable profile and desktop. Decline the separate iOS Passwords offer if it appears. Verify that a successful login reopens with the same port and **Saved** beside the password. Switch ports, verify the password changes with the port, then use the history button to return. Check refusal, passwordless access, Remember off and Forget port. Confirm host removal clears all saved viewer logins. Keep actual credentials out of evidence.

Enter `user@host:/folder` on first use. Confirm trust and sign-in still precede opening the folder. Verify the folder is absent from the saved SSH address.

On iPhone and iPad, open **Screen** before SSH setup. Save, edit and remove a DCV bookmark. Test a real browser session with a known HTTPS client and session ID. On an SSH host with DCV, choose **Via SSH**, check the certificate and confirm disconnect releases the private view.

On a Mac with Screen Sharing, connect using **Mac User** over SSH. Check first-frame saving, recall, one-time replacement, and confirmed removal. Return to Files with a half-filled login and confirm only the method, port, username and save choice remain. From Control, choose **••• → Send Shortcut → Control-Space** and confirm it acts on the remote Mac.

Use an SSH host with a test desktop on loopback. On iPhone and iPad, choose **Screen → Screen Sharing → VNC Password**, connect with a classic VNC password, and confirm touching the picture initially does nothing. Turn on **Control** and tap targets near opposite corners. Drag an item, scroll with two fingers and tap with two fingers for a context menu. Confirm scrolling causes no click. Check the margins after rotation, watch for hitches during a busy update and confirm a server resize turns Control off. Disconnect. Reopen the viewer, background the app and confirm returning requires a new connection. On 2026-12-11 the physical iPad passed the demo-host connection and dismissal test. The [Task 123 record](123-server-viewers.md) separates that check from the automated SSH test.

In [build 11](127-vnc-resolution-and-zoom.md) the physical iPad passed the fresh password form, connection refusal and dismissal checks. The demo desktop also passed pinch, pan, Actual Pixels, Fit to Window and a confirmed resize from 2048 × 1152 to 1920 × 1080. That build removed its earlier Keychain switch. On a compatible test server, repeat these actions and confirm the password field clears on submission. Check a server without resize support for local zoom only. Touching a live external desktop and physical iPhone checks remain open.

In [build 13](128-direct-vnc-and-editing.md) the physical iPad and Duo outer-screen simulator passed editing with the regular keyboard and **Edit remote desktop → Mini Keyboard & Trackpad** on the demo desktop. The iPad also passed connection, dismissal, zoom and resize. Both hinge orientations were tested with supplied geometry.

On a live test desktop, enable **Control**, type and select text, copy it out and paste a change back. Try **Paste as Keystrokes** with clipboard sharing off. In mini mode, move, tap, hold to drag, scroll and right-click with two fingers. Return to the regular keyboard and turn off Control. On a physical Duo, fold both ways and check that the desktop and controls avoid the hinge. Live desktop editing and physical Duo checks remain open.

## Reader interactions on device

On 2026-12-11 the existing iPad Pro 11-inch (M5) simulator ran the demo reader on the Task 120 working tree. Continue opened the evaluation report. The test hid and restored the sidebar, swiped both ways, opened Run monitor beside the report, dragged the divider 100 points and confirmed the released position within 12 points. Closing the service removed the divider and left the report accessible. This covers the gesture sequence only. The same sequence passed on the physical 13-inch iPad Pro (M4, iPadOS 27.2.1, 24B156) in Release. XCTest measured zero hitches in both sidebar-and-scroll iterations. The divider check was separate. The [Task 125 run](125-adaptive-mobile-workspace.md) repeated those checks on the same iPad with the adaptive workspace in Release build 4. Both measured iterations again recorded zero hitches. Scene restoration remains unverified.

| Exercise | Pass criterion | State |
| --- | --- | --- |
| Read on iPad, open a service beside the document, drag the divider, then restore the scene. | Both selections and the divider position return. The host badge counts only open services. | Opening, dragging and closing passed on iPad. Restoration and the badge remain open. |
| On iPad, step through a folder of Markdown files and images with Next and from the sidebar, on a quick connection and on a throttled one (Task 119). | A quick load shows no spinner and no empty page: the file before stays until the next fades in over it. A load slower than 0.3 s fades the file before out and shows "Opening document…" or the spinner. Nothing slides, bounces or shimmers. | Not yet run |
| Open a long Markdown file read halfway before, on iPhone and on iPad (Task 119). | The page appears at the reading position; its top is never shown first. | Not yet run |
| Open a folder of images in list and grid; open the find bar; tap a refused link; open Go to and search on iPad (Task 119). | Thumbnails and the image fade in as they arrive; the find bar slides down; the notice, Go to and search fade in rising a little and fade out. | Not yet run |
| Turn on Reduce Motion in Settings ▸ Accessibility ▸ Motion and repeat the three rows above (Task 119). | Fades stay. Nothing slides, rises or scrolls by itself; an outline jump moves at once. | Not yet run |
| Play the sample MP4 and seek repeatedly. Repeat with a large video on a throttled connection. | A new seek starts ahead of ongoing reads. Sustained slow streaming offers download and local playback. | Not yet run |
| Select an AirPlay receiver from the native video controls and switch back. | Check picture, audio and seek on the receiver and on return to the device. | Not yet run |
| Save or share a video, background during the download and cancel through the system. | Granted continued processing reports progress and honors cancellation. Without a grant the download stops in the background. | Not yet run |
| Toggle HTML Scripts and allow or revoke internet resources. Repeat on another host. | Scripts and the external image follow their separate settings. Permission survives relaunch for the selected host. | Not yet run |
| Enable Low Data Mode or use an expensive path. | Data Saver suppresses thumbnails and speculative reads. Ordinary document reads and seeks still work. | Not yet run |

## Plugins on device

| Exercise | Pass criterion | State |
| --- | --- | --- |
| Change global and host choices from phone Settings and the iPad inspector. Compare the two network plugin symbols, turn a plugin on for one host only, and select a feature on the map. Reopen a saved notebook and an external service with their plugins off. | The two symbols differ. The row names the host exception. Selected edges use the accent colour and the inspector names the host. Host overrides take precedence. Saved locations stay listed and identify the plugin to enable. | Not yet run |
| Delete a disposable regular file, undo, then repeat while another client replaces the file. | Undo preserves the file. The changed target is refused. A directory and a symbolic link have no Delete action. | Not yet run |
| Follow a growing log, scroll up, resume, then truncate or replace the log. | Follow pauses during reading and continues from the new contents after rotation. | Not yet run |
| Open an external service and follow a redirect to a new host. Refuse, allow once, remember and remove a remembered destination. | The sheet names each new endpoint. Persistent choices apply only to that profile. | Not yet run |
| Open a self-signed HTTPS page with a script and WebSocket. Approve once, reopen and rotate the certificate. | The matching certificate loads all resources. The changed fingerprint is shown and the new connection is refused. | Not yet run |
