# App Review notes

RelayBar has no VPN functionality and does not require a VPN. It does not install a VPN profile, change device routing, or intercept traffic from other apps. SSH port forwarding is limited to individual connections that the user opens in RelayBar, such as a web dashboard or a VNC session. RelayBar collects, uses, stores, and shares no VPN data.

RelayBar is a client for SSH servers chosen by the user. There is no RelayBar account, subscription, or developer-hosted backend.

To explore without credentials, launch the app and choose Explore sample files on the connection screen. Open Evaluation summary, scroll through the table and Markdown, then return to Home. Browse poster-study to inspect the bundled files. Open Run monitor to view a sample dashboard. On iPad, open a document and use Open beside reader to put Run monitor next to it. Done exits the sample workspace.

The sample files and services run in the app. They demonstrate the interface without authenticating to an external server. The sample desktop is simulated. Live SSH, SFTP and VNC require a reachable server the reviewer is authorized to use.

For a live connection, enter user@host, compare the displayed host key with the server fingerprint, and authenticate. A local-network prompt may appear for LAN hosts. Enter a port to open a service on the host. WebKit displays service pages, with separate consent for services that require exact localhost. Background processing is for user-initiated file transfers.

Screen opens from Hosts before SSH setup. An Amazon DCV address opens in the browser only when the reviewer chooses Open in Browser or taps a saved desktop. The server handles its login. With SSH connected, Screen also offers Screen Sharing and a private HTTPS route for DCV. Mac User and VNC Password use separate credentials. The first desktop image starts view-only. Save in Keychain is optional. The mobile app does not capture microphone audio.

## More checks for the reviewer

From the sample workspace, open Search and enter `6006` for Run monitor or `8888` for Notebooks. The simulated notebook service requires the exact name localhost. Choose whether to allow that connection. Use the samples folder to open an image with its generation details.

The App Transport Security exceptions are scoped to local networking, localhost and its subdomains, and the sample page’s reserved name `reference.invalid`. Internet access for HTML file previews requires per-host consent.

## If App Review requests live credentials

The sample is available in the release build without launch arguments. It covers the interface and local examples. The live SSH handshake and VNC server still require an authorized test host. If requested, use a dedicated restricted machine with approved sample content. Send temporary access information only through the private App Review form. Keep credentials and real addresses out of source control, store images and the tracker.
