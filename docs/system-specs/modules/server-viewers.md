# Server viewers

## Watching a VNC desktop

- On Mac, start a local TCP forward to the VNC server. Choose **VNC** beside **Remote Files…**. A single eligible running forward opens directly. With several, choose a host and address. The shortcut is disabled when no running rule qualifies. The tunnel menu also offers **Open VNC**. A tunnel with several rules first lists the forwarding addresses. Choose the matching mapping to see its actions. The listener must be on loopback. The viewer uses that rule’s fixed local port. Reopening the same destination brings its window forward and preserves the session. Choosing a different one replaces the previous viewer.
- On iPhone or iPad, connect to the SSH host. Choose **Open VNC** in the Home or Start header. The port defaults to 5900. The channel always goes to loopback on that SSH host.
- On a partially folded iPhone Duo, the host information and login form use opposite sides of the hinge when space permits. The port and password fields stay in the same form as the fold changes.
- Enter a classic VNC password if required, then choose **Connect**. The viewer asks for a shared session. The remote screen fits the available space. Each connection starts in view-only mode. **Disconnect** clears the picture. Closing the viewer leaves SSH running. Type or paste a password for this attempt. Submitting, changing the port or closing the form clears the field. The viewer does not query, save or delete Keychain items. Earlier saved viewer records and external items are left untouched. SSH authentication is separate.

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

The shared client handles [RFB 3.3, 3.7 and 3.8](https://www.rfc-editor.org/rfc/rfc6143.html), with no VNC authentication or classic VNC password authentication (the first eight UTF-8 bytes, as specified by RFB). Other authentication schemes, including vendor-specific login and TLS negotiation, are unsupported. On Mac, SSH protects the path to the SSH host. A rule forwarding onward to a different machine adds a separate network hop.

The viewer requests CopyRect for moving existing pixels, [zlib](https://github.com/rfbproto/rfbproto/blob/master/rfbproto.rst#zlib-encoding) for compressed rectangles, raw 32-bit pixels as a fallback and both DesktopSize and [ExtendedDesktopSize](https://github.com/rfbproto/rfbproto/blob/master/rfbproto.rst#extendeddesktopsize-pseudo-encoding) notifications. The server chooses the encoding. Raw video or frequent full-screen updates can use considerable bandwidth. A first frame must arrive within 20 seconds. A legacy resize requests a new full frame. Extended layouts use incremental requests to avoid an announcement loop. A size change invalidates the decoder buffer, while the last displayed image stays until actual pixels arrive. The viewer paces incremental requests at a minimum interval of 16 ms.

One writer orders update requests, [SetDesktopSize](https://github.com/rfbproto/rfbproto/blob/master/rfbproto.rst#setdesktopsize) requests, [key events](https://www.rfc-editor.org/rfc/rfc6143.html#section-7.5.4), clipboard writes and [pointer events](https://www.rfc-editor.org/rfc/rfc6143.html#section-7.5.5) independently of incoming frames. Consecutive unsent movements collapse to the latest position. Button transitions retain their order. Bulk text has a separate allowance of 64 KiB plus packet overhead. If other pending writes exceed 4 KiB, the viewer discards the backlog, attempts a final release and ends the session.

A frame is limited to 10,485,760 pixels with each dimension at most 8,192. The decoder reads and inflates chunks of up to 64 KiB. It checks source and destination bounds and the exact decoded length before displaying the update. Server clipboard messages are bounded to 1 MiB and ignored outside a pending copy. Larger clipboard messages, invalid geometry and unknown encodings stop the session. Images and passwords are never written to the viewer’s preferences, cache or history.
