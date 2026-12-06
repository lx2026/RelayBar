import DocumentReview
import Foundation
import RelayTransport

/// A review operation stays on the SFTP subsystem it started with, including its one conflict retry.
struct SFTPReview: Sendable {
  let client: SFTPClient
  let document: String
  let container: String
  let folder: String
  let target: String

  init(client: SFTPClient, document: String) throws {
    let components = document.split(separator: "/", omittingEmptySubsequences: false)
    guard components.count >= 2, components.first == "", components.dropFirst().allSatisfy({
      !$0.isEmpty && $0 != "." && $0 != ".." && !ReaderReservedNames.isReserved(String($0))
    }), document.rangeOfCharacter(from: .controlCharacters) == nil else { throw SFTPError.invalidPath }
    self.client = client
    self.document = document
    target = "/" + CommentsFile.path(for: document)
    folder = (target as NSString).deletingLastPathComponent
    container = (folder as NSString).deletingLastPathComponent
  }

  private func attributes(_ path: String) async throws -> FileAttributes? {
    do { return try await client.lstat(path) } catch SFTPError.noSuchFile { return nil }
  }

  private func directories(create: Bool) async throws -> Bool {
    guard try await client.realpath(document) == document,
          try await client.lstat(document).permissions.map({ $0 & 0o170000 }) == 0o100000 else {
      throw SFTPError.invalidPath
    }
    for path in [container, folder] {
      var info = try await attributes(path)
      if info == nil {
        guard create else { return false }
        do { try await client.makePrivateDirectory(path) }
        catch { guard try await attributes(path) != nil else { throw error } }
        info = try await client.lstat(path)
      }
      guard info?.permissions.map({ $0 & 0o170000 }) == 0o040000,
            try await client.realpath(path) == path else { throw SFTPError.symbolicLink }
    }
    return true
  }

  struct Snapshot {
    let size: UInt64?
    let modified: UInt32?
    let bytes: Data?
    var file: CommentsFile? { get throws { try bytes.map(CommentsFile.init(data:)) } }
  }

  func read() async throws -> Snapshot {
    let absent = Snapshot(size: nil, modified: nil, bytes: nil)
    guard try await directories(create: false), let info = try await attributes(target) else { return absent }
    guard info.permissions.map({ $0 & 0o170000 }) == 0o100000,
          let size = info.size, size <= CommentsFile.maximumBytes, let modified = info.modificationTime else {
      throw CommentsError.unreadable
    }
    let file = try await client.open(target)
    let buffer = ReviewBuffer()
    do {
      try await file.read(range: 0..<(size + 1), priority: .interactive) { await buffer.append($0) }
    } catch { try? await file.close(); throw error }
    try await file.close()
    let bytes = await buffer.bytes
    guard bytes.count == size, let current = try await attributes(target), current.size == size,
          current.modificationTime == modified, current.permissions == info.permissions else { throw SFTPError.fileChanged }
    return Snapshot(size: size, modified: modified, bytes: bytes)
  }

  func apply(_ change: CommentChange, facts: CommentDocumentFacts, lines: [String: CommentLineRange]) async throws -> CommentsFile {
    try await apply(change, facts: facts, lines: lines, install: install)
  }

  func apply(_ change: CommentChange, facts: CommentDocumentFacts, lines: [String: CommentLineRange],
             install: @Sendable (Data, Snapshot) async throws -> Void) async throws -> CommentsFile {
    guard facts.name == (document as NSString).lastPathComponent else { throw SFTPError.invalidPath }
    for attempt in 0...1 {
      do {
        let before = try await read()
        var file = try before.file ?? CommentsFile(document: facts)
        try file.apply(change)
        file.update(document: facts, lines: lines)
        let bytes = try file.encoded()
        try await install(bytes, before)
        return try CommentsFile(data: bytes)
      } catch SFTPError.fileChanged where attempt == 0 { continue }
    }
    throw SFTPError.fileChanged
  }

  func install(_ data: Data, matching before: Snapshot) async throws {
    _ = try CommentsFile(data: data)
    _ = try await directories(create: true)
    let temporary = folder + "/." + UUID().uuidString + ".tmp"
    let handle = try await client.createPrivateFile(temporary)
    do {
      try await handle.writeAndSync(data)
      try await handle.close()
      let current = try await read()
      guard before.size == current.size, before.modified == current.modified, before.bytes == current.bytes else {
        throw SFTPError.fileChanged
      }
      try Task.checkCancellation()
      do { try await client.rename(temporary, to: target, replacing: before.bytes != nil) }
      catch {
        if before.bytes == nil, try await attributes(target) != nil { throw SFTPError.fileChanged }
        throw error
      }
    } catch {
      try? await handle.close()
      await Task {
        if (try? await directories(create: false)) == true, let info = try? await client.lstat(temporary),
         let fingerprint = SFTPFileFingerprint(path: temporary, attributes: info) {
          try? await client.remove(temporary, matching: fingerprint)
        }
      }.value
      throw error
    }
  }
}

private actor ReviewBuffer {
  var bytes = Data()
  func append(_ data: Data) { bytes.append(data) }
}

extension RemoteAdapter: ReviewFiles {
  var reviewFiles: (any ReviewFiles)? { self }
  func comments(for path: String) async throws -> CommentsFile? {
    try await SFTPReview(client: session.sftp(), document: path).read().file
  }
  func apply(_ change: CommentChange, for path: String, facts: CommentDocumentFacts,
             lines: [String: CommentLineRange]) async throws -> CommentsFile {
    try await SFTPReview(client: session.sftp(), document: path).apply(change, facts: facts, lines: lines)
  }
}
