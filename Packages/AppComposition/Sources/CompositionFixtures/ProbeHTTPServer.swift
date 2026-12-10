import Foundation
import Network
import os

/// A loopback HTTP server that answers each path with a raw response and records every request it reads. RelayBar's
/// Website Labels tests and the shared probe's tests ask it.
public final class ProbeHTTPServer: @unchecked Sendable {
    private struct State {
        var responses: [String: Data] = [:]
        public var requests: [String] = []
        var keptOpen: Set<String> = []
    }
    private let listener: NWListener
    private let state = OSAllocatedUnfairLock(initialState: State())
    public private(set) var port: UInt16 = 0

    public var requests: [String] { state.withLock { $0.requests } }
    public var paths: [String] { requests.map { Self.path(of: $0) } }

    public init() async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        let state = self.state
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, _ in
                let request = String(decoding: data ?? Data(), as: UTF8.self)
                let response = ProbeHTTPServer.respond(to: request, in: state)
                let staysOpen = state.withLock { $0.keptOpen.contains(ProbeHTTPServer.path(of: request)) }
                connection.send(content: response, completion: .contentProcessed { _ in
                    if !staysOpen {
                        connection.cancel()
                    }
                })
            }
        }
        port = try await withCheckedThrowingContinuation { continuation in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    continuation.resume(returning: listener.port?.rawValue ?? 0)
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    continuation.resume(throwing: error)
                default:
                    break
                }
            }
            listener.start(queue: .global())
        }
    }

    /// A complete response that closes its connection.
    public static func response(_ status: String, headers: [String] = [], body: String = "") -> Data {
        let lines = ["HTTP/1.1 \(status)", "Content-Type: text/html", "Content-Length: \(body.utf8.count)", "Connection: close"]
            + headers
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n" + body).utf8)
    }

    /// `keepingOpen` leaves the connection open after the response's bytes are sent.
    public func serve(_ path: String, with response: Data, keepingOpen: Bool = false) {
        state.withLock { current in
            current.responses[path] = response
            if keepingOpen {
                current.keptOpen.insert(path)
            }
        }
    }

    public func stop() {
        listener.cancel()
    }

    /// Stops listening and returns once the listener has let its port go.
    public func stopped() async {
        await withCheckedContinuation { done in
            listener.stateUpdateHandler = { if case .cancelled = $0 { done.resume() } }
            listener.cancel()
        }
    }

    private static func respond(to request: String, in state: OSAllocatedUnfairLock<State>) -> Data {
        state.withLock { current in
            current.requests.append(request)
            return current.responses[Self.path(of: request)] ?? Self.response("404 Not Found")
        }
    }

    private static func path(of request: String) -> String {
        request.split(separator: " ", maxSplits: 2).dropFirst().first.map(String.init) ?? ""
    }
}
