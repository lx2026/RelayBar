import DocumentReview
import CryptoKit
import Darwin
import Foundation

/// What a comments file holds as read.
public enum CommentsFileState: Equatable, Sendable {
  /// No comments file: the document has no comments.
  case none
  case readable(CommentsFile)
  /// A file that is not a version 1 comments file. It is left exactly as it is.
  case unreadable

  public var file: CommentsFile? { if case .readable(let file) = self { return file }; return nil }
  public var comments: [ReaderComment] { file?.comments ?? [] }
}

/// A comments file and the stamp it had when read, so a later look can tell whether it changed.
public struct CommentsSnapshot: Equatable, Sendable {
  public let state: CommentsFileState
  /// Device, inode, size and modification time; nil when there is no file.
  public let stamp: String?
}

/// Reads and writes the comments kept beside documents. Paths are relative to the library and "/"-separated.
/// A remote library will have an implementation of its own.
public protocol CommentStorage: Sendable {
  func read(documentPath: String) throws -> CommentsSnapshot
  /// The comments file's stamp, nil when there is none. Cheap enough to ask every second.
  func stamp(documentPath: String) throws -> String?
  /// The document's modification time.
  func modified(documentPath: String) throws -> Date?
  /// Reads the file again, applies the one change and the refreshed facts, and writes it in place atomically.
  /// A file that cannot be read as version 1 is left untouched and `CommentsError.unreadable` is thrown.
  func apply(_ change: CommentChange, documentPath: String, document: CommentDocumentFacts,
             lines: [String: CommentLineRange]) throws -> CommentsSnapshot
}

/// Comments in a folder on this Mac. The caller holds the library's folder access for the length of each call.
/// Every component is opened without following links, so a planted link cannot send a write elsewhere.
public struct LocalCommentStorage: CommentStorage {
  public let root: URL
  public init(root: URL) { self.root = root }

  public func read(documentPath: String) throws -> CommentsSnapshot {
    guard let folder = try openFolder(documentPath, create: false) else { return CommentsSnapshot(state: .none, stamp: nil) }
    defer { close(folder.fd) }
    return try read(in: folder.fd, name: folder.name)
  }

  public func stamp(documentPath: String) throws -> String? {
    guard let folder = try openFolder(documentPath, create: false, move: false) else { return nil }
    defer { close(folder.fd) }
    return try Self.stamp(at: folder.fd, name: folder.name)
  }

  public func modified(documentPath: String) throws -> Date? {
    let parts = try components(documentPath)
    let fd = try openDirectory(Array(parts.dropLast()))
    defer { close(fd) }
    var info = stat()
    guard fstatat(fd, parts.last!, &info, AT_SYMLINK_NOFOLLOW) == 0 else { return nil }
    return Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec) + TimeInterval(info.st_mtimespec.tv_nsec) / 1e9)
  }

  public func apply(_ change: CommentChange, documentPath: String, document: CommentDocumentFacts,
                    lines: [String: CommentLineRange]) throws -> CommentsSnapshot {
    let creating: Bool
    if case .add = change { creating = true } else { creating = false }
    guard let folder = try openFolder(documentPath, create: creating) else { throw CommentsError.missingComment }
    defer { close(folder.fd) }
    guard flock(folder.fd, LOCK_EX) == 0 else { throw CocoaError(.fileWriteUnknown) }
    // A file another program replaces between the reader's read and its write is read again, so its edit is kept.
    for _ in 0..<3 {
      let current = try read(in: folder.fd, name: folder.name)
      var file: CommentsFile
      switch current.state {
      case .unreadable: throw CommentsError.unreadable
      case .none: file = CommentsFile(document: document)
      case .readable(let existing): file = existing
      }
      try file.apply(change)
      file.update(document: document, lines: lines)
      let data = try file.encoded()
      guard try Self.replace(in: folder.fd, name: folder.name, with: data, expected: current.stamp) else { continue }
      return CommentsSnapshot(state: .readable(file), stamp: try Self.stamp(at: folder.fd, name: folder.name))
    }
    throw CommentsError.limit("The comments file kept changing. Try again.")
  }

  // MARK: Files

  private func read(in folder: Int32, name: String) throws -> CommentsSnapshot {
    let fd = openat(folder, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
    guard fd >= 0 else {
      if errno == ENOENT { return CommentsSnapshot(state: .none, stamp: nil) }
      // A link or anything else that cannot be opened as a file is not the reader's to replace.
      return CommentsSnapshot(state: .unreadable, stamp: try Self.stamp(at: folder, name: name))
    }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? handle.close() }
    var info = stat()
    guard fstat(fd, &info) == 0 else { throw CocoaError(.fileReadUnknown) }
    let stamp = Self.stamp(info)
    guard info.st_mode & S_IFMT == S_IFREG, info.st_size <= CommentsFile.maximumBytes else {
      return CommentsSnapshot(state: .unreadable, stamp: stamp)
    }
    let data = try handle.read(upToCount: CommentsFile.maximumBytes + 1) ?? Data()
    guard let file = try? CommentsFile(data: data) else { return CommentsSnapshot(state: .unreadable, stamp: stamp) }
    return CommentsSnapshot(state: .readable(file), stamp: stamp)
  }

  private static func stamp(_ info: stat) -> String {
    "\(info.st_dev):\(info.st_ino):\(info.st_size):\(info.st_mtimespec.tv_sec):\(info.st_mtimespec.tv_nsec):\(info.st_ctimespec.tv_nsec)"
  }

  private static func stamp(at folder: Int32, name: String) throws -> String? {
    var info = stat()
    guard fstatat(folder, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
      if errno == ENOENT { return nil }
      throw CocoaError(.fileReadNoPermission)
    }
    return stamp(info)
  }

  /// Writes a new file beside the old one and renames it over it, so a reader sees one or the other, never half.
  private static func replace(in folder: Int32, name: String, with data: Data, expected: String?) throws -> Bool {
    let temporary = ".\(name).\(UUID().uuidString).tmp"
    let fd = openat(folder, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o644)
    guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
    var written = false
    defer { if !written { unlinkat(folder, temporary, 0) } }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    do {
      try handle.write(contentsOf: data)
      try handle.synchronize()
      try handle.close()
    } catch { try? handle.close(); throw error }
    if expected == nil {
      if linkat(folder, temporary, folder, name, 0) == 0 { return true }
      if errno == EEXIST { return false }
      throw CocoaError(.fileWriteUnknown)
    }
    guard try stamp(at: folder, name: name) == expected else { return false }
    guard renameat(folder, temporary, folder, name) == 0 else { throw CocoaError(.fileWriteUnknown) }
    written = true
    return true
  }

  // MARK: Folders

  private func components(_ documentPath: String) throws -> [String] {
    let parts = try DocumentResources.components(documentPath)
    guard !parts.contains(where: { ReaderReservedNames.isReserved($0) }) else { throw CocoaError(.fileReadNoPermission) }
    return parts
  }

  /// Opens the folders below the root, or below the folder open at `base`, one component at a time.
  private func openDirectory(_ parts: [String], create: Bool = false, from base: Int32? = nil) throws -> Int32 {
    var fd = base.map { dup($0) } ?? open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
    guard fd >= 0 else { throw CocoaError(.fileReadNoPermission) }
    for part in parts {
      var next = openat(fd, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
      if next < 0, errno == ENOENT, create {
        if mkdirat(fd, part, 0o755) != 0, errno != EEXIST { close(fd); throw CocoaError(.fileWriteNoPermission) }
        next = openat(fd, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
      }
      let failure = errno
      close(fd)
      guard next >= 0 else {
        if failure == ENOENT { throw CocoaError(.fileNoSuchFile) }
        throw CocoaError(.fileReadNoPermission)
      }
      fd = next
    }
    return fd
  }

  /// The comments folder beside the document and the file's name in it; nil when it does not exist and `create` is
  /// false. What an earlier build left is settled first (`EarlierNames`): its folder is renamed, or, when both folders
  /// are there, the document's file is moved across if only the earlier folder has one. Whatever cannot be moved is
  /// used where it is. With `move` false nothing changes and the file found is the one used.
  private func openFolder(_ documentPath: String, create: Bool, move: Bool = true) throws -> (fd: Int32, name: String)? {
    let parts = try components(documentPath)
    let parent = try openDirectory(Array(parts.dropLast()))
    defer { close(parent) }
    let name = parts.last! + ".json"
    let reserved = EarlierNames.settle(CommentsFile.folder, in: parent, kind: "comments-folder", move: move)
    let earlier = reserved == CommentsFile.folder
      ? EarlierNames.earlier(reserved).flatMap { try? openDirectory([$0, CommentsFile.subfolder], from: parent) } : nil
    defer { if let earlier { close(earlier) } }
    let folder: Int32
    do {
      folder = try openDirectory([reserved, CommentsFile.subfolder], create: create || (move && earlier != nil), from: parent)
    } catch {
      if let earlier { return (dup(earlier), name) }
      if let error = error as? CocoaError, error.code == .fileNoSuchFile, !create { return nil }
      throw error
    }
    guard let earlier,
          EarlierNames.settleFile(name, from: earlier, into: folder, kind: "comments-file", move: move) == earlier else {
      return (folder, name)
    }
    close(folder)
    return (dup(earlier), name)
  }

  /// The SHA-256 of the bytes, in lowercase hexadecimal.
  public static func sha256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
}
