# Server viewers

## Amazon DCV for EC2

On Mac, choose **Screen → Add Desktop… → Amazon DCV** even with no tunnels. Enter a desktop address, choose Web browser or DCV client and press Open. A registered handler for the `dcv` scheme makes the native client the initial choice. Otherwise the browser is selected. Screen stays open after handoff. The client handles certificate checks, sign-in, streaming and session errors. A successful handoff says nothing about server availability. Failure to launch keeps the form usable.

- Direct address accepts a DNS name, IPv4 or bracketed IPv6, optional port and optional `#session`. A bare hostname or [DCV URI](https://docs.aws.amazon.com/dcv/latest/userguide/using-connecting-uri.html) uses 8443 by default. A pasted HTTPS link with no port keeps 443. The launcher constructs a fresh `dcv://host:port/#session` or [HTTPS web client link](https://docs.aws.amazon.com/dcv/latest/userguide/using-connecting-browser-connect.html). It omits the fragment for an empty session ID. Session IDs accept ASCII letters, digits and `-._~` up to 128 characters. Credentials, query parameters, escaped values and non-root paths are rejected.
- **Save** keeps the normalized host, port, optional session and display name locally. Existing favorites appear in the Screen sidebar. Select a desktop and use **Edit** to update or remove it. Editing starts no connection. The launcher never collects passwords or authentication tokens.
- **SSH tunnel** lists running local TCP rules bound to loopback with a fixed port. **Open in Amazon DCV…** on a rule preselects it. The launcher verifies the tunnel identity, SSH arguments, rule and running state again before opening the forward’s local address. Keep the tunnel running while using the desktop. Choose TCP or WebSocket in the client if necessary. [QUIC requires a direct UDP route](https://docs.aws.amazon.com/dcv/latest/userguide/using-connecting-mac.html). A certificate issued to the EC2 hostname can fail verification on loopback. Confirm its fingerprint with the server administrator before trusting it. Use the certificate’s hostname over a trusted network when required.

### Amazon DCV on iPhone and iPad

Open **Screen** from Hosts before setting up SSH, or choose **Amazon DCV** inside Screen when already connected. Editing a field or saving a desktop makes no network request.

- **Open in Browser** hands an HTTPS link to the default browser. A bare host uses 8443. An explicit HTTPS URL keeps its port or uses 443 and may include a web client path. Enter a session after `#`. Saved Desktops keeps the normalized URL and optional name on this device. Tap a row to open it, or use its menu to edit or remove it. Queries, credentials, escapes, traversal and insecure schemes are rejected.
- **Via SSH** opens the chosen HTTPS port and session through the current SSH host in the private web view. This route uses the existing certificate review and does not retry over a direct connection. Leaving the foreground or disconnecting closes that view. It creates no website tab or preview.
- Success depends on the deployed web client, its origin and certificate settings, and the browser. The [stock web client requirements](https://docs.aws.amazon.com/dcv/latest/userguide/requirements.html) and [Web Client SDK history](https://docs.aws.amazon.com/dcv/latest/websdkguide/doc-history-release-notes.html) cover different clients. The [mobile experiment](../../verification/145-amazon-dcv-ec2.md#mobile-web-client-experiment) measures the transport and decoder separately. RelayBar does not bundle the SDK.

## Watching a VNC desktop

See the [illustrated Mac setup guide](../../guides/mac-screen-sharing.html) for the two Sharing settings, account access and the steps to connect on each platform. On mobile, **Set up a Mac** also works offline in Connection examples, before the SSH connection in Screen Sharing, or after an SSH or Mac User sign-in error.

- On Mac, choose **Screen** in the footer or click the display button on a desktop row. Loopback forwards to ports 5900–5999 appear even when stopped. **Add Desktop… → Screen Sharing** supports choosing an existing custom forward or creating a local forward. A rule’s **Open Screen** action also works with a stopped custom port. The sidebar searches the desktop name, login type and address.
- The viewer uses the selected rule’s fixed local port. Opening the form leaves the tunnel alone. **Connect** starts a stopped tunnel, waits for the forwards and checks the saved route again. Stopping an established tunnel or editing the profile drops the old session and form. Screen stays open for another selection.
- On iPhone or iPad, choose **Screen** on Home, Start or the Duo toolbar. VoiceOver calls it Open Screen. With SSH connected, Screen opens directly to Screen Sharing. Without SSH, choose Screen Sharing and then Add SSH Host or Choose SSH Host. The first port defaults to 5900. The channel always goes to loopback on that SSH host.
- The mobile navigation title selects the service when both are available. The form keeps the destination, method and action together. On a partially folded Duo the form prefers the system rail side or lower pane. The other pane can show help. A keyboard can move the form to the roomier side without rebuilding the fields. In Screen Sharing, Next or Return on a valid port moves to Username or Password. In Amazon DCV via SSH, it moves to Session ID. Changing focus starts no connection.
- On mobile the live desktop replaces the form in the same presentation. The title identifies the host. The leading × asks before disconnecting, apart from Display and Control. Cancel returns to the live desktop. Disconnect returns to the form and keeps the SSH workspace.
- A new connection starts with **Mac User**. Mac remembers the login choice per forward. Mobile uses the current draft or a saved login for this host. The password is cleared when the method changes. Verify the displayed destination and enter an account allowed to share that Mac’s screen. A username in the SSH address is suggested only for a destination on the SSH host’s loopback interface. The account is editable. No SSH password is used. The separate VNC password setting can stay off.
- For classic VNC, select **VNC Password** and enter the password if required. When the server requires Mac User, RelayBar displays the account fields and waits for **Try again**. It never retries with a different method on its own.
- Choose **Connect**. The viewer asks for a shared session. The remote screen fits the available space. Each connection starts in view-only mode. **Disconnect** clears the picture. Closing the viewer leaves SSH running. Both apps clear the typed password after each attempt. SSH authentication is separate.

## Saved logins on Mac

- The Mac window keeps at least 650 × 460 points of content. The destination and route sit above the login method and editable fields. The SSH state and view-only reminder sit next to **Connect**.
- **Save in Keychain** starts on inside the form. After a password-authenticated connection shows its first desktop image, Screen saves the login in the Mac’s local Keychain. A failed, cancelled or passwordless connection cannot save a typed password.
- Reopen the desktop and choose **Connect**. The form shows the saved username for Mac User, a masked placeholder and one **Saved in Keychain** row with **Forget**. The viewer requests the password only after the SSH forward starts. Editing the username or typing a password cancels reuse for that attempt.
- Each forward has separate Mac User and VNC Password logins. A successful replacement changes only the selected login. Turn off **Update in Keychain** for a one-time login that preserves the previous password. **Forget** removes the selected saved login immediately and turns off saving in this form. Removing a custom desktop or its forward clears both logins.
- The Keychain item depends on the profile, SSH target and arguments, rule, listener and remote destination. A rename retains the login. Reuse also requires a matching SSH host key from the running forward. If it cannot be verified, check the host before entering the password again. A forwarding destination beyond the SSH host still requires a trusted onward connection.

- The bundled sample identifies itself explicitly. Its title stays **Sample desktop** from setup through disconnect. A fixed port alone never marks a desktop as the offline sample.

## Saved desktops on iPhone and iPad

- Verify the SSH host and choose **Mac User** or **VNC Password**. Edit the suggested username if needed. A draft keeps the method, port, username and save choice on the same host while switching between Screen and Files. Changing methods, ports or views clears typed passwords.
- **Save in Keychain** starts on when a trusted profile has a login store. The first authenticated desktop frame saves the selected login. A passwordless server can save a port alone. Rejected and cancelled attempts leave the old record intact. The separate iOS Passwords offer does not change RelayBar’s selection.
- **Saved ports** switches between remembered logins. **Using saved password** means Connect can reuse a login after the SSH stream opens. Type a replacement and turn off **Update in Keychain** to use it once. Confirm **Forget Login** to remove only the selected method and port. Removing the SSH profile removes its entire record.
- The device-only Keychain record requires the device to be unlocked. Reuse checks the profile ID, SSH hostname, account, port and pinned server identity, then the desktop port, method and Mac username. Older classic logins remain readable. The Mac password uses a separate field.

## Display options

The overlapping rectangles open Display options. The current resolution comes from the server. The initial view fits the desktop without changing its resolution.

- **Fit to Window** shows the whole remote desktop. **Actual Pixels (1:1)** maps one remote pixel to one physical display pixel. Zoom In and Zoom Out work independently of server support. In view-only mode pinch to zoom around a point and drag to pan. Control sends gestures to the desktop instead. Its input surface moves with the image and excludes margins.
- **Remote Resolution…** appears when the server reports one screen occupying the entire framebuffer. Choose **Auto** for one pixel per viewer point, **Retina** for display pixels, a preset or **Custom**. Apply changes the remote desktop for everyone sharing it. **Keep server size** stops following local changes and leaves the current remote size in place. A new session starts with this setting.
- Auto and Retina respect the decoder budget and preserve the aspect ratio. Window and display changes settle for 350 ms. Only one resize can be outstanding. Once the response arrives the viewer considers the latest target. A denial, another viewer changing the layout or eight seconds without confirmation stops automatic requests. Local viewing and zoom remain available. A forwarded request can still take effect later.
- The viewer does not change multi-screen layouts or try to resize a server that only supports the original DesktopSize notifications. A server may reject a request even when it advertises support.

## Controlling the desktop

Turn on **Control** once a picture appears. Open Display and choose **Keyboard & Pointer Help** on Mac or **Gesture Help** on mobile. The editing controls appear only while Control is on.

| Action | Mac | iPhone and iPad |
| --- | --- | --- |
| Click | Click | Tap |
| Drag | Press and drag | Drag one finger from the item |
| Right-click | Secondary click | Tap with two fingers |
| Scroll vertically | Wheel or trackpad | Swipe with two fingers |

The viewer ignores presses in the margins and clamps a drag to the edge of the image. Turning off Control releases a held button. A remote resize or loss of Mac window focus turns Control off. Leaving the foreground on mobile closes the viewer.

## Typing and clipboard

On Mac, click inside the desktop to focus it. On iPhone or iPad, choose **Show keyboard** to type with the system or hardware keyboard. The key strip adds Escape, Tab, a one-shot Ctrl, arrows and navigation keys. The remote desktop accepts the committed text. Each keystroke releases its own modifiers.

- **Edit remote desktop** (•••) offers Copy, Cut, Paste, Select All, Undo, Redo and Save. For Mac User, editing sends Command shortcuts. Classic VNC sends Control shortcuts. A physical Control-C goes to the remote application directly.
- **••• → Send Shortcut** sends Control-Space, Command-Space, Control-Tab or Command-Tab as one balanced sequence on every device. The menu needs no local keyboard permission.
- On Mac, turn on Control, focus the picture and click the keyboard button to send system shortcuts. Enable RelayBar in Accessibility if prompted. The highlighted **⌃⌥Esc** control shows how to release capture. Click it or press Control-Option-Escape. Losing focus, ending Control or disconnecting also releases capture. Accessibility shortcuts remain available locally.
- Copy or Cut asks the remote application to update its clipboard. Only the first nonempty server text received within three seconds of that action can replace the local clipboard. The pending request expires when Control ends. Servers that do not send clipboard updates cannot copy out.
- Paste reads local text once, normalizes line endings and sends [ClientCutText](https://www.rfc-editor.org/rfc/rfc6143.html#section-7.5.6) followed by the remote paste shortcut. Classic clipboard text is Latin-1 and the input limit is 64 KiB of UTF-8. **Paste as Keystrokes** works without remote clipboard sharing and is the automatic fallback for other characters. It sends one line without control characters, up to 4,096 scalars. Unicode key support depends on the remote server and keyboard layout. Images, rich content and files do not transfer.

## Microphone from one Mac to another

1. Use Screen Sharing on the SSH host itself through a loopback destination. Sign in with **Mac User** using the same short username as SSH and the active desktop.
2. On the receiving Mac, put a signed RelayBar with microphone support in `/Applications`. Install [BlackHole 2ch](https://github.com/ExistentialAudio/BlackHole) separately. In Audio MIDI Setup choose 44.1 or 48 kHz. Select BlackHole 2ch as the input in the remote app. Other apps using that input can also hear the stream.
3. After the desktop appears, click the microphone and choose **Start Microphone**. RelayBar checks the receiving Mac before requesting local microphone permission. Orange indicates capture. **Microphone live** requires confirmation that the receiving audio device rendered samples. The remote app must still select that input.
4. **Mute** releases local recording and clears queued audio. **Unmute** starts it again. Click the stop square to end the channel and leave the desktop running. Each connection starts with the mic off. Disconnect, closing Screen, hiding RelayBar, sleep, a user switch, or loss of the receiver stops the stream.

The receiver runs only for the session. It uses a separate command on the existing verified SSH master. It neither changes the default audio device nor opens a listening port. There is no fallback to speakers or to a fresh SSH login. The audio path is independent of RFB, DCV and the Control switch. Mobile sending is tracked in [Task 154](../../task-specs/154-mobile-screen-microphone.md).

## Mini keyboard and trackpad

With Control enabled, use **Edit remote desktop → Mini Keyboard & Trackpad** on a sufficiently large mobile screen. When the active fold divides an iPhone Duo, the desktop and controls use opposite sides of the hinge and its margins. A horizontal fold puts the controls below the desktop. A vertical fold puts them on the right. The keyboard button returns to the regular controls. The standard keyboard handles other layouts and input methods.

Slide on the mouse face to move the pointer. Tap for a click, hold and move to drag, tap with two fingers for a right-click or swipe with two fingers to scroll. Lifting and moving again continues from the previous position. The cursor moves in desktop pixels. Touching the picture directly switches back to direct touch. Temporary mobile keyboard changes during Control do not request a remote resize.

## Protocol and limits

Both apps handle [RFB 3.3, 3.7 and 3.8](https://www.rfc-editor.org/rfc/rfc6143.html) with no authentication or classic VNC password authentication (the first eight UTF-8 bytes).

The shared viewer also accepts Apple’s 003.889 greeting as RFB 3.8 and supports Apple Remote Desktop account authentication when the server offers security type 30. Each field permits 1–63 UTF-8 bytes without a null byte. The legacy exchange uses ephemeral Diffie–Hellman and an MD5-derived AES key for the two credential fields. It accepts standard 1024–4096-bit MODP groups and checks other 1024–2048-bit moduli for primality. Unsupported offers fail without sending the Mac password. The viewer does not implement Apple’s other authentication methods, high-performance streaming or TLS negotiation.

Keep the connection inside a trusted SSH tunnel. The account exchange alone does not authenticate the server or protect desktop traffic. SSH protects the path to the SSH host. A rule forwarding onward to a different machine adds a separate network hop.

The viewer requests CopyRect for moving existing pixels, [zlib](https://github.com/rfbproto/rfbproto/blob/master/rfbproto.rst#zlib-encoding) for compressed rectangles, raw 32-bit pixels as a fallback and both DesktopSize and [ExtendedDesktopSize](https://github.com/rfbproto/rfbproto/blob/master/rfbproto.rst#extendeddesktopsize-pseudo-encoding) notifications. The server chooses the encoding. Raw video or frequent full-screen updates can use considerable bandwidth. A first frame must arrive within 20 seconds. A legacy resize requests a new full frame. Extended layouts use incremental requests to avoid an announcement loop. A size change invalidates the decoder buffer, while the last displayed image stays until actual pixels arrive. The viewer paces incremental requests at a minimum interval of 16 ms.

One writer orders update requests, [SetDesktopSize](https://github.com/rfbproto/rfbproto/blob/master/rfbproto.rst#setdesktopsize) requests, [key events](https://www.rfc-editor.org/rfc/rfc6143.html#section-7.5.4), clipboard writes and [pointer events](https://www.rfc-editor.org/rfc/rfc6143.html#section-7.5.5) independently of incoming frames. Consecutive unsent movements collapse to the latest position. Button transitions retain their order. Bulk text has a separate allowance of 64 KiB plus packet overhead. If other pending writes exceed 4 KiB, the viewer discards the backlog, attempts a final release and ends the session.

A frame is limited to 10,485,760 pixels with each dimension at most 8,192. The decoder reads and inflates chunks of up to 64 KiB. It checks source and destination bounds and the exact decoded length before displaying the update. Server clipboard messages are bounded to 1 MiB and ignored outside a pending copy. Larger clipboard messages, invalid geometry and unknown encodings stop the session. Desktop images and passwords stay out of preferences, file history and the viewer cache.
