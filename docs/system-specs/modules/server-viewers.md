# Server viewers

## Amazon DCV for EC2

Choose **Screen → Add Desktop… → Amazon DCV** even with no tunnels. Enter a desktop address, choose Web browser or DCV client and press Open. A registered handler for the `dcv` scheme makes the native client the initial choice. Otherwise the browser is selected. Screen stays open after handoff. The client handles certificate checks, sign-in, streaming and session errors. A successful handoff says nothing about server availability. Failure to launch keeps the form usable.

- Direct address accepts a DNS name, IPv4 or bracketed IPv6, optional port and optional `#session`. A bare hostname or [DCV URI](https://docs.aws.amazon.com/dcv/latest/userguide/using-connecting-uri.html) uses 8443 by default. A pasted HTTPS link with no port keeps 443. The launcher constructs a fresh `dcv://host:port/#session` or [HTTPS web client link](https://docs.aws.amazon.com/dcv/latest/userguide/using-connecting-browser-connect.html). It omits the fragment for an empty session ID. Session IDs accept ASCII letters, digits and `-._~` up to 128 characters. Credentials, query parameters, escaped values and non-root paths are rejected.
- **Save** keeps the normalized host, port, optional session and display name locally. Existing favorites appear in the Screen sidebar. Select a desktop and use **Edit** to update or remove it. Editing starts no connection. The launcher never collects passwords or authentication tokens.
- **SSH tunnel** lists running local TCP rules bound to loopback with a fixed port. **Open in Amazon DCV…** on a rule preselects it. The launcher verifies the tunnel identity, SSH arguments, rule and running state again before opening the forward’s local address. Keep the tunnel running while using the desktop. Choose TCP or WebSocket in the client if necessary. [QUIC requires a direct UDP route](https://docs.aws.amazon.com/dcv/latest/userguide/using-connecting-mac.html). A certificate issued to the EC2 hostname can fail verification on loopback. Confirm its fingerprint with the server administrator before trusting it. Use the certificate’s hostname over a trusted network when required.
- iPhone and iPad have no corresponding launch action. [Amazon’s client requirements](https://docs.aws.amazon.com/dcv/latest/userguide/requirements.html) list desktop clients and exclude mobile web clients.

## Watching a VNC desktop

- On Mac, choose **Screen** in the footer or click the display button on a desktop row. Loopback forwards to ports 5900–5999 appear even when stopped. **Add Desktop… → Screen Sharing** supports choosing an existing custom forward or creating a local forward. A rule’s **Open Screen** action also works with a stopped custom port. The sidebar searches the desktop name, login type and address.
- The viewer uses the selected rule’s fixed local port. Opening the form leaves the tunnel alone. **Connect** starts a stopped tunnel, waits for the forwards and checks the saved route again. Stopping an established tunnel or editing the profile drops the old session and form. Screen stays open for another selection.
- On iPhone or iPad, connect to the SSH host. Choose **Open VNC** in the Home or Start header. The port defaults to 5900. The channel always goes to loopback on that SSH host.
- On a partially folded iPhone Duo, the host information and login form use opposite sides of the hinge when space permits. The port and password fields stay in the same form as the fold changes.
- On Mac, **Mac User** is initially selected. The login choice is remembered per forward. The password is cleared when the method changes. Verify the displayed destination and enter an account allowed to share that Mac’s screen. A username in the SSH address is suggested only for a destination on the SSH host’s loopback interface. The account is editable. No SSH password is used. The separate VNC password setting can stay off.
- For classic VNC, select **VNC Password** on Mac and enter the password if required. When the server requires Mac User, RelayBar displays the account fields and waits for **Try again**. It never retries with a different method on its own.
- Choose **Connect**. The viewer asks for a shared session. The remote screen fits the available space. Each connection starts in view-only mode. **Disconnect** clears the picture. Closing the viewer leaves SSH running. The Mac form clears its password after each attempt. SSH authentication is separate.

## Saved logins on Mac

- The Mac window keeps at least 650 × 460 points of content. The destination and route sit above the login method and editable fields. The SSH state and view-only reminder sit next to **Connect**.
- **Save in Keychain** starts on inside the form. After a password-authenticated connection shows its first desktop image, Screen saves the login in the Mac’s local Keychain. A failed, cancelled or passwordless connection cannot save a typed password.
- Reopen the desktop and choose **Connect**. The form shows the saved username for Mac User, a masked placeholder and one **Saved in Keychain** row with **Forget**. The viewer requests the password only after the SSH forward starts. Editing the username or typing a password cancels reuse for that attempt.
- Each forward has separate Mac User and VNC Password logins. A successful replacement changes only the selected login. Turn off **Update in Keychain** for a one-time login that preserves the previous password. **Forget** removes the selected saved login immediately and turns off saving in this form. Removing a custom desktop or its forward clears both logins.
- The Keychain item depends on the profile, SSH target and arguments, rule, listener and remote destination. A rename retains the login. Reuse also requires a matching SSH host key from the running forward. If it cannot be verified, check the host before entering the password again. A forwarding destination beyond the SSH host still requires a trusted onward connection.

## Display options

The overlapping rectangles open Display options. The current resolution comes from the server. The initial view fits the desktop without changing its resolution.

- **Fit to Window** shows the whole remote desktop. **Actual Pixels (1:1)** maps one remote pixel to one physical display pixel. Zoom In and Zoom Out work independently of server support. In view-only mode pinch to zoom around a point and drag to pan. Control sends gestures to the desktop instead. Its input surface moves with the image and excludes margins.
- **Remote Resolution…** appears when the server reports one screen occupying the entire framebuffer. Choose **Auto** for one pixel per viewer point, **Retina** for display pixels, a preset or **Custom**. Apply changes the remote desktop for everyone sharing it. **Keep server size** stops following local changes and leaves the current remote size in place. A new session starts with this setting.
- Auto and Retina respect the decoder budget and preserve the aspect ratio. Window and display changes settle for 350 ms. Only one resize can be outstanding. Once the response arrives the viewer considers the latest target. A denial, another viewer changing the layout or eight seconds without confirmation stops automatic requests. Local viewing and zoom remain available. A forwarded request can still take effect later.
- The viewer does not change multi-screen layouts or try to resize a server that only supports the original DesktopSize notifications. A server may reject a request even when it advertises support.

## Controlling the desktop

Turn on **Control** once a picture appears. The question mark on Mac and Gesture Help in the mobile Display menu explain the controls. The editing controls appear only while Control is on.

| Action | Mac | iPhone and iPad |
| --- | --- | --- |
| Click | Click | Tap |
| Drag | Press and drag | Drag one finger from the item |
| Right-click | Secondary click | Tap with two fingers |
| Scroll vertically | Wheel or trackpad | Swipe with two fingers |

The viewer ignores presses in the margins and clamps a drag to the edge of the image. Turning off Control releases a held button. A remote resize or loss of Mac window focus turns Control off. Leaving the foreground on mobile closes the viewer.

## Typing and clipboard

On Mac, click inside the desktop to focus it. On iPhone or iPad, choose **Show keyboard** to type with the system or hardware keyboard. The key strip adds Escape, Tab, a one-shot Ctrl, arrows and navigation keys. The remote desktop accepts the committed text. Each keystroke releases its own modifiers.

- **Edit remote desktop** offers copy, cut, paste, Select All, Undo, Redo and Save. The remote application performs the edit. Command shortcuts for A, C, X, V, Z, Y, S and F target Control-based applications. Other system shortcuts stay local. Use Shift-Command-C or Shift-Command-V for terminals that require Control-Shift. A physical Control-C goes to the remote application directly.
- Copy or Cut asks the remote application to update its clipboard. Only the first nonempty server text received within three seconds of that action can replace the local clipboard. The pending request expires when Control ends. Servers that do not send clipboard updates cannot copy out.
- Paste reads local text once, normalizes line endings and sends [ClientCutText](https://www.rfc-editor.org/rfc/rfc6143.html#section-7.5.6) followed by the remote paste shortcut. Classic clipboard text is Latin-1 and the input limit is 64 KiB of UTF-8. **Paste as Keystrokes** works without remote clipboard sharing and is the automatic fallback for other characters. It sends one line without control characters, up to 4,096 scalars. Unicode key support depends on the remote server and keyboard layout. Images, rich content and files do not transfer.

## Mini keyboard and trackpad

With Control enabled, use **Edit remote desktop → Mini Keyboard & Trackpad** on a sufficiently large mobile screen. When the active fold divides an iPhone Duo, the desktop and controls use opposite sides of the hinge and its margins. A horizontal fold puts the controls below the desktop. A vertical fold puts them on the right. The keyboard button returns to the regular controls. The standard keyboard handles other layouts and input methods.

Slide on the mouse face to move the pointer. Tap for a click, hold and move to drag, tap with two fingers for a right-click or swipe with two fingers to scroll. Lifting and moving again continues from the previous position. The cursor moves in desktop pixels. Touching the picture directly switches back to direct touch. Temporary mobile keyboard changes during Control do not request a remote resize.

## Protocol and limits

Both apps handle [RFB 3.3, 3.7 and 3.8](https://www.rfc-editor.org/rfc/rfc6143.html) with no authentication or classic VNC password authentication (the first eight UTF-8 bytes).

RelayBar on macOS also accepts Apple’s 003.889 greeting as RFB 3.8 and supports Apple Remote Desktop account authentication when the server offers security type 30. Each field permits 1–63 UTF-8 bytes without a null byte. The legacy exchange uses ephemeral Diffie–Hellman and an MD5-derived AES key for the two credential fields. It accepts standard 1024–4096-bit MODP groups and checks other 1024–2048-bit moduli for primality. Unsupported offers fail without sending the Mac password. The viewer does not implement Apple’s other authentication methods, high-performance streaming or TLS negotiation.

Keep the connection inside a trusted SSH tunnel. The account exchange alone does not authenticate the server or protect desktop traffic. SSH protects the path to the SSH host. A rule forwarding onward to a different machine adds a separate network hop.

The viewer requests CopyRect for moving existing pixels, [zlib](https://github.com/rfbproto/rfbproto/blob/master/rfbproto.rst#zlib-encoding) for compressed rectangles, raw 32-bit pixels as a fallback and both DesktopSize and [ExtendedDesktopSize](https://github.com/rfbproto/rfbproto/blob/master/rfbproto.rst#extendeddesktopsize-pseudo-encoding) notifications. The server chooses the encoding. Raw video or frequent full-screen updates can use considerable bandwidth. A first frame must arrive within 20 seconds. A legacy resize requests a new full frame. Extended layouts use incremental requests to avoid an announcement loop. A size change invalidates the decoder buffer, while the last displayed image stays until actual pixels arrive. The viewer paces incremental requests at a minimum interval of 16 ms.

One writer orders update requests, [SetDesktopSize](https://github.com/rfbproto/rfbproto/blob/master/rfbproto.rst#setdesktopsize) requests, [key events](https://www.rfc-editor.org/rfc/rfc6143.html#section-7.5.4), clipboard writes and [pointer events](https://www.rfc-editor.org/rfc/rfc6143.html#section-7.5.5) independently of incoming frames. Consecutive unsent movements collapse to the latest position. Button transitions retain their order. Bulk text has a separate allowance of 64 KiB plus packet overhead. If other pending writes exceed 4 KiB, the viewer discards the backlog, attempts a final release and ends the session.

A frame is limited to 10,485,760 pixels with each dimension at most 8,192. The decoder reads and inflates chunks of up to 64 KiB. It checks source and destination bounds and the exact decoded length before displaying the update. Server clipboard messages are bounded to 1 MiB and ignored outside a pending copy. Larger clipboard messages, invalid geometry and unknown encodings stop the session. Desktop images and passwords stay out of preferences, file history and the viewer cache.
