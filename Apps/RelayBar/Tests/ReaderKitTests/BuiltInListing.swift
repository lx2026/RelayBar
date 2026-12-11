import CoreGraphics
import Foundation
import RemoteHostContracts
import ReaderCore
@testable import ReaderKit

// The tests list files with the catalog of RelayBar's own plugins, as the reader that mounts them does; a test of
// another plugin's kind builds its own catalog and passes it.

extension PhotoItem {
  /// A file of `format`, as a scan with the built-in catalog lists it.
  init(id: String, rootID: UUID, url: URL, relativePath: String, folderRelativePath: String, name: String,
       format: PhotoFormat, fileSize: Int64, createdAt: Date?, modifiedAt: Date?, fileIdentifier: String?,
       companions: [AssetFile] = [], archiveID: UUID? = nil, archiveManifest: AssetFile? = nil) {
    self.init(id: id, rootID: rootID, url: url, relativePath: relativePath, folderRelativePath: folderRelativePath,
              name: name, kind: Self.facts(format, name: name), fileSize: fileSize, createdAt: createdAt,
              modifiedAt: modifiedAt, fileIdentifier: fileIdentifier, companions: companions, archiveID: archiveID,
              archiveManifest: archiveManifest)
  }

  /// The facts the built-in catalog lists a file of this name with, when they are of `format`; else the format's own.
  static func facts(_ format: PhotoFormat, name: String) -> KindFacts {
    let listed = BuiltInKinds.catalog.facts(forName: name)
    return PhotoFormat(facts: listed, name: name) == format ? listed : format.facts
  }
}

extension FileScanner {
  static func scan(rootURL: URL, rootID: UUID) throws -> ScanResult {
    try scan(rootURL: rootURL, rootID: rootID, kinds: BuiltInKinds.catalog)
  }
  static func directory(rootURL: URL, rootID: UUID, path: String) throws -> ScanResult {
    try directory(rootURL: rootURL, rootID: rootID, path: path, kinds: BuiltInKinds.catalog)
  }
  static func item(_ file: AssetFile, rootID: UUID, format: PhotoFormat) -> PhotoItem {
    item(file, rootID: rootID, kind: PhotoItem.facts(format, name: file.url.lastPathComponent))
  }
}

extension ArchiveService {
  static func load(root: URL, rootID: UUID) -> (photos: [PhotoItem], warnings: [String]) {
    load(root: root, rootID: rootID, kinds: BuiltInKinds.catalog)
  }
}

extension LibraryScanWalker {
  static func walk(rootURL: URL, rootID: UUID, starts: [String], limits: LibraryScanLimits = .standard,
                   interval: Duration = .milliseconds(150), inbox: LibraryScanInbox? = nil,
                   emit: (LibraryScanBatch) -> Void) throws {
    try walk(rootURL: rootURL, rootID: rootID, kinds: BuiltInKinds.catalog, starts: starts, limits: limits,
             interval: interval, inbox: inbox, emit: emit)
  }
}

extension ImageRepository {
  /// A tile of the file at `url`, drawn from what its kind in the built-in catalog is drawn from.
  func image(for url: URL, maxPixelSize: Int, cacheImage: Bool = true) async -> CGImage? {
    let facts = BuiltInKinds.catalog.facts(forName: url.lastPathComponent)
    let source: ThumbnailSource = facts.viewer == .video ? .poster : facts.definition.drawsTile.map { .drawn($0) } ?? .image
    return await image(for: url, source: source, maxPixelSize: maxPixelSize, cacheImage: cacheImage)
  }
}

extension StartPage {
  static func content(_ typed: String, libraries: [StartLibrary], hosts: [HostSource], expanded: Bool,
                      expandedHosts: Set<String> = []) -> StartPageContent {
    content(typed, libraries: libraries, hosts: hosts, expanded: expanded, expandedHosts: expandedHosts,
            kinds: BuiltInKinds.catalog)
  }
}
