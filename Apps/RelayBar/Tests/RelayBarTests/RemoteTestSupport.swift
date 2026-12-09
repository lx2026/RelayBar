@testable import RelayBar
import RemoteHostContracts

extension RemoteFileBroker {
    /// The companions of `entry` among `entries`, as a listing groups them. The broker itself keeps each listing's
    /// grouping and reads it through its private `members(_:name:path:)`; the tests ask for one entry's group directly.
    nonisolated static func companions(for entry: HostEntry, entries: [HostEntry]) -> [HostEntry] {
        companionGroups(entries)[entry.path] ?? []
    }
}

extension RemoteLocation {
    /// One remembered location per connection and normalised path: what the tests check the catalog keeps unique.
    var key: Key {
        Key(connection: server.connectionIdentity, path: RemotePath.normalized(path))
    }
}
