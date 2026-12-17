# Task 145 — Amazon DCV for EC2

## Outcome

Open a desktop on an existing Amazon DCV server directly from RelayBar. A user with a running SSH forward can use its local endpoint. A user with several EC2 desktops can save the addresses they choose.

## Delivery Boundary

The Mac can launch the native or web client. iPhone and iPad open a direct HTTPS client in the browser or use the private web view on a connected SSH host. The web client handles sign-in and streaming. The owner will test the EC2 sessions. Keep the SDK local to the compatibility experiment. Leave server provisioning and settings alone.

## Work

Offer DCV from the menu bar without requiring a tunnel, and from a qualifying local forward. Accept a host, optional port and optional session ID. Keep saved addresses separate from tunnels and reject credentials, tokens and ambiguous links. Supply a [local interactive example](../designs/media/145/amazon-dcv.html).

On mobile, make Screen available before SSH setup. Support a custom web client path. Exercise WebKit, the SDK, secure WebSockets and decoding on both mobile form factors.

## Acceptance

- A direct address launches the chosen client with the expected host, port and session. Saving and removing a desktop works across launches.
- A running forward uses its current loopback address. Removed, stopped or edited rules cannot launch from a stale selection.
- Invalid input and an unavailable client leave the form usable. The form initiates no connection until Open.
- Check both URL forms with injected launchers, verify the installed controls without reaching an EC2 host, and record the owner's remaining live check.
- Show the mobile SDK experiment's actual handshake and frame results separately from a live DCV login. Confirm the SSH route stays on its current host and requires certificate review for an unknown private certificate.
