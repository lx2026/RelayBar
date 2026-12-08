import DocumentReview

extension String {
  /// What follows `prefix` in a path on this Mac, or nil when the path does not start with it. By byte first, so a
  /// name that starts with a combining mark straight after the prefix's last "/" keeps its mark (as characters, the
  /// "/" and the mark are one, and the path would not start with the prefix). Else by character: this Mac's file
  /// systems take two Unicode spellings of one name as the same name, and these checks have always matched them.
  func localPathRemainder(after prefix: String) -> String? {
    if hasPathPrefix(prefix) { return droppingPathPrefix(prefix) }
    if hasPrefix(prefix) { return String(dropFirst(prefix.count)) }
    return nil
  }

  /// Whether this folder path names `other`. In a library on this Mac, by byte or, failing that, by character, as
  /// `localPathRemainder` cuts: the file system takes two Unicode spellings of a name as one name and returns the one
  /// the name was made with, so one folder can reach the file list spelled two ways (a link typed composed into a
  /// folder made decomposed). On a host, by byte only: there the two spellings are two folders.
  func isSameFolder(_ other: String, onThisMac: Bool) -> Bool {
    isSamePath(other) || (onThisMac && self == other)
  }

  /// Whether this folder path starts with `prefix`, which ends in "/"; on this Mac by byte or else by character, on a
  /// host by byte only (`isSameFolder`).
  func hasFolderPrefix(_ prefix: String, onThisMac: Bool) -> Bool {
    hasPathPrefix(prefix) || (onThisMac && hasPrefix(prefix))
  }
}
