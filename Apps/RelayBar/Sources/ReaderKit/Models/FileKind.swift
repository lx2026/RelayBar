import PreviewSupport
import Foundation
import ReaderCore

/// A subfolder shown as a tile in Icons mode.
public struct FolderTile: Identifiable, Hashable, Sendable {
  public let path: String
  public let name: String
  public var id: String { path }
  public init(path: String, name: String) {
    self.path = path
    self.name = name
  }
}

extension PhotoItem {
  /// The short kind label shown in chips: the extension in capitals, MD for Markdown and HTML for HTM.
  public var kindChip: String { KindCatalog.chip(forName: name, definition: facts.definition) }

  /// The kind in words, as the details rail's last line gives it.
  public var kindDescription: String { facts.definition.words(kindChip) }
}

extension FileTypeFilter {
  /// The kind filter's own wording, where "All kinds" stands for every file.
  public var kindTitle: String { self == .all ? "All kinds" : rawValue }
}
