/// A remote path is bytes separated by the byte "/". Splitting and comparing it as Swift characters would join a "/" to a
/// combining mark that follows it, so a name that starts with one would lose its own part. These work on the UTF-8 bytes.
extension String {
  /// The "/"-separated parts of this path, split on the byte "/".
  public func pathParts(omittingEmpty: Bool = true) -> [String] {
    utf8.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: omittingEmpty).map { String(decoding: $0, as: UTF8.self) }
  }

  /// True when this path's bytes begin with `prefix`'s bytes.
  public func hasPathPrefix(_ prefix: String) -> Bool { utf8.starts(with: prefix.utf8) }

  /// True when this path holds the byte of the ASCII character `character`.
  public func containsPathByte(_ character: Unicode.Scalar) -> Bool { utf8.contains(UInt8(ascii: character)) }
}
