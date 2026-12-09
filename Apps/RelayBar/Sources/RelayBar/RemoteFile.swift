import DocumentReview
import RemoteHostContracts
import PreviewSupport
import Foundation

/// Saved as JSON with the keys `id`, `name`, `sshHost` and `additionalArguments`, as every build has saved it.
struct RemoteServer: Identifiable, Hashable, Sendable, Codable {
    struct ConnectionIdentity: Hashable, Sendable {
        let sshHost: String
        let additionalArguments: [String]
    }

    let id: UUID
    let name: String
    let sshHost: String
    let additionalArguments: [String]

    init(
        id: UUID,
        name: String,
        sshHost: String,
        additionalArguments: [String]
    ) {
        self.id = id
        self.name = name
        self.sshHost = sshHost
        self.additionalArguments = additionalArguments
    }

    init(tunnel: Tunnel) {
        id = tunnel.id
        sshHost = tunnel.sshHost
        additionalArguments = tunnel.additionalArguments

        let savedName = tunnel.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let generatedSingleRuleName = tunnel.rules.first?.displaySummary
        let generatedMultiRuleName = "\(tunnel.sshHost) · \(tunnel.rules.count) rules"
        if
            savedName.isEmpty
                || savedName == tunnel.destinationEndpoint
                || savedName == generatedSingleRuleName
                || savedName == generatedMultiRuleName
        {
            name = tunnel.sshHost
        } else {
            name = savedName
        }
    }

    var displayName: String {
        name == sshHost ? name : "\(name) — \(sshHost)"
    }

    var connectionIdentity: ConnectionIdentity {
        ConnectionIdentity(
            sshHost: sshHost,
            additionalArguments: additionalArguments
        )
    }
}

/// A folder opened on a host, as the catalog saves it: its JSON is what every build has written under
/// `remoteFiles.recentLocations.v1`, with `openedAt` missing from records written before it was kept.
struct RemoteLocation: Identifiable, Hashable, Sendable, Codable {
    struct Key: Hashable, Sendable {
        let connection: RemoteServer.ConnectionIdentity
        let path: String
    }

    let id: UUID
    let server: RemoteServer
    let path: String
    /// When the folder was last opened; not part of which folder it is.
    var openedAt: Date?

    init(id: UUID, server: RemoteServer, path: String, openedAt: Date? = nil) {
        self.id = id; self.server = server; self.path = path; self.openedAt = openedAt
    }

    /// One remembered location per connection and normalised path.
    var key: Key { Key(connection: server.connectionIdentity, path: RemotePath.normalized(path)) }

    static func == (left: RemoteLocation, right: RemoteLocation) -> Bool {
        left.id == right.id && left.server == right.server && left.path == right.path
    }
    func hash(into hasher: inout Hasher) { hasher.combine(id); hasher.combine(server); hasher.combine(path) }
}

struct RemoteFileEntry: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case directory
        case file
        case symbolicLink
    }

    let name: String
    let path: String
    let kind: Kind
    let size: Int64?
    let modificationText: String

    var isDirectory: Bool { kind == .directory }

}

/// How much of an upload's staged copy has reached the host.
struct RemoteUploadUpdate: Equatable, Sendable {
    let completedBytes: Int64
    let totalBytes: Int64

    init(completedBytes: Int64, totalBytes: Int64) {
        self.completedBytes = max(0, min(completedBytes, totalBytes))
        self.totalBytes = max(0, totalBytes)
    }
}

enum RemotePath {
    static let maximumUTF8ByteCount = 32 * 1_024

    /// An absolute path, at most 32 KiB, with no line break or control character.
    static func isValid(_ value: String) -> Bool {
        !value.isEmpty && value.hasPathPrefix("/") && value.utf8.count <= maximumUTF8ByteCount
            && !containsControlCharacters(value)
    }

    static func normalized(_ value: String) -> String {
        var end = value.endIndex
        while end > value.startIndex {
            let previous = value.index(before: end)
            guard value[previous] == "/" else { break }
            guard previous > value.startIndex else { return "/" }
            end = previous
        }
        return String(value[..<end])
    }

    static func joining(_ parent: String, _ name: String) -> String {
        parent == "/" ? "/\(name)" : "\(parent)/\(name)"
    }

    static func parent(of path: String) -> String {
        let normalizedPath = normalized(path)
        guard normalizedPath != "/" else { return "/" }
        let parent = (normalizedPath as NSString).deletingLastPathComponent
        return parent.isEmpty ? "/" : parent
    }

    /// Escaping `\` and `"` is sufficient, and deliberately so. sftp's own
    /// quoting suppresses `glob(3)` expansion: inside a quoted argument it
    /// escapes metacharacters before globbing, so `*`, `?`, and `[` are matched
    /// literally. Verified against OpenSSH 10.2 with directories named
    /// `star*dir`, `report[2026]`, `bra[ck]et.md`, and `draft?.md`, all of which
    /// resolve correctly. Do not add metacharacter escaping or rejection here;
    /// either one breaks paths that work today.
    static func batchQuoted(_ value: String) throws -> String {
        guard
            value.utf8.count <= maximumUTF8ByteCount,
            !containsControlCharacters(value)
        else {
            throw RemoteFileError.invalidPath
        }
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    private static func containsControlCharacters(_ value: String) -> Bool {
        value.unicodeScalars.contains {
            CharacterSet.controlCharacters.contains($0)
                || CharacterSet.newlines.contains($0)
        }
    }
}

enum RemoteFileError: LocalizedError, Equatable {
    case invalidConnection
    case invalidPath
    case connectionSessionUnavailable
    /// Every SSH connection RelayBar keeps is in use by a call or still starting, so no other host can be reached now.
    case connectionsInUse
    case tooManyEntries
    case responseTooLarge
    case previewTooLarge
    case malformedListing
    case commandFailed(String)
    /// `ssh` or `sftp` said the path is not there. Callers decide by this case, never by the sentence it reads as.
    case notFound
    case missingDownload
    case invalidUploadSource
    case uploadConflict
    case unsupportedUploadTarget
    case uploadCapabilityUnavailable(String)
    case uploadCleanupUnconfirmed(String)
    case deleteNotSubmitted(String)
    case deleteTargetChanged
    case deleteRejected(String)
    case deleteOutcomeUnknown

    /// What a person reads when RelayBar cannot take another remote call now.
    static let busy = "Remote viewer is busy. Retry shortly."

    var errorDescription: String? {
        switch self {
        case .invalidConnection:
            return "This saved server contains an invalid host or blocked SSH option."
        case .invalidPath:
            return "The remote path is not valid."
        case .connectionSessionUnavailable:
            return "RelayBar could not create a private SSH session."
        case .connectionsInUse:
            return Self.busy
        case .tooManyEntries:
            return "This folder contains too many items to show safely."
        case .responseTooLarge:
            return "The remote server returned more data than RelayBar can process safely."
        case .previewTooLarge:
            return "This file is too large to preview. Download it instead."
        case .malformedListing:
            return "RelayBar could not read this folder listing."
        case .commandFailed(let message):
            return message
        case .notFound:
            return SFTPRemoteFileService.SSHFailure.notFound.message
        case .missingDownload:
            return "The transfer finished without creating the requested item."
        case .invalidUploadSource:
            return "Choose one local regular file to upload."
        case .uploadConflict:
            return RemoteFileRules.uploadConflict
        case .unsupportedUploadTarget:
            return "RelayBar will not replace a remote folder or symbolic link."
        case .uploadCapabilityUnavailable(let capability):
            return "This server does not advertise the safe \(capability) capability required for upload."
        case .uploadCleanupUnconfirmed(let message):
            return "\(message) RelayBar could not confirm removal of its remote staging file."
        case .deleteNotSubmitted(let message):
            return "The file was not deleted. \(message)"
        case .deleteTargetChanged:
            return "The remote file changed before deletion, so RelayBar did not delete it. Refresh and try again."
        case .deleteRejected(let message):
            return "The server rejected the deletion. \(message)"
        case .deleteOutcomeUnknown:
            return "RelayBar lost contact while deleting. The outcome is unknown; RelayBar will check the folder without retrying deletion."
        }
    }
}

struct RemoteUploadCapabilities: Equatable, Sendable {
    let supportsHardLink: Bool
    let supportsPOSIXRename: Bool

    static func parse(_ diagnostics: String) -> RemoteUploadCapabilities {
        let lines = Set(
            diagnostics.split(whereSeparator: \.isNewline).map(String.init)
        )
        return RemoteUploadCapabilities(
            supportsHardLink: lines.contains(
                "debug2: Server supports extension \"hardlink@openssh.com\" revision 1"
            ),
            supportsPOSIXRename: lines.contains(
                "debug2: Server supports extension \"posix-rename@openssh.com\" revision 1"
            )
        )
    }
}

enum SFTPCommandBuilder {
    static func processArguments(
        for server: RemoteServer,
        controlSocket: URL? = nil,
        diagnosticLevel: Int = 0
    ) throws -> [String] {
        guard
            SSHArgumentPolicy.isValidHostTarget(server.sshHost),
            SSHArgumentPolicy.areAdditionalArgumentsSafe(server.additionalArguments)
        else {
            throw RemoteFileError.invalidConnection
        }

        var result = [
            "-b", "-",
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=10"
        ]
        if let controlSocket {
            result += [
                "-o", "ControlPath=\(controlSocket.path)",
                "-o", "ControlMaster=no"
            ]
        }
        var index = 0

        while index < server.additionalArguments.count {
            let argument = server.additionalArguments[index]

            if SSHArgumentPolicy.allowedFlags.contains(argument) {
                switch argument {
                case "-k":
                    result += ["-o", "GSSAPIDelegateCredentials=no"]
                default:
                    result.append(argument)
                }
                index += 1
                continue
            }

            if SSHArgumentPolicy.optionsWithValues.contains(argument) {
                index += 1
                guard index < server.additionalArguments.count else {
                    throw RemoteFileError.invalidConnection
                }
                append(option: argument, value: server.additionalArguments[index], to: &result)
                index += 1
                continue
            }

            guard let prefix = SSHArgumentPolicy.attachedOptionPrefixes.first(where: {
                argument.hasPrefix($0) && argument.count > $0.count
            }) else {
                throw RemoteFileError.invalidConnection
            }
            append(
                option: prefix,
                value: String(argument.dropFirst(prefix.count)),
                to: &result
            )
            index += 1
        }

        if diagnosticLevel > 0 {
            result.append("-" + String(repeating: "v", count: diagnosticLevel))
        }

        result.append(server.sshHost)
        return result
    }

    static func listCommand(path: String) throws -> String {
        "ls -la \(try RemotePath.batchQuoted(path))\n"
    }

    static func downloadCommand(
        remotePath: String,
        localPath: String,
        recursively: Bool
    ) throws -> String {
        let recursiveFlag = recursively ? "-R " : ""
        return "get \(recursiveFlag)\(try RemotePath.batchQuoted(remotePath)) \(try RemotePath.batchQuoted(localPath))\n"
    }

    static func uploadCommand(localPath: String, remotePath: String) throws -> String {
        "put \(try RemotePath.batchQuoted(localPath)) \(try RemotePath.batchQuoted(remotePath))\n"
    }

    static func hardLinkCommand(existingPath: String, newPath: String) throws -> String {
        "ln \(try RemotePath.batchQuoted(existingPath)) \(try RemotePath.batchQuoted(newPath))\n"
    }

    static func renameCommand(existingPath: String, newPath: String) throws -> String {
        "rename \(try RemotePath.batchQuoted(existingPath)) \(try RemotePath.batchQuoted(newPath))\n"
    }

    static func removeCommand(path: String) throws -> String {
        "rm \(try RemotePath.batchQuoted(path))\n"
    }

    static let quitCommand = "quit\n"
    /// The folder sftp starts in, which is the login's home.
    static let homeCommand = "pwd\n"

    private static func append(option: String, value: String, to result: inout [String]) {
        switch option {
        case "-p":
            result += ["-P", value]
        case "-l":
            result += ["-o", "User=\(value)"]
        default:
            result += [option, value]
        }
    }
}

enum SFTPListingParser {
    static let maximumEntryCount = PreviewLimits.entries
    static let maximumListingLineUTF8ByteCount = 32 * 1_024
    static let maximumEntryNameUTF8ByteCount = 4 * 1_024

    /// The folder `pwd` names in sftp's batch output, which also echoes the command; nil unless it names one absolute
    /// path.
    static func home(_ output: String) -> String? {
        let prefix = "Remote working directory: "
        let lines = output.split(whereSeparator: \.isNewline).filter { $0.hasPrefix(prefix) }
        guard lines.count == 1 else { return nil }
        let path = String(lines[0].dropFirst(prefix.count))
        return RemoteFileRules.validPath(path) ? path : nil
    }

    /// The entry `ls -la` printed for `path` itself, or nil when it listed a folder's contents instead. A folder's
    /// listing is still read, so a listing RelayBar cannot read is refused as a folder's would be.
    static func parseFile(_ output: String, path: String) throws -> RemoteFileEntry? {
        let normalizedPath = RemotePath.normalized(path)

        for rawLine in output.split(whereSeparator: \.isNewline) {
            guard rawLine.utf8.count <= maximumListingLineUTF8ByteCount else {
                throw RemoteFileError.malformedListing
            }
            if let entry = directFileEntry(
                from: String(rawLine),
                requestedPath: normalizedPath
            ) {
                return entry
            }
        }

        _ = try parse(output, parentPath: normalizedPath)
        return nil
    }

    static func parse(_ output: String, parentPath: String, now: Date = Date()) throws -> [RemoteFileEntry] {
        var entries: [RemoteFileEntry] = []
        var sawStructuredListingLine = false

        for rawLine in output.split(whereSeparator: \.isNewline) {
            guard rawLine.utf8.count <= maximumListingLineUTF8ByteCount else {
                throw RemoteFileError.malformedListing
            }
            let fields = listingFields(String(rawLine))
            guard fields.count == 9 else { continue }

            let permissions = String(fields[0])
            guard permissions.count >= 10 else { continue }
            guard let size = Int64(fields[4]), size >= 0 else { continue }
            sawStructuredListingLine = true

            var listedName = String(fields[8])
            let kind: RemoteFileEntry.Kind
            switch permissions.first {
            case "d":
                kind = .directory
            case "l":
                kind = .symbolicLink
                if let separator = listedName.range(of: " -> ") {
                    listedName = String(listedName[..<separator.lowerBound])
                }
            case "-":
                kind = .file
            default:
                continue
            }

            let name: String
            // By byte: a "/" followed by a combining mark is one Character, and the name after it is still a name.
            if listedName.hasPathPrefix("/") {
                let normalizedParent = RemotePath.normalized(parentPath)
                let expectedPrefix = normalizedParent == "/"
                    ? "/"
                    : "\(normalizedParent)/"
                guard listedName.hasPathPrefix(expectedPrefix) else {
                    throw RemoteFileError.malformedListing
                }
                name = String(decoding: listedName.utf8.dropFirst(expectedPrefix.utf8.count), as: UTF8.self)
            } else {
                name = listedName
            }

            guard name.utf8.count <= maximumEntryNameUTF8ByteCount else {
                throw RemoteFileError.malformedListing
            }
            guard name != ".", name != "..", isSafeEntryName(name) else { continue }
            let entryPath = RemotePath.joining(parentPath, name)
            guard RemotePath.isValid(entryPath) else {
                throw RemoteFileError.malformedListing
            }
            entries.append(
                RemoteFileEntry(
                    name: name,
                    path: entryPath,
                    kind: kind,
                    size: kind == .directory ? nil : size,
                    modificationText: "\(fields[5]) \(fields[6]) \(fields[7])"
                )
            )

            guard entries.count <= maximumEntryCount else {
                throw RemoteFileError.tooManyEntries
            }
        }

        if entries.isEmpty, !sawStructuredListingLine {
            let hasUnexpectedOutput = output
                .split(whereSeparator: \.isNewline)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .contains {
                    !$0.isEmpty
                        && !$0.hasPrefix("sftp>")
                        && !$0.hasPrefix("Connected to ")
                        && !$0.hasSuffix(":")
                        && !$0.hasPrefix("total ")
                }
            if hasUnexpectedOutput {
                throw RemoteFileError.malformedListing
            }
        }

        let dates = ListingDates(now: now)
        let dated = entries.map { ($0, dates.date($0.modificationText)?.timeIntervalSince1970) }
        return dated.sorted { a, b in
            FolderListing.precedes((a.0.name, a.0.isDirectory, a.1), (b.0.name, b.0.isDirectory, b.1))
        }.map(\.0)
    }

    /// Reads the modification time `ls -la` prints. OpenSSH prints a year for older files and a local time for
    /// recent ones.
    struct ListingDates {
        private let now: Date
        private let year: Int
        private let calendar = Calendar(identifier: .gregorian)
        private let recentFormat: DateFormatter
        private let olderFormat: DateFormatter
        init(now: Date = Date()) {
            func formatter(_ format: String) -> DateFormatter {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.dateFormat = format
                return formatter
            }
            self.now = now
            year = calendar.component(.year, from: now)
            recentFormat = formatter("MMM d HH:mm yyyy")
            olderFormat = formatter("MMM d yyyy")
        }
        func date(_ modificationText: String) -> Date? {
            let recent = modificationText.contains(":")
            let formatter = recent ? recentFormat : olderFormat
            let text = modificationText + (recent ? " " + String(year) : "")
            var date = formatter.date(from: text)
            // The time is the server's local time read in this Mac's zone, so it can appear up to
            // 26 hours ahead. Only a date further ahead than that belongs to last year.
            if recent, let candidate = date, candidate > now.addingTimeInterval(26 * 3600) {
                date = calendar.date(byAdding: .year, value: -1, to: candidate)
            }
            return date
        }
    }

    private static func isSafeEntryName(_ name: String) -> Bool {
        !name.isEmpty
            && !name.containsPathByte("/")
            && !name.unicodeScalars.contains {
                CharacterSet.controlCharacters.contains($0)
                    || CharacterSet.newlines.contains($0)
            }
    }

    /// The nine fields of an `ls -la` line, split at runs of ASCII spaces and tabs, the last holding the rest of the
    /// line. By byte: as characters a space and a combining mark after it are one, which would join a name that starts
    /// with the mark to the time before it.
    private static func listingFields(_ line: String) -> [String] {
        line.utf8.split(maxSplits: 8, omittingEmptySubsequences: true) { $0 == UInt8(ascii: " ") || $0 == UInt8(ascii: "\t") }
            .map { String(decoding: $0, as: UTF8.self) }
    }

    private static func directFileEntry(
        from line: String,
        requestedPath: String
    ) -> RemoteFileEntry? {
        let fields = listingFields(line)
        guard
            fields.count == 9,
            fields[0].count >= 10,
            let size = Int64(fields[4]),
            size >= 0
        else {
            return nil
        }

        let kind: RemoteFileEntry.Kind
        switch fields[0].first {
        case "-":
            kind = .file
        case "l":
            kind = .symbolicLink
        default:
            return nil
        }

        var listedName = String(fields[8])
        if kind == .symbolicLink, let separator = listedName.range(of: " -> ") {
            listedName = String(listedName[..<separator.lowerBound])
        }
        let requestedName = (requestedPath as NSString).lastPathComponent
        guard listedName.hasPathPrefix("/") else { return nil }
        let candidatePath = RemotePath.normalized(listedName)
        guard candidatePath.isSamePath(requestedPath) else { return nil }
        guard
            requestedName.utf8.count <= maximumEntryNameUTF8ByteCount,
            isSafeEntryName(requestedName)
        else {
            return nil
        }
        return RemoteFileEntry(
            name: requestedName,
            path: candidatePath,
            kind: kind,
            size: size,
            modificationText: "\(fields[5]) \(fields[6]) \(fields[7])"
        )
    }
}
