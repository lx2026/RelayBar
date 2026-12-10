import Combine
import Composition
import DocumentReview
import Foundation
import PreviewSupport
import ReaderCore
import SwiftUI
import XCTest
@testable import ReaderKit
@testable import ReaderViews

/// Each of today's features written against ReaderCore's contracts, compiled and checked against what the feature
/// answers now. Nothing here is mounted: the features stay where they are (Task 120, review of B1, contracts). Each
/// adapter reaches what it needs through the contract's own types, with no cast.
@MainActor
final class ContractAdapterTests: XCTestCase {
  typealias Golden = ViewerAnswersGoldenTests

  private func store() throws -> LibraryStore {
    let suite = "ContractAdapters.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    let preferences = FileManager.default.temporaryDirectory.appendingPathComponent("contracts-\(UUID()).json")
    addTeardownBlock {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: preferences)
    }
    return LibraryStore(defaults: defaults,
                        previews: ReaderComposition(preferencesURL: preferences).startingWith(subfolders: false))
  }

  // MARK: Search text sources

  /// The app's side of `SearchTextAccess`, as each app implements it once: a file is looked up in the listing it came
  /// from and read through the checks the features use today.
  final class ListingAccess: SearchTextAccess, @unchecked Sendable {
    let files: [String: PhotoItem]
    let hostBytes: [String: Data]
    init(_ files: [PhotoItem], hostBytes: [String: Data] = [:]) {
      self.files = Dictionary(uniqueKeysWithValues: files.flatMap { photo in
        [(photo.id, photo)] + photo.companions.map { ($0.relativePath, Self.item($0, of: photo)) }
      })
      self.hostBytes = hostBytes
    }
    static func item(_ file: AssetFile, of owner: PhotoItem) -> PhotoItem {
      PhotoItem(id: file.relativePath, rootID: owner.rootID, url: file.url, relativePath: file.relativePath,
                folderRelativePath: owner.folderRelativePath, name: file.url.lastPathComponent,
                format: .browsing(pathExtension: file.url.pathExtension), fileSize: file.size, createdAt: nil,
                modifiedAt: file.modifiedAt, fileIdentifier: file.identifier)
    }
    func photo(_ file: ViewerFile) throws -> PhotoItem {
      guard let photo = files[file.id] else { throw CocoaError(.fileNoSuchFile) }
      return photo
    }
    func bytes(of file: ViewerFile, limit: Int) async throws -> Data {
      let photo = try photo(file)
      try photo.mediaFile.validate()
      return try Data(contentsOf: photo.url, options: .mappedIfSafe).prefix(limit)
    }
    func text(of file: ViewerFile) async throws -> String? {
      try SidecarReader.searchableText(try photo(file).mediaFile)
    }
    func companionBytes(_ companion: ViewerFile, of file: SearchFile) async throws -> Data {
      guard let data = hostBytes[companion.name] else { throw CancellationError() }
      return data
    }
  }

  static func viewerFile(_ photo: PhotoItem, kind: String) -> ViewerFile {
    let place: ViewerFile.Place = photo.remote.map { .host(source: $0.source.id, path: $0.entry.path) }
      ?? .local(rootID: photo.rootID, root: photo.url.deletingLastPathComponent(), path: photo.relativePath)
    return ViewerFile(id: photo.id, name: photo.name, kind: FileKindID(rawValue: kind), place: place, size: photo.fileSize,
                      modified: photo.modifiedAt, stamp: photo.contentID)
  }

  static func searchFile(_ photo: PhotoItem, kind: String) -> SearchFile {
    SearchFile(file: viewerFile(photo, kind: kind), isArchived: photo.archiveID != nil,
               isCompanion: photo.companionOwnerID != nil,
               companions: photo.companions.map { companion in
                 let item = ListingAccess.item(companion, of: photo)
                 return viewerFile(item, kind: "file")
               },
               groupStamp: photo.metadataContentID)
  }

  func testDocumentTextAndPromptSearchAreSearchSources() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    func write(_ name: String, _ text: String) throws -> AssetFile {
      let url = folder.appendingPathComponent(name)
      try Data(text.utf8).write(to: url)
      return try AssetFile.snapshot(url, relativePath: name)
    }
    let note = try write("note.md", "# Hello\nsearchable words")
    let picture = try write("picture.jpg", "not really a picture")
    let sidecar = try write("picture.json", #"{"prompt":"a lighthouse at dusk"}"#)
    func item(_ file: AssetFile, companions: [AssetFile] = []) -> PhotoItem {
      PhotoItem(id: file.relativePath, rootID: UUID(), url: file.url, relativePath: file.relativePath, folderRelativePath: "",
                name: file.url.lastPathComponent, format: .browsing(pathExtension: file.url.pathExtension), fileSize: file.size,
                createdAt: nil, modifiedAt: file.modifiedAt, fileIdentifier: file.identifier, companions: companions)
    }
    let photos = [item(note), item(picture, companions: [sidecar])]
    let access = ListingAccess(photos)
    // The app's own sources, as its features give them under `ReaderKeys.SearchTextSources`, read through another
    // app's access: they reach files only through the contract.
    let composition = ReaderComposition(remoteSession: SessionDoubles())
    try await composition.start()
    let documents = try SearchSourceProbe(composition.runtime, "documents").source
    let prompts = try SearchSourceProbe(composition.runtime, "prompt-search").source
    let hostPrompts = try SearchSourceProbe(composition.runtime, realm: "remote", "prompt-search").source
    XCTAssertEqual(composition.runtime.contributions(ReaderKeys.SearchTextSources.self).all.map(\.id).sorted(),
                   ["documents"] + (mounts("pdf") ? ["pdf"] : []) + ["prompt-search"])
    XCTAssertEqual(composition.runtime.contributions(ReaderKeys.SearchTextSources.self, realm: "remote").all.map(\.id),
                   ["prompt-search"], "a host's place has only its own sources")
    for photo in photos {
      let kind = photo.format.isMedia ? (photo.format.isImage ? "image" : "video") : "markdown"
      let file = Self.searchFile(photo, kind: kind)
      XCTAssertEqual(documents.reads(file), photo.name == "note.md", photo.name)
      XCTAssertEqual(prompts.reads(file), photo.name == "picture.jpg", photo.name)
      if prompts.reads(file) { XCTAssertEqual(prompts.stamp(file), photo.metadataContentID) }
      if documents.reads(file) {
        let expected = try SidecarReader.searchableText(photo.mediaFile)
        let read = try await documents.read(file, access)
        XCTAssertEqual(read?.text, expected)
        let batch = try await documents.batch!(access)([file])
        XCTAssertEqual(batch.first??.text, expected)
      }
      if prompts.reads(file) {
        // What this Mac's prompt text has always been: each companion's searchable text, within the budget, read
        // straight from the files here and not through the contract.
        var remaining = PreviewLimits.companionCharacters
        var complete = true
        let today = CompanionText.read(photo.companions, remaining: &remaining) { companion in
          do { return try SidecarReader.searchableText(companion) } catch { complete = false; return nil }
        }.map(\.text).joined(separator: "\n")
        let read = try await prompts.read(file, access)
        XCTAssertEqual(read?.text, today)
        XCTAssertEqual(read?.isComplete, complete)
        XCTAssertTrue(read?.text.contains("lighthouse") == true)
      }
    }
    // On a host, a companion the host could not read makes the text incomplete, so it is not cached.
    var remote = Self.searchFile(photos[1], kind: "image")
    remote = SearchFile(file: ViewerFile(id: remote.file.id, name: remote.file.name, kind: "image",
                                         place: .host(source: "s", path: "/picture.jpg"), size: 1, modified: nil, stamp: "1"),
                        companions: remote.companions + remote.companions.map {
                          ViewerFile(id: $0.id + ".txt", name: $0.name + ".txt", kind: $0.kind, place: $0.place, size: $0.size,
                                     modified: nil, stamp: $0.stamp)
                        })
    let hostAccess = ListingAccess(photos, hostBytes: [remote.companions[0].name: Data("first".utf8)])
    let read = try await hostPrompts.read(remote, hostAccess)
    XCTAssertEqual(read, SearchTextResult(text: "first", isComplete: false))
    // An archived file is read by name only.
    let archived = SearchFile(file: remote.file, isArchived: true, companions: remote.companions)
    XCTAssertFalse(prompts.reads(archived))
    XCTAssertFalse(hostPrompts.reads(archived))
    await composition.stop()
  }

  // MARK: Page tools

  /// Comments as a page tool: its button in the top row carries the list in its own popover, and the comment being
  /// written is drawn over the page. Each view is handed the tool it was made with.
  final class CommentsTool: PageTool {
    let comments: DocumentComments
    let path: String
    init(comments: DocumentComments, path: String) { self.comments = comments; self.path = path }
    func attach(_ host: any PageToolHost) {}
    func detach() {}
    func receive(_ message: String, body: [String: Any]) {}
    var contextMenu: [ToolMenuItem] { [] }
    var toolbar: [ToolbarItemModel] { [] }
    var showsOverlay: Bool { comments.draft != nil }
    var leaveGuard: LeaveGuard? { nil }
    var editing: EditingFocus? { nil }
    var changes: AnyPublisher<Void, Never> { comments.objectWillChange.map { _ in }.eraseToAnyPublisher() }
  }

  final class Actions: FileActionHost {
    var targets: [ViewerFile] = []
    var shownFile: ViewerFile?
    var session: (any ViewerSession)?
    var isBusy = false
    func holds(_ condition: ActionCondition, at placement: FileActionPlacement) -> Bool { condition == .filesInView }
    var answers: [Bool] = []
    var asked: [ActionConfirmation] = []
    func confirm(_ question: ActionConfirmation) async -> Bool { asked.append(question); return answers.isEmpty ? false : answers.removeFirst() }
    func report(_ error: Error) {}
    func service<Service>(_ type: Service.Type) -> Service? { nil }
  }

  func testCommentsIsAPageToolWithItsOwnViews() throws {
    let store = try store()
    let comments = store.previews.comments
    let contribution = PageToolContribution(
      id: "comments", viewers: [.page, "pdf"],
      make: { _ in CommentsTool(comments: comments, path: "note.md") },
      views: PageToolViews(overlay: { AnyView(CommentEditor(comments: $0.comments)) },
                           toolbar: { AnyView(CommentsButton(comments: $0.comments, documentPath: $0.path)) }))
    let made = contribution.make(PageToolContext(actions: Actions(), report: { _ in }))
    XCTAssertNotNil(made.toolbar?())
    XCTAssertNotNil(made.overlay?())
    XCTAssertNil(made.sheet)
    XCTAssertFalse(made.tool.showsOverlay)
  }

  // MARK: File actions

  /// A viewer's own session, as a plugin's action reaches it: through the plugin's typed list of its sessions.
  final class SampleSession: ViewerSession {
    var viewer: ViewerID { "sample" }
    var changes: AnyPublisher<Void, Never> { Empty().eraseToAnyPublisher() }
    var rotated = 0
  }

  /// A service a plugin's feature needs, reached by its declared type.
  final class SidecarSetting { var shows = false }

  func testFileActionsConfirmCheckAndReachTypedServices() async throws {
    let setting = SidecarSetting()
    // Show Sidecar Files: a checked menu item over a service the feature declared.
    let toggle = FileActionContribution(id: "show-sidecars", placements: [.listMenu(order: 1, separatorBefore: false)],
                                        title: { _ in "Show Sidecar Files" }, isChecked: { _ in setting.shows },
                                        perform: { _ in setting.shows.toggle() })
    // Remove a saved host: asked first.
    var removed = 0
    let removal = FileActionContribution(
      id: "remove-host", placements: [.rowMenu(order: 1, separatorBefore: false)], role: .destructive, title: { _ in "Remove" },
      confirmation: { _ in ActionConfirmation(title: "Remove this saved host?", confirm: "Remove", isDestructive: true) },
      perform: { _ in removed += 1 })
    // Export with a replacement asked part way, once the action knows what it would replace.
    var exported = 0
    let export = FileActionContribution(id: "export", placements: [.viewerMenu(order: 1, separatorBefore: false)],
                                        title: { _ in "Export…" }, perform: { context in
      guard await context.confirm(ActionConfirmation(title: "Replace exported files?", confirm: "Replace")) else { return }
      exported += 1
    })
    // Rotate: reaches the sample viewer's own session, typed, through the plugin's list of its sessions.
    let sessions = ViewerSessions<SampleSession>()
    let rotate = FileActionContribution(id: "rotate", placements: [.key(.viewer)], keys: [ActionKey("r", at: .viewer)],
                                        title: { _ in "Rotate" }, isEnabled: { sessions.shown(in: $0.host) != nil },
                                        perform: { context in sessions.shown(in: context.host)?.rotated += 90 })
    let host = Actions()
    let session = SampleSession()
    let runtime = FeatureRuntime()
    try runtime.set([FeatureNode("sample-viewer") { SampleViewerFeature(sessions: sessions, session: session) }])
    await runtime.settled()
    host.session = session

    func context(_ action: FileActionContribution) -> FileActionContext {
      FileActionContext(scope: .shown, placement: action.placements[0], host: host)
    }
    XCTAssertEqual(toggle.isChecked?(context(toggle)), false)
    try await toggle.run(context(toggle))
    XCTAssertEqual(toggle.isChecked?(context(toggle)), true)
    host.answers = [false]
    try await removal.run(context(removal))
    XCTAssertEqual(removed, 0)
    host.answers = [true]
    try await removal.run(context(removal))
    XCTAssertEqual(removed, 1)
    host.answers = [true]
    try await export.run(context(export))
    XCTAssertEqual(exported, 1)
    XCTAssertEqual(host.asked.map(\.title), ["Remove this saved host?", "Remove this saved host?", "Replace exported files?"])
    XCTAssertTrue(rotate.isEnabled(context(rotate)))
    try await rotate.run(context(rotate))
    XCTAssertEqual(session.rotated, 90)
    try runtime.set([])
    await runtime.settled()
    XCTAssertFalse(rotate.isEnabled(context(rotate)), "the session leaves the list when the feature that made it unloads")
    _ = await runtime.shutdown()
  }

  /// The sample viewer's feature: each session it makes joins its plugin's list for as long as the feature runs.
  private struct SampleViewerFeature: Feature {
    @Constant var sessions: ViewerSessions<SampleSession>
    @Constant var session: SampleSession
    func run(_ context: FeatureContext) async throws { try sessions.add(session, in: context) }
    static func == (a: Self, b: Self) -> Bool { a.session === b.session }
  }
}
