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
}
