import CryptoKit
import Foundation

/// The SHA-256 of some bytes as 64 lowercase hex digits: the name of a cache file, a host's id, a comments file's
/// document digest. Both apps write it into names and files, so its spelling never changes.
public enum ContentDigest {
  public static func sha256Hex(_ data: some DataProtocol) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  public static func sha256Hex(_ text: String) -> String { sha256Hex(Data(text.utf8)) }
}
