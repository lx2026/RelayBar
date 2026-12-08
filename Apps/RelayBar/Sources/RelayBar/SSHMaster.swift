import Darwin
import Foundation

/// How RelayBar starts an OpenSSH multiplexing master, for a tunnel and for the remote-file session alike: the options
/// both pass, and the private folder that holds the control socket. Each caller keeps its own timeouts and its own
/// further options.
enum SSHMaster {
    static let controlFolderPrefix = "RelayBar-SSH."
    static let controlSocketName = "s"
    static let openSSHBindTemporarySuffixByteCount = 17
    static let unixSocketPathByteCapacity = MemoryLayout.size(ofValue: sockaddr_un().sun_path)
    /// OpenSSH's mux listener first binds a sibling path with the `.XXXXXXXXXXXXXXXX` suffix from mux.c, then renames
    /// it to the final ControlPath. Both that suffix and the terminating NUL must fit within `sockaddr_un.sun_path`.
    static let maximumControlSocketPathByteCount = unixSocketPathByteCapacity - 1 - openSSHBindTemporarySuffixByteCount

    enum ControlFolderError: Error {
        /// `mkdtemp` failed, with its `errno` and the path it was given.
        case unavailable(Int32, path: String)
        /// The control socket's path would not fit; the folder made was removed.
        case pathTooLong
    }

    /// A new folder in `temporaryDirectory` that only this user can open, made at once by `mkdtemp` with a name no
    /// other path has, and the control socket's path inside it. Nothing that was already there is touched.
    static func makeControlFolder(in temporaryDirectory: URL,
                                  fileManager: FileManager = .default) throws -> (directory: URL, socket: URL) {
        let path = temporaryDirectory.appendingPathComponent("\(controlFolderPrefix)XXXXXXXX", isDirectory: true).path
        var template = Array(path.utf8CString)
        let made = template.withUnsafeMutableBufferPointer { buffer in
            buffer.baseAddress.map { Darwin.mkdtemp($0) != nil } ?? false
        }
        guard made else { throw ControlFolderError.unavailable(errno, path: path) }
        let directory = URL(fileURLWithPath: template.withUnsafeBufferPointer { String(cString: $0.baseAddress!) },
                            isDirectory: true)
        let socket = directory.appendingPathComponent(controlSocketName)
        guard socket.path.utf8.count <= maximumControlSocketPathByteCount else {
            try? fileManager.removeItem(at: directory)
            throw ControlFolderError.pathTooLong
        }
        return (directory, socket)
    }

    /// Removes a control folder this type made, and nothing else.
    static func removeControlFolder(_ directory: URL, fileManager: FileManager = .default) {
        guard directory.lastPathComponent.hasPrefix(controlFolderPrefix) else { return }
        try? fileManager.removeItem(at: directory)
    }

    /// A master's arguments: no command, no terminal, the control socket, `flags`, the options every master has,
    /// `options`, then the host's own arguments and the host.
    static func arguments(controlSocket: URL, flags: [String] = [], options: [String] = [],
                          additionalArguments: [String], host: String) -> [String] {
        ["-N", "-T", "-M", "-S", controlSocket.path] + flags + [
            "-o", "ControlPersist=no",
            "-o", "ClearAllForwardings=yes",
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=10",
            "-o", "ExitOnForwardFailure=yes",
            "-o", "ServerAliveInterval=30",
            "-o", "ServerAliveCountMax=3",
        ] + options + additionalArguments + [host]
    }
}
