import RemoteHostContracts
import ReaderCore
import XCTest
@testable import ReaderKit

/// Both folder trees answer one protocol, so a caller asks the open library's index what its place offers rather than
/// whether the library is remote.
@MainActor
final class FolderIndexTests: XCTestCase {
  private nonisolated static let source = HostSource(id: String(repeating: "f", count: 64), name: "Index host")

  private actor Calls {
    var paths: [String] = []
    func add(_ path: String) { paths.append(path) }
  }

  private nonisolated static func result(_ folder: String, files: [String]) -> ScanResult {
    let rootID = RelayRemoteClient.rootID(source.id)
    let items = files.map { name in
      PhotoItem(id: folder + "/" + name, rootID: rootID, url: URL(fileURLWithPath: "/fixture/" + name),
                relativePath: folder + "/" + name, folderRelativePath: folder, name: name, format: .markdown, fileSize: 7,
                createdAt: nil, modifiedAt: nil, fileIdentifier: nil)
    }
    return ScanResult(photos: items, rootFolder: FolderNode(id: folder, name: (folder as NSString).lastPathComponent,
                                                            relativePath: folder, photoCount: items.count,
                                                            children: folder == "/r" ? [FolderNode(id: "/r/bad", name: "bad", relativePath: "/r/bad", photoCount: 0, children: [])] : []),
                      files: items)
  }

  func testAFolderOnThisMacIsGivenTheTrashAndTheWholeLibraryWalk() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("folder-index-\(UUID())")
    try FileManager.default.createDirectory(at: root.appendingPathComponent("sub"), withIntermediateDirectories: true)
    try Data("# a".utf8).write(to: root.appendingPathComponent("a.md"))
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    let id = UUID()
    let index: any FolderIndex = LocalFolderIndex(root: root, rootID: id, kinds: BuiltInKinds.catalog)
    defer { index.stop() }
    XCTAssertEqual(index.place, .local(rootID: id, root: root))
    XCTAssertTrue(index.place.isOnThisMac)
    XCTAssertNil(index.place.source)
    XCTAssertNil(index.services.removal, "an index hands out nothing until its window gives it services")
    XCTAssertNil(index.services.libraryWalk)
    let previews = ReaderComposition.fixture()
    let services = previews.services(forLibraryAt: root, rootID: id)
    XCTAssertEqual(services.removal?.title, "Move to Trash")
    XCTAssertEqual(services.removal?.isFinal, false)
    XCTAssertNotNil(services.archiving)
    XCTAssertNotNil(services.libraryWalk)
    XCTAssertNil(services.folderWalk)
    XCTAssertNil(services.copying, "nothing is copied across to a folder on this Mac")
    XCTAssertEqual(services.exporting?.showsTransfer, false)
    XCTAssertEqual(services.reading?.readsAcrossConnection, false)
    XCTAssertNil(services.reading?.names)
    XCTAssertEqual(index.rootFolder, "")
    XCTAssertNil(index.cachedFiles(at: ""), "nothing is held before the folder is listed")
    try await index.list("", force: false)
    XCTAssertEqual(index.cachedFiles(at: "")?.map(\.name), ["a.md"])
    XCTAssertNil(index.reviewLibrary)
    XCTAssertEqual(index.expandedFolders, [""])
    var told = 0
    let watch = index.changes.sink { told += 1 }
    defer { watch.cancel() }
    index.setExpanded("sub", true)
    XCTAssertTrue(index.expandedFolders.contains("sub"))
    index.setExpanded("sub", true)
    XCTAssertTrue(index.expandedFolders.contains("sub"), "asking for what holds changes nothing")
    index.setExpanded("sub", false)
    XCTAssertFalse(index.expandedFolders.contains("sub"))
    XCTAssertGreaterThan(told, 0)
  }

  func testAFolderOnAHostIsGivenAFinalDeleteCopiesAndAWalkBelowAFolder() async throws {
    let calls = Calls()
    let index: any FolderIndex = RemoteFolderIndex(source: Self.source, path: "/r") { _, path in
      await calls.add(path)
      if path == "/r/bad" { throw HostError("Fixture listing refused.") }
      return Self.result(path, files: ["x.md"])
    }
    defer { index.stop() }
    XCTAssertEqual(index.place, .host(Self.source, rootPath: "/r"))
    XCTAssertFalse(index.place.isOnThisMac)
    XCTAssertEqual(index.place.source, Self.source)
    XCTAssertNil(index.services.removal, "an index hands out nothing until its window gives it services")
    let services = ReaderComposition.fixture().services(forHost: index as! RemoteFolderIndex)
    XCTAssertEqual(services.removal?.title, "Delete")
    XCTAssertEqual(services.removal?.isFinal, true)
    XCTAssertNotNil(services.copying)
    XCTAssertNotNil(services.folderWalk)
    XCTAssertNil(services.libraryWalk)
    XCTAssertEqual(services.exporting?.showsTransfer, true)
    XCTAssertEqual(services.reading?.readsAcrossConnection, true)
    XCTAssertEqual(index.rootFolder, "/r")
    try await index.list("/r", force: false)
    try await index.list("/r", force: false)
    var listed = await calls.paths
    XCTAssertEqual(listed, ["/r"], "a folder listed a moment ago is shown from what was listed")
    try await index.list("/r", force: true)
    listed = await calls.paths
    XCTAssertEqual(listed, ["/r", "/r"], "forced, it is listed again")
    XCTAssertEqual(index.cachedFiles(at: "/r")?.map(\.name), ["x.md"])
    do { try await index.list("/r/bad", force: false); XCTFail("the listing was refused") } catch {}
    XCTAssertEqual(index.error(at: "/r/bad"), "Fixture listing refused.")
    XCTAssertNil(index.error(at: "/r"))
    index.setExpanded("/r/sub", true)
    XCTAssertTrue(index.expandedFolders.contains("/r/sub"))
  }

  func testTheStoreHandsOutTheOpenLibrarysIndex() async throws {
    let store = makeRemoteStore(defaults: UserDefaults(suiteName: "FolderIndex.\(UUID())")!,
                                remoteFolderLoader: { _, path in Self.result(path, files: ["x.md"]) })
    addTeardownBlock { await store.shutdown() }
    XCTAssertNil(store.folderIndex)
    await store.openRemote(Self.source, path: "/r")
    XCTAssertTrue(store.folderIndex === store.remoteFolders)
    XCTAssertEqual(store.folderIndex?.place, .host(Self.source, rootPath: "/r"))
  }
}
