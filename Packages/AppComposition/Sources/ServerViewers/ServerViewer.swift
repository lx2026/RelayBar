import Composition
import Foundation
import SwiftUI

/// The app owns the SSH connection. Each invocation borrows one ordered, duplex stream
/// until the body returns, fails or is cancelled. A nil read means end of stream.
public struct ServerStream: Sendable {
    public let read: @Sendable () async throws -> Data?
    public let write: @Sendable (Data) async throws -> Void

    public init(read: @escaping @Sendable () async throws -> Data?,
                write: @escaping @Sendable (Data) async throws -> Void) {
        self.read = read
        self.write = write
    }
}

public struct ServerConnection: Sendable {
    public typealias Session = @Sendable (ServerStream) async throws -> Void
    public typealias Open = @Sendable (UInt16, @escaping Session) async throws -> Void
    public let host: String
    /// A running forward fixes the port. A direct SSH channel can select one on the host.
    public let fixedPort: UInt16?
    public let open: Open
    public init(host: String, fixedPort: UInt16? = nil, open: @escaping Open) {
        self.host = host
        self.fixedPort = fixedPort
        self.open = open
    }
}

/// A built-in plugin contributes its own presentation, including protocol-specific options.
public struct ServerViewer: PluginPart, Identifiable {
    public let id: String
    public let title: String
    public let symbol: String
    public let render: @MainActor @Sendable (ServerConnection) -> AnyView

    public init(id: String, title: String, symbol: String,
                render: @escaping @MainActor @Sendable (ServerConnection) -> AnyView) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.render = render
    }
}

public extension Array where Element == Plugin {
    var serverViewers: [ServerViewer] {
        filter { $0.descriptor == nil }.flatMap { $0.parts(ServerViewer.self) }
    }
}
