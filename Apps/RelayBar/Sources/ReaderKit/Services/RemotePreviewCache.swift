import PreviewSupport
import RemoteHostContracts
import Foundation

/// Session-only derivatives and metadata; never reloads a previous session's index.
///
/// Each preview is one file: a four-byte length, the preview's fields as JSON without the picture, then the picture's
/// bytes as they are. A file in any other shape, such as the JSON with the picture in base64 that build 44 wrote, is
/// never read: the preview is made again.
public actor RemotePreviewCache {
  private let root: URL
  private let limit: Int64
  private var index: [URL: (Int64, Date)] = [:]
  static let fileExtension = "preview"
  public init(root: URL? = nil, limit: Int64 = 512 * 1_024 * 1_024) {
    self.root = root ?? RemoteSessionStorage.root.appendingPathComponent("Previews-\(UUID())", isDirectory: true)
    self.limit = limit
  }
  deinit { try? FileManager.default.removeItem(at: root) }
  public func clear() {
    index.removeAll()
    try? FileManager.default.removeItem(at: root)
  }
  private func url(_ key: String) -> URL {
    let digest = ContentDigest.sha256Hex(key)
    return root.appendingPathComponent(digest + "." + Self.fileExtension)
  }
  public func read(_ key: String) -> HostPreview? {
    let file = url(key)
    guard index[file] != nil,
          let value = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
          value.isRegularFile == true, value.isSymbolicLink != true, (value.fileSize ?? Int.max) <= 8 * 1_024 * 1_024,
          let data = try? Data(contentsOf: file), let result = Self.decode(data), result.fingerprint != nil else { return nil }
    index[file] = (Int64(data.count), .now)
    return result
  }
  public func write(_ result: HostPreview, key: String) throws {
    guard result.fingerprint != nil else { return }
    let data = try Self.encode(result)
    guard data.count <= 8 * 1_024 * 1_024 else { throw HostError("Remote preview is too large to cache.") }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    guard (try root.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink != true else { throw HostError("Unsafe preview cache.") }
    let file = url(key)
    try data.write(to: file, options: .atomic)
    index[file] = (Int64(data.count), .now)
    var total = index.values.reduce(Int64(0)) { $0 + $1.0 }, count = index.count
    guard total > limit || count > 5_000 else { return }
    for (url, value) in index.sorted(by: { $0.value.1 < $1.value.1 }) where total > limit || count > 5_000 {
      try FileManager.default.removeItem(at: url); total -= value.0; count -= 1; index.removeValue(forKey: url)
    }
  }

  static func encode(_ preview: HostPreview) throws -> Data {
    var fields = preview
    fields.image = nil
    let header = try JSONEncoder().encode(fields)
    var length = UInt32(header.count).bigEndian
    var data = Data(bytes: &length, count: 4)
    data.append(header)
    if let image = preview.image { data.append(image) }
    return data
  }

  /// Nil for anything not in this cache's own shape.
  static func decode(_ data: Data) -> HostPreview? {
    guard data.count >= 4 else { return nil }
    let length = data.prefix(4).reduce(0) { $0 << 8 | Int($1) }
    guard length <= data.count - 4,
          var preview = try? JSONDecoder().decode(HostPreview.self, from: data.dropFirst(4).prefix(length)),
          preview.image == nil else { return nil }
    let image = data.dropFirst(4 + length)
    preview.image = image.isEmpty ? nil : Data(image)
    return preview
  }
}
