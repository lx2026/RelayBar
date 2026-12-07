import Foundation

/// Names the reader keeps for itself. A folder with one of these names holds the reader's own files, such as the comments
/// beside a document, and is never listed, counted, scanned or searched, in local and remote libraries alike and
/// whatever plugins are on. Mobile uses the same rule for Places and File Search. The name an earlier build gave the
/// folder is reserved alike.
public enum ReaderReservedNames {
  public static let names = Set(EarlierNames.both(CommentsFile.folder))

  public static func isReserved(_ name: String) -> Bool { names.contains(name.lowercased()) }

  /// True when any folder on a "/"-separated path is reserved.
  public static func isReserved(path: String) -> Bool {
    path.utf8.split(separator: UInt8(ascii: "/")).contains { isReserved(String(decoding: $0, as: UTF8.self)) }
  }
}
