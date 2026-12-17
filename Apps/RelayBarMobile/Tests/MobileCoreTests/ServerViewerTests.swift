#if os(macOS)
import Composition
import Foundation
import Network
import OpenSSHTestServer
import RelayTransport
import Testing
@testable import MobileCore
@testable import MobileUI
@testable import ServerViewers

@Test func onlyBundledDesktopSkipsLogin() {
  let forward = ServerConnection(host: "Studio Mac", fixedPort: 5900) { _, _ in
    Issue.record("Reviewing the destination opened a stream")
  }
  #expect(!forward.isSampleDesktop)
  #expect(ServerConnection.demoDesktop.isSampleDesktop)
  #expect(ServerConnection.demoDesktop.host == "Sample desktop")
}

private func macGreeting() throws -> Data {
  let group = """
  ///////////JD9qiIWjCNMTGYouA3BzRKQJOCIpnzHQCC76mOxObIlFKCHmONATd75UZs806QxswKwpt8l8UN0/h
  NW1tUcJF5IW1dmJefsb0TELppjftawv/XLb0Brft7jhr+1qJn6WunyQRfEsf5kkoZlHs5lOB//////////8=
  """
  let prime = try #require(Data(base64Encoded: group, options: .ignoreUnknownCharacters))
  return Data("RFB 003.889\n".utf8) + Data([2, 2, 30, 0, 2, 0, 128]) + prime + Data(count: 127) + Data([2])
}

/// Send a tap while a second update is pending. An idle desktop sends no more pixels.
/// Reopen the same real SSH channel type for two Apple sign-ins after the anonymous session.
@Test(.timeLimit(.minutes(1))) func serverViewerOverSSH() async throws {
  let fixture = try OpenSSHFixture()
  defer { fixture.cleanup() }
  try await fixture.start()
  let session = SSHSession(fixture.configuration())
  _ = try await session.resume()
  do {
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
    let listener = try NWListener(using: parameters)
    defer { listener.cancel() }
    let welcome = Data("RFB 003.008\n".utf8) + Data([1, 1, 0, 0, 0, 0, 0, 1, 0, 1])
      + Data(count: 20)
    let layout = Data([0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 1, 255, 255, 254, 204, 1, 0, 0, 0])
    let screen = Data([0, 0, 0, 7, 0, 0, 0, 0, 0, 1, 0, 1, 0, 0, 0, 0])
    let pixels = layout + screen + Data([0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 1, 0, 0, 0, 0, 12, 34, 56, 0])
    let mac = try macGreeting() + welcome.dropFirst(14) + pixels
    let sockets = AsyncStream<NWConnection>.makeStream()
    defer { sockets.continuation.finish() }
    listener.newConnectionHandler = { socket in
      socket.start(queue: .global())
      sockets.continuation.yield(socket)
    }
    let port = try await withCheckedThrowingContinuation { (ready: CheckedContinuation<UInt16, Error>) in
      listener.stateUpdateHandler = { state in
        switch state {
        case .ready:
          listener.stateUpdateHandler = nil
          ready.resume(returning: listener.port!.rawValue)
        case .failed(let error):
          listener.stateUpdateHandler = nil
          ready.resume(throwing: error)
        default: break
        }
      }
      listener.start(queue: .global())
    }
    #expect(MobileComposition.plugins.serverViewers.contains { $0.id == "vnc" })
    let connection = ServerConnection.mobile(host: "fixture", account: "ssh-user", opener: session)
    #expect(connection.suggestedUsername == "ssh-user")
    var accepted = sockets.stream.makeAsyncIterator()
    for macUser in [false, true, true] {
      let pointer = await VNCPointer()
      async let viewer: Void = connection.open(port) { stream in
        try await pointer.run(stream, password: macUser ? "synthetic-long-password" : "",
                              macUser: macUser ? "local-user" : nil) { image in
          #expect(image.width == 1 && image.height == 1)
          #expect(image.dataProvider?.data as Data? == Data([12, 34, 56, 0]))
          await pointer.setSize(CGSize(width: image.width, height: image.height))
        }
      }
      let socket = try #require(await accepted.next())
      defer { socket.cancel() }
      socket.send(content: macUser ? mac : welcome + pixels, completion: .idempotent)
      // Banner, authentication, shared flag, pixel format, encodings and three update requests (including layout discovery).
      let handshake = try await receive(socket, count: 88 + (macUser ? 256 : 0))
      #expect(handshake.prefix(13) == Data("RFB 003.008\n".utf8) + Data([macUser ? 30 : 1]))
      #expect(await !pointer.enabled)
      try #require(handshake.suffix(10) == Data([3, 1, 0, 0, 0, 0, 0, 1, 0, 1]))
      let start = ContinuousClock.now
      await MainActor.run {
        pointer.setEnabled(true)
        var touch = DesktopTouch.idle
        touch.begin([.zero], pointer: pointer)
        touch.end(in: CGSize(width: 1, height: 1), pointer: pointer)
      }
      let tap = try await receive(socket, count: 12)
      #expect(tap == Data([5, 1, 0, 0, 0, 0, 5, 0, 0, 0, 0, 0]))
      print("Idle desktop tap through local SSH in \(start.duration(to: .now))")
      // Key events and paste share the same writer as the touch. Neither waits for a new frame.
      await MainActor.run {
        pointer.keyboard.type("hi")
        pointer.keyboard.paste("ok")
      }
      let input = try await receive(socket, count: 74)
      let key: (UInt8) -> Data = { Data([4, 1, 0, 0, 0, 0, 0, $0, 4, 0, 0, 0, 0, 0, 0, $0]) }
      let text = key(104) + key(105) + Data([6, 0, 0, 0, 0, 0, 0, 2, 111, 107])
      let modifier: UInt8 = macUser ? 235 : 227
      let paste = Data([4, 1, 0, 0, 0, 0, 255, modifier]) + key(118) + Data([4, 0, 0, 0, 0, 0, 255, modifier])
      #expect(input == text + paste)
      // Resize must reach the server while the reader is still waiting on an idle frame.
      await MainActor.run {
        pointer.resolution.choose(.fixed(VNCSize(1920, 1080)!))
      }
      let request = try await receive(socket, count: 24)
      #expect(request == Data([251, 0, 7, 128, 4, 56, 1, 0, 0, 0, 0, 7, 0, 0, 0, 0, 7, 128, 4, 56, 0, 0, 0, 0]))
      await pointer.finish()
      try await viewer
    }
    await session.suspend()
  } catch {
    await session.suspend()
    throw error
  }
}

private func receive(_ socket: NWConnection, count: Int) async throws -> Data {
  // The desktop is allowed to sit idle between actions. Bound only the wait for the expected packet.
  let timeout = Task {
    try await Task.sleep(for: .seconds(5))
    socket.cancel()
  }
  defer { timeout.cancel() }
  let packet: Data = try await withTaskCancellationHandler {
    try await withCheckedThrowingContinuation { reply in
      socket.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
        if let error { reply.resume(throwing: error) }
        else { reply.resume(returning: data ?? Data()) }
      }
    }
  } onCancel: {
    socket.cancel()
  }
  try #require(packet.count == count, "The test socket closed before the packet was complete")
  return packet
}
#endif
