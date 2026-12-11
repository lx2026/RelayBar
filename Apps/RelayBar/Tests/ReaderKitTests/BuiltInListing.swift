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
  /// Test-only recursive local scan built on `FileScanner.directory` and `ArchiveService.load`.
  static func scan(rootURL: URL, rootID: UUID, kinds: KindCatalog = BuiltInKinds.catalog) throws -> ScanResult {
    let root = rootURL.resolvingSymlinksInPath().standardizedFileURL
    var queue = [""], cursor = 0, photos: [PhotoItem] = [], files: [PhotoItem] = []
    var childrenByPath: [String: [FolderNode]] = [:], ownCounts: [String: Int] = [:], warnings: [String] = []
    while cursor < queue.count {
      let path = queue[cursor]; cursor += 1
      let listing = try directory(rootURL: root, rootID: rootID, path: path, kinds: kinds)
      photos.append(contentsOf: listing.photos)
      files.append(contentsOf: listing.files)
      childrenByPath[path] = listing.rootFolder.children
      ownCounts[path] = listing.photos.count
      for child in listing.rootFolder.children {
        guard !child.name.hasPrefix(".") else { continue }
        let url = root.appendingPathComponent(child.relativePath, isDirectory: true)
        if (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) == true { continue }
        queue.append(child.relativePath)
      }
    }
    let archiveURL = root.appendingPathComponent("Archive")
    let archive = ArchiveService.isManaged(archiveURL) ? ArchiveService.load(root: root, rootID: rootID, kinds: kinds) : (photos: [], warnings: [])
    warnings = archive.warnings
    let recovery = Set(archive.photos.flatMap(\.exportMembers).map(\.url))
    if !recovery.isEmpty {
      photos.removeAll { recovery.contains($0.url) }
      files.removeAll { recovery.contains($0.url) }
      ownCounts = Dictionary(grouping: photos, by: \.folderRelativePath).mapValues(\.count)
    }
    photos.sort { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
    files.sort(by: newestFirst)
    func node(at path: String, name: String) -> FolderNode {
      let children = (childrenByPath[path] ?? []).map { node(at: $0.relativePath, name: $0.name) }
      let count = (ownCounts[path] ?? 0) + children.reduce(0) { $0 + $1.photoCount }
      return FolderNode(id: path.isEmpty ? "root" : path, name: name, relativePath: path, photoCount: count, children: children)
    }
    return ScanResult(photos: photos + archive.photos, rootFolder: node(at: "", name: root.lastPathComponent),
                      warnings: warnings, files: files + archive.photos)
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
