import RemoteHostContracts
import SwiftData
import XCTest
@testable import ReaderKit

@MainActor
final class FolderBrowsingTests: XCTestCase {
  private func defaults() -> UserDefaults {
    let suite = "ReaderFolderBrowsing.\(UUID())", defaults = UserDefaults(suiteName: suite)!
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    return defaults
  }

  func testLocalFolderWithoutMediaShowsEveryRegularFile() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderFolderBrowsing-\(UUID())")
    let folder = root.appendingPathComponent("Notes")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let names = ["notes.txt", "data.json", "script.py", "bundle.zip"]
    for name in names { try Data("fixture".utf8).write(to: folder.appendingPathComponent(name)) }
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let store = LibraryStore(defaults: defaults(), previews: ReaderComposition().startingWith(subfolders: false))
    await store.start(modelContext: model.mainContext)
    await store.openRoot(root)
    store.selectFolder("Notes")
    for _ in 0..<200 where store.localFolders?.results["Notes"] == nil {
      try await Task.sleep(for: .milliseconds(5))
    }
    XCTAssertEqual(Set(store.files(in: "Notes").map(\.name)), Set(names))
    XCTAssertEqual(Set(store.visiblePhotos.map(\.name)), Set(names))
    XCTAssertNotNil(store.selectedPhoto)
    XCTAssertEqual(store.viewMode, .inspect, "Choosing a folder keeps the mode the reader is in")
    XCTAssertTrue(store.folderIsSelected)
    store.setFileTypeFilter(.documents)
    XCTAssertEqual(Set(store.visiblePhotos.map(\.name)), ["notes.txt", "data.json", "script.py"])
    store.setFileTypeFilter(.images)
    XCTAssertTrue(store.visiblePhotos.isEmpty)
    XCTAssertEqual(store.folderFileCount, 4)
    XCTAssertTrue(store.hasFileFilters)
    let notes = try XCTUnwrap(store.files(in: "Notes").first { $0.name == "notes.txt" })
    store.selectFile(notes)
    XCTAssertEqual(store.visiblePhotos.count, 4, "An explicit sidebar selection must reveal a file hidden by a type filter")
    XCTAssertEqual(store.selectedPhoto?.name, "notes.txt")
    store.clearFileFilters()
    XCTAssertEqual(store.visiblePhotos.count, 4)
    XCTAssertNil(store.errorMessage)
    await store.shutdown()
  }

  func testRemoteFolderWithoutMediaUsesCompleteWireListing() async throws {
    let source = HostSource(id: String(repeating: "b", count: 64), name: "Folder fixture")
    let names = ["notes.txt", "data.json", "script.py", "bundle.zip"]
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderRemoteBrowsing-\(UUID())")
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    let client = RelayRemoteClient(kinds: BuiltInKinds.catalog, host: RemoteHost.doubles(browsing: BrowsingDouble(list: { _, path, _, _ in
      guard path == "/notes" else { throw HostError("Unexpected listing: \(path)") }
      return HostListing(id: UUID(), entries: names.map { HostEntry(name: $0, path: "/notes/" + $0,
        directory: false, size: 7, modified: "0", fingerprint: $0) })
    })), cacheRoot: root)
    let store = makeRemoteStore(defaults: defaults(), remoteFolderLoader: { source, path in
      try await client.list(source: source, path: path)
    })
    await store.openRemote(source, path: "/notes")
    XCTAssertEqual(Set(store.files(in: "/notes").map(\.name)), Set(names))
    XCTAssertEqual(Set(store.visiblePhotos.map(\.name)), Set(names))
    XCTAssertNotNil(store.selectedPhoto)
    store.setViewMode(.contactSheet)
    store.selectFolder("/notes")
    for _ in 0..<200 where store.scans.isScanning || !store.folderIsSelected {
      try await Task.sleep(for: .milliseconds(5))
    }
    XCTAssertEqual(store.viewMode, .contactSheet, "Choosing a folder keeps the mode the reader is in")
    XCTAssertTrue(store.folderIsSelected)
    store.setFileTypeFilter(.other)
    XCTAssertEqual(store.visiblePhotos.map(\.name), ["bundle.zip"])
    XCTAssertFalse(store.mutations.canDelete)
    XCTAssertFalse(store.mutations.canArchive)
    XCTAssertEqual(store.mutations.groupedActionHelp, "Archive and delete are available for images, videos, Markdown and HTML.")
    XCTAssertNil(store.remoteError)
    await store.shutdown()
    await client.shutdown()
  }

  func testTypeAndFavoriteFiltersCombineWithoutHidingUnfilteredFiles() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderMixedBrowsing-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    for name in ["a.jpg", "a.jpg.json", "b.png", "notes.txt", "bundle.zip"] {
      try Data("fixture".utf8).write(to: root.appendingPathComponent(name))
    }
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let store = LibraryStore(defaults: defaults(), previews: ReaderComposition().startingWith(subfolders: false))
    await store.start(modelContext: model.mainContext)
    await store.openRoot(root)
    XCTAssertEqual(store.visiblePhotos.count, 4, "A companion is folded into the file it describes")
    XCTAssertFalse(store.treeFiles(in: "").contains { $0.name == "a.jpg.json" })
    store.setShowsSidecarFiles(true)
    XCTAssertEqual(store.visiblePhotos.count, 5)
    XCTAssertTrue(store.treeFiles(in: "").contains { $0.name == "a.jpg.json" })
    let companion = try XCTUnwrap(store.visiblePhotos.first { $0.name == "a.jpg.json" })
    XCTAssertNotNil(companion.companionOwnerID)
    store.select(companion)
    XCTAssertFalse(store.mutations.canDelete)
    XCTAssertFalse(store.mutations.canArchive)
    XCTAssertEqual(store.companionDescription(companion), "Companion of a.jpg")
    store.setViewMode(.contactSheet)
    let owner = try XCTUnwrap(store.visiblePhotos.first { $0.name == "a.jpg" })
    store.updateGridSelection([owner.id, companion.id], currentID: owner.id)
    XCTAssertEqual(store.selectedMemberCount, 2)
    XCTAssertEqual(store.selectedByteCount, 14)
    XCTAssertFalse(store.mutations.canDelete)
    XCTAssertFalse(store.transfers.canExport)
    store.mutations.deleteSelected()
    XCTAssertEqual(store.notice?.message, store.mutations.groupedActionHelp)
    store.setFileTypeFilter(.images)
    XCTAssertEqual(Set(store.visiblePhotos.map(\.name)), ["a.jpg", "b.png"])
    store.updateGridSelection([owner.id], currentID: owner.id)
    store.toggleFavorite()
    store.setFilter(.favorites)
    XCTAssertEqual(store.visiblePhotos.map(\.name), ["a.jpg"])
    store.setFileTypeFilter(.documents)
    XCTAssertTrue(store.visiblePhotos.isEmpty)
    store.selectFile(companion)
    XCTAssertTrue(store.visiblePhotos.contains { $0.id == companion.id }, "An explicit selection must clear a favorite filter that hides it")
    XCTAssertFalse(store.hasFileFilters && store.visiblePhotos.isEmpty)
    store.clearFileFilters()
    XCTAssertEqual(store.visiblePhotos.count, 5)
    XCTAssertFalse(store.hasFileFilters)
    await store.shutdown()
  }

  func testRemoteRecursiveScanCountsAndBoundsGeneralFiles() async throws {
    let source = HostSource(id: String(repeating: "c", count: 64), name: "Scan fixture")
    let tree = RemoteFolderIndex(source: source, path: "/notes", loader: { _, path in
      let files = (0..<3).map { number in
        PhotoItem(id: "\(path)/\(number).txt", rootID: UUID(), url: URL(fileURLWithPath: "/fixture/\(number).txt"),
          relativePath: "\(path)/\(number).txt", folderRelativePath: path, name: "\(number).txt", format: .text,
          fileSize: 7, createdAt: nil, modifiedAt: nil, fileIdentifier: nil)
      }
      let children = path == "/notes" ? [FolderNode(id: "/notes/child", name: "child", relativePath: "/notes/child", photoCount: 0, children: [])] : []
      return ScanResult(photos: [], rootFolder: FolderNode(id: path, name: path, relativePath: path, photoCount: 0, children: children), files: files)
    })
    var result: RemoteScanSnapshot?
    try await RemoteSubfolderScan.run(index: tree, path: "/notes") { result = $0 }
    XCTAssertEqual(result?.files.count, 6)
    XCTAssertEqual(result?.photos.count, 0)
    XCTAssertEqual(result?.folders, 2)
    try await RemoteSubfolderScan.run(index: tree, path: "/notes", maximumAssets: 4) { result = $0 }
    XCTAssertEqual(result?.files.count, 4)
    XCTAssertTrue(result?.issues.first?.contains("4 files") == true)
    await tree.shutdown()
  }

  func testMissingLocalFolderReportsErrorAndRetryRecovers() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderMissingFolder-\(UUID())")
    let child = root.appendingPathComponent("Child")
    try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    let model = try ModelContainer(for: LibraryRootRecord.self, FavoriteRecord.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let store = LibraryStore(defaults: defaults(), previews: ReaderComposition().startingWith(subfolders: false))
    await store.start(modelContext: model.mainContext)
    await store.openRoot(root)
    try FileManager.default.removeItem(at: child)
    store.selectFolder("Child")
    for _ in 0..<200 where store.folderReadError == nil { try await Task.sleep(for: .milliseconds(5)) }
    XCTAssertNotNil(store.folderReadError)
    XCTAssertFalse(store.isReadingFolder)
    try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
    try Data("recovered".utf8).write(to: child.appendingPathComponent("notes.txt"))
    store.retrySelectedFolder()
    for _ in 0..<200 where store.visiblePhotos.isEmpty || store.isReadingFolder { try await Task.sleep(for: .milliseconds(5)) }
    XCTAssertNil(store.folderReadError)
    XCTAssertEqual(store.visiblePhotos.map(\.name), ["notes.txt"])
    await store.shutdown()
  }

  func testFailedRemoteFolderReportsErrorAndRetryRecovers() async throws {
    let fixture = FailingFolderFixture()
    let store = makeRemoteStore(defaults: defaults(), remoteFolderLoader: { _, path in try await fixture.load(path) })
    await store.openRemote(HostSource(id: String(repeating: "d", count: 64), name: "Retry fixture"), path: "/notes")
    XCTAssertEqual(store.folderReadError, "Permission denied")
    XCTAssertFalse(store.isReadingFolder)
    await fixture.allow()
    store.retrySelectedFolder()
    for _ in 0..<200 where store.folderReadError != nil || store.isReadingFolder { try await Task.sleep(for: .milliseconds(5)) }
    XCTAssertNil(store.folderReadError)
    XCTAssertEqual(store.visiblePhotos.map(\.name), ["notes.txt"])
    await store.shutdown()
  }
}

private actor FailingFolderFixture {
  private var allowed = false
  func allow() { allowed = true }
  func load(_ path: String) throws -> ScanResult {
    guard allowed else { throw HostError("Permission denied") }
    let file = PhotoItem(id: path + "/notes.txt", rootID: UUID(), url: URL(fileURLWithPath: "/fixture/notes.txt"),
      relativePath: path + "/notes.txt", folderRelativePath: path, name: "notes.txt", format: .text,
      fileSize: 7, createdAt: nil, modifiedAt: nil, fileIdentifier: nil)
    return ScanResult(photos: [], rootFolder: FolderNode(id: path, name: "notes", relativePath: path, photoCount: 0, children: []), files: [file])
  }
}
