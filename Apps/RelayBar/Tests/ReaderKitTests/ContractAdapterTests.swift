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
    let hostText: [String: [String?]]
    init(_ files: [PhotoItem], hostText: [String: [String?]] = [:]) {
      self.files = Dictionary(uniqueKeysWithValues: files.flatMap { photo in
        [(photo.id, photo)] + photo.companions.map { ($0.relativePath, Self.item($0, of: photo)) }
      })
      self.hostText = hostText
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
    func hostCompanionText(of file: SearchFile) async -> [String?] { hostText[file.id] ?? [] }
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

  /// Document text: Markdown and plain text on this Mac, up to 2 MiB, never in an archive or a companion.
  static let documents = SearchTextSourceContribution(
    id: "documents", order: 0, places: [.local],
    reads: { file in
      !file.file.isOnHost && !file.isArchived && !file.isCompanion && file.file.size <= ReaderDocumentTextFeature.maximumBytes
        && ReaderDocumentTextFeature.extensions.contains((file.file.name as NSString).pathExtension.lowercased())
    },
    read: { file, access in try await access.text(of: file.file).map { SearchTextResult(text: $0) } },
    batch: { access in
      { files in
        var results: [SearchTextResult?] = []
        for file in files { results.append(try? await access.text(of: file.file).map { SearchTextResult(text: $0) } ?? SearchTextResult(text: "")) }
        return results
      }
    })

  /// Prompt Search: an image's or a video's companions, and a PNG's own text chunks, within the companion budgets;
  /// on a host, the companion text the host gives. A companion that could not be read makes the text incomplete.
  static func promptSearch(isMedia: @escaping @Sendable (FileKindID) -> Bool) -> SearchTextSourceContribution {
    SearchTextSourceContribution(
      id: "prompt-search", order: 2, places: [.local, .host],
      reads: { file in
        isMedia(file.file.kind) && !file.isArchived
          && (!file.companions.isEmpty || (file.file.name as NSString).pathExtension.lowercased() == "png")
      },
      stamp: { $0.groupStamp },
      read: { file, access in
        if file.file.isOnHost {
          let texts = await access.hostCompanionText(of: file)
          let complete = !Task.isCancelled && !texts.contains(where: { $0 == nil })
          return SearchTextResult(text: texts.compactMap { $0 }.joined(separator: "\n"), isComplete: complete)
        }
        var remaining = PreviewLimits.companionCharacters
        var parts: [String] = []
        var complete = true
        for companion in file.companions.prefix(PreviewLimits.companions) {
          guard remaining > 0 else { break }
          do {
            guard let whole = try await access.text(of: companion) else { continue }
            parts.append(PreviewLimits.companionText(whole, remaining: &remaining))
          } catch { complete = false }
        }
        if (file.file.name as NSString).pathExtension.lowercased() == "png", remaining > 0 {
          do {
            let data = try await access.bytes(of: file.file, limit: Int(file.file.size))
            parts.append(String(PNGTextReader.read(data: data).values.joined(separator: "\n").prefix(remaining)))
          } catch { complete = false }
        }
        return SearchTextResult(text: parts.joined(separator: "\n"), isComplete: complete)
      })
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
    let prompts = Self.promptSearch(isMedia: { ["image", "video"].contains($0.rawValue) })
    for photo in photos {
      let kind = photo.format.isMedia ? (photo.format.isImage ? "image" : "video") : "markdown"
      let file = Self.searchFile(photo, kind: kind)
      XCTAssertEqual(Self.documents.reads(file), ReaderDocumentTextFeature.reads(photo), photo.name)
      XCTAssertEqual(prompts.reads(file), ReaderPromptSearchFeature.reads(photo), photo.name)
      XCTAssertEqual(prompts.stamp(file), ReaderPromptSearchFeature.reads(photo) ? photo.metadataContentID : prompts.stamp(file))
      if Self.documents.reads(file) {
        let today = try ReaderDocumentTextFeature.text(photo)
        let read = try await Self.documents.read(file, access)
        XCTAssertEqual(read?.text, today?.text)
        let batch = try await Self.documents.batch!(access)([file])
        XCTAssertEqual(batch.first??.text, today?.text)
      }
      if prompts.reads(file) {
        let today = ReaderPromptSearchFeature.localText(of: photo)
        let read = try await prompts.read(file, access)
        XCTAssertEqual(read?.text, today.text)
        XCTAssertEqual(read?.isComplete, today.isComplete)
        XCTAssertTrue(read?.text.contains("lighthouse") == true)
      }
    }
    // On a host, a companion the host could not read makes the text incomplete, so it is not cached.
    var remote = Self.searchFile(photos[1], kind: "image")
    remote = SearchFile(file: ViewerFile(id: remote.file.id, name: remote.file.name, kind: "image",
                                         place: .host(source: "s", path: "/picture.jpg"), size: 1, modified: nil, stamp: "1"),
                        companions: remote.companions)
    let hostAccess = ListingAccess(photos, hostText: [remote.id: ["first", nil]])
    let read = try await prompts.read(remote, hostAccess)
    XCTAssertEqual(read, SearchTextResult(text: "first", isComplete: false))
    // An archived file is read by name only.
    let archived = SearchFile(file: remote.file, isArchived: true, companions: remote.companions)
    XCTAssertFalse(prompts.reads(archived))
  }

  // MARK: Details sections

  /// The Generation section as the rail draws it today: from the sidecar's JSON, or from the picture's own data, each
  /// titled after the other when both are present, with its prompts in boxes and a Copy button.
  static let generation = DetailsSectionContribution(id: "generation", order: 0, applies: { ["image", "video"].contains($0.kind.rawValue) }) { input in
    let metadata = await input.metadata()
    let sidecar = SidecarSummary(text: metadata.sidecarText)
    let embedded = metadata.prompt != nil || metadata.negativePrompt != nil || !metadata.generation.isEmpty
    func content(_ title: String, prompt: String?, negative: String?, rows: [DetailsRow]) -> DetailsContent {
      var blocks: [DetailsBlock] = []
      if let prompt, !prompt.isEmpty { blocks.append(.text(label: ImageDetails.promptLabel, value: prompt)) }
      if let negative, !negative.isEmpty { blocks.append(.text(label: ImageDetails.negativeLabel, value: negative)) }
      blocks.append(.rows(rows))
      var copy: [String] = []
      if let prompt { copy.append("Prompt: \(prompt)") }
      if let negative { copy.append("Negative prompt: \(negative)") }
      copy += rows.map { "\($0.label): \($0.value)" }
      return DetailsContent(title: title, blocks: blocks, copyText: copy.joined(separator: "\n"))
    }
    if metadata.sidecarText != nil, sidecar.hasGeneration {
      return content(embedded ? "Generation · JSON" : "Generation", prompt: sidecar.prompt, negative: sidecar.negativePrompt,
                     rows: sidecar.rows.map { DetailsRow(label: $0.label, value: $0.value) })
    }
    if embedded {
      return content("Generation", prompt: metadata.prompt, negative: metadata.negativePrompt, rows: metadata.generation)
    }
    return nil
  }

  /// The Sidecar section: each companion file with its chip, opened by choosing it.
  static let sidecars = DetailsSectionContribution(id: "sidecars", order: 2, applies: { _ in true }) { input in
    input.companions.isEmpty ? nil : DetailsContent(title: "Sidecar", blocks: [.files(input.companions)])
  }

  struct NoAccess: ViewerFileAccess {
    func read(_ file: ViewerFile, limit: Int, keepsOfflineAtMost: Int?, progress: (@Sendable (Int64) -> Void)?) async throws -> Data { Data() }
    func localFile(_ file: ViewerFile, limit: Int, progress: (@Sendable (Int64) -> Void)?) async throws -> URL { URL(fileURLWithPath: "/") }
    func stat(_ file: ViewerFile) async throws -> ViewerFile { file }
  }

  func testGenerationAndSidecarAreDetailsSections() async throws {
    let picture = Golden.photo("png", place: .local)
    let file = Self.viewerFile(picture, kind: "image")
    let json = #"{"prompt":"a lighthouse","negative_prompt":"fog","steps":30}"#
    let summary = SidecarSummary(text: json)
    let input = DetailsInput(file: file, access: NoAccess()) {
      FileMetadata(prompt: "embedded prompt", generation: [DetailsRow(label: "Model", value: "m")], sidecarText: json)
    }
    let shown = await Self.generation.content(input)
    XCTAssertEqual(shown?.title, "Generation · JSON")
    XCTAssertEqual(shown?.blocks.first, .text(label: ImageDetails.promptLabel, value: summary.prompt ?? ""))
    XCTAssertEqual(shown?.blocks.last, .rows(summary.rows.map { DetailsRow(label: $0.label, value: $0.value) }))
    XCTAssertTrue(shown?.copyText?.hasPrefix("Prompt: a lighthouse") == true)
    let embeddedOnly = DetailsInput(file: file, access: NoAccess()) { FileMetadata(prompt: "embedded prompt") }
    let embedded = await Self.generation.content(embeddedOnly)
    XCTAssertEqual(embedded?.title, "Generation")
    XCTAssertEqual(embedded?.blocks.first, .text(label: ImageDetails.promptLabel, value: "embedded prompt"))
    let none = DetailsInput(file: file, access: NoAccess()) { FileMetadata() }
    let nothing = await Self.generation.content(none)
    XCTAssertNil(nothing)

    let companion = Golden.photo("json", place: .local)
    let link = DetailsFileLink(file: Self.viewerFile(companion, kind: "file"), chip: companion.kindChip)
    let rail = await Self.sidecars.content(DetailsInput(file: file, companions: [link], access: NoAccess()) { FileMetadata() })
    XCTAssertEqual(rail, DetailsContent(title: "Sidecar", blocks: [.files([link])]))
    XCTAssertEqual(link.chip, "JSON")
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
    var coversLibrary = false
    var answers: [Bool] = []
    var asked: [ActionConfirmation] = []
    func confirm(_ question: ActionConfirmation) async -> Bool { asked.append(question); return answers.isEmpty ? false : answers.removeFirst() }
    func report(_ error: Error) {}
  }

  func testCommentsIsAPageToolWithItsOwnViews() throws {
    let store = try store()
    let comments = store.previews.comments
    let contribution = PageToolContribution(
      id: "comments", viewers: [.page, .pdf],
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
    var phase: ViewerPhase = .waiting
    var changes: AnyPublisher<Void, Never> { Empty().eraseToAnyPublisher() }
    var find: (any FindableViewer)? { nil }
    var outline: (any OutlineModel)? { nil }
    var sourceToggle: (any SourceToggle)? { nil }
    var history: (any PageHistory)? { nil }
    var pageHost: (any PageToolHost)? { nil }
    var contentSize: CGSize? { nil }
    var rotated = 0
    func show(_ file: ViewerFile, token: ViewerToken) async {}
    func reload(_ reason: ReloadReason) async {}
    func leave() {}
    func heldPicture() async -> HeldPicture? { nil }
    func close() async {}
  }

  /// A service a plugin's feature needs, reached by its declared type.
  final class SidecarSetting { var shows = false }

  func testFileActionsConfirmCheckAndReachTypedServices() async throws {
    let setting = SidecarSetting()
    // Show Sidecar Files: a checked menu item over a service the feature declared.
    let toggle = FileActionContribution(id: "show-sidecars", placements: [.libraryMenu(order: 1, separatorBefore: false)],
                                        title: { _ in "Show Sidecar Files" }, isChecked: { _ in setting.shows },
                                        perform: { _ in setting.shows.toggle() })
    // Remove a saved host: asked first.
    var removed = 0
    let removal = FileActionContribution(
      id: "remove-host", placements: [.mobileFileMenu(order: 1)], role: .destructive, title: { _ in "Remove" },
      confirmation: { _ in ActionConfirmation(title: "Remove this saved host?", confirm: "Remove", isDestructive: true) },
      perform: { _ in removed += 1 })
    // Export with a replacement asked part way, once the action knows what it would replace.
    var exported = 0
    let export = FileActionContribution(id: "export", placements: [.more(order: 1)], title: { _ in "Export…" }) { context in
      guard await context.confirm(ActionConfirmation(title: "Replace exported files?", confirm: "Replace")) else { return }
      exported += 1
    }
    // Rotate: reaches the sample viewer's own session, typed, through the plugin's list of its sessions.
    let sessions = ViewerSessions<SampleSession>()
    let rotate = FileActionContribution(id: "rotate", placements: [.viewerKey], viewerKeys: [KeyShortcut(key: "r")],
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

  // MARK: Check probe

  /// The interface check's PDF row written as a plugin's row: show the PDF, open the find bar, type the word and read
  /// the count.
  static let pdfRow = ReaderCheckContribution(id: "pdf", fixture: { _ in }) { probe in
    let name = "a PDF shows its pages and find counts in it"
    guard await probe.show(fileNamed: "check.pdf") else { return ReaderCheckResult(name: name, passed: false, detail: "check.pdf is not listed") }
    let find = probe.find
    find.open()
    find.setQuery("relay")
    let counted = await probe.wait(seconds: 10) { find.count == 2 }
    defer { find.close(); probe.restoreSelection() }
    return ReaderCheckResult(name: name, passed: counted,
                             detail: counted ? "the find bar shows \(find.status)" : "count: \(find.count.map(String.init) ?? "none")")
  }

  final class Probe: ReaderCheckProbe {
    let finder: DocumentFind
    var restored = false
    init(_ finder: DocumentFind) { self.finder = finder }
    func show(fileNamed name: String) async -> Bool { name == "check.pdf" }
    var find: any CheckFindProbe { finder }
    func wait(seconds: Double, until: @MainActor () -> Bool) async -> Bool { until() }
    func restoreSelection() { restored = true }
  }

  func testThePDFCheckRowDrivesTheMacFindBar() async throws {
    let store = try store()
    let probe = Probe(store.documentRenderer.find)
    let result = await Self.pdfRow.row(probe)
    XCTAssertFalse(result.passed, "nothing is on show, so the bar counts nothing")
    XCTAssertEqual(result.detail, "count: none")
    XCTAssertFalse(store.documentRenderer.find.isOpen)
    XCTAssertTrue(probe.restored)
  }
}

/// The Mac's find bar is the check's find probe as it stands.
extension DocumentFind: CheckFindProbe {}
