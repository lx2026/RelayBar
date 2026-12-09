import Foundation

/// A remote path is bytes separated by the byte "/". Splitting and comparing it as Swift characters would join a "/" to a
/// combining mark that follows it, so a name that starts with one would lose its own part; and two Unicode spellings of
/// one name compare equal as characters though the host holds them as different names. These work on the UTF-8 bytes.
extension String {
  /// The "/"-separated parts of this path, split on the byte "/".
  public func pathParts(omittingEmpty: Bool = true) -> [String] {
    utf8.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: omittingEmpty).map { String(decoding: $0, as: UTF8.self) }
  }

  /// True when this path's bytes begin with `prefix`'s bytes.
  public func hasPathPrefix(_ prefix: String) -> Bool { utf8.starts(with: prefix.utf8) }

  /// True when this path holds the byte of the ASCII character `character`.
  public func containsPathByte(_ character: Unicode.Scalar) -> Bool { utf8.contains(UInt8(ascii: character)) }

  /// True when this path and `other` are the same bytes: the same name on the host, not merely the same characters.
  public func isSamePath(_ other: String) -> Bool { utf8.elementsEqual(other.utf8) }

  /// True when this path names something below `root`: its bytes begin with root's and then a "/" (root "/" is its own
  /// prefix), something follows, and no part of what follows is "." or "..". The root itself is not below it.
  public func isPath(inside root: String) -> Bool {
    let prefix = root.isSamePath("/") ? "/" : root + "/"
    guard hasPathPrefix(prefix) else { return false }
    let rest = utf8.dropFirst(prefix.utf8.count)
    return !rest.isEmpty && !rest.split(separator: UInt8(ascii: "/")).contains { $0.elementsEqual(".".utf8) || $0.elementsEqual("..".utf8) }
  }

  /// What follows `prefix` in this path, cut by byte: a combining mark straight after the prefix's last "/" stays with
  /// the name it begins. Cutting by character would take the mark away with the "/" and name another file.
  public func droppingPathPrefix(_ prefix: String) -> String { String(decoding: utf8.dropFirst(prefix.utf8.count), as: UTF8.self) }

  /// True when this is a path a host may be asked about or may name in a reply: it begins with the byte "/", is at most
  /// 16,384 bytes, holds no control character, and no part split by byte is "." or "..". Both apps check host paths
  /// by this one rule.
  public var isValidRemotePath: Bool {
    utf8.first == UInt8(ascii: "/") && utf8.count <= 16_384 && !containsControlCharacter
      && !utf8.split(separator: UInt8(ascii: "/")).contains(where: { $0.elementsEqual(".".utf8) || $0.elementsEqual("..".utf8) })
  }

  /// True when this is one name in a folder on a host: not empty, not "." or "..", no byte "/", at most 4,096 bytes and
  /// no control character.
  public var isValidRemoteName: Bool {
    !isEmpty && self != "." && self != ".." && !utf8.contains(UInt8(ascii: "/")) && utf8.count <= 4_096 && !containsControlCharacter
  }

  /// True when any scalar is a control character, a line break and NUL among them.
  public var containsControlCharacter: Bool { unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) } }

  /// This path as a dictionary or set key that keeps two Unicode spellings of one name apart.
  public var pathKey: PathKey { PathKey(self) }
}

/// A path keyed by its bytes. A `String` key would join two spellings of one name the host holds as two files.
public struct PathKey: Hashable, Sendable {
  public let bytes: [UInt8]
  public init(_ path: String) { bytes = Array(path.utf8) }
}
