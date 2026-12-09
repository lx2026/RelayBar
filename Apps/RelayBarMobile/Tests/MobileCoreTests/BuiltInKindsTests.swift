import Composition
import Foundation
import PreviewSupport
import ReaderCore
import Testing

@testable import MobileCore
@testable import MobileUI

/// The mobile reader's built-in kinds and viewers, declared as extensions declare them (Task 120, item 5): each
/// declaration agrees with what the reader does today, every format name reads as its kind, and a kind a plugin
/// declares only in this test target is seen by the catalog.
private let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")

private func document(_ format: Format) -> ReadDocument {
  ReadDocument(
    path: "/golden/sample." + (format.descriptor.extensions.sorted().first ?? "x"), format: format,
    file: CachedFile(stamp: FileStamp(size: 0, directory: false), data: Data(), date: Date(timeIntervalSince1970: 0)),
    title: "sample")
}

@Test @MainActor func eachViewerDeclaresWhatTheReaderDoes() {
  for format in Format.allCases {
    let doc = document(format), viewer = BuiltInKinds.viewer(for: format.kind)
    let capabilities = viewer.capabilities(format.kind)
    #expect(viewer.id.rawValue == format.viewer.rawValue, "\(format)")
    #expect(capabilities.contains(.find) == ReaderScreen.findsText(doc), "\(format)")
    #expect(capabilities.contains(.comments) == ReaderScreen.takesComments(doc), "\(format)")
    #expect((viewer.readiness == .whenOpened) == ReaderScreen.readyWhenOpened(doc), "\(format)")
    #expect((viewer.heldDrawing == .faint) == HostWorkspace.drawsWhileHeld(.document(doc.path)), "\(format)")
    #expect(viewer.remote.keepsOfflineAtMost == format.offlineLimit, "\(format)")
    // A video is fetched for the player, when it plays and when it is shared; every other file is read whole into
    // the document cache, which keys it by its path and reads it again when its size or date differ.
    #expect((viewer.remote.fetch == .playerFile) == Reader.readsForPlayer(format.rawValue), "\(format)")
    #expect((viewer.remote.fetch == .playerFile) == (ReaderScreen.sharedFile(doc) == .playerFile), "\(format)")
    #expect(viewer.remote.cacheVersion == .content, "\(format)")
    #expect((viewer.presentation == .stage) == (ReaderScreen.barControl(doc) == .pin || format == .video), "\(format)")
    #expect((viewer.id == .image) == PromptSearchFeature.recordsPrompt(doc), "\(format)")
    #expect((viewer.id == .image) == MobileGallery.showsPicture(doc), "\(format)")
  }
}

/// A folder's grid card is the tile picture each kind declares, with More Image Formats on and off.
@Test @MainActor func eachKindDeclaresItsFolderTile() {
  let extensions = PreviewFileTypes.markdown.union(PreviewFileTypes.html).union(PreviewFileTypes.json)
    .union(PreviewFileTypes.notebook).union(PreviewFileTypes.table).union(PreviewFileTypes.text)
    .union(PreviewFileTypes.video).union(PreviewFileTypes.pdf).union(PreviewFileTypes.images(extended: true))
    .union(["", "xyz", "out", "JPG", "PDF"])
  for ext in extensions {
    let name = ext.isEmpty ? "sample" : "sample.\(ext)"
    for extended in [true, false] {
      let kind = BuiltInKinds.catalog.kind(forExtension: ext, extendedImages: extended)
      let declared = BuiltInKinds.viewer(for: kind).tiles(kind).remote
      let live: TilePolicy.Picture = switch FolderTile(name, extended: extended) {
      case .thumbnail: .thumbnail
      case .page: .page
      case .glyph: .glyph
      }
      // A kind no viewer of this app draws, such as another file, shows its glyph.
      #expect((kind == .file ? .glyph : declared) == live, "\(ext) \(extended)")
    }
  }
}

/// A folder row's glyph is the one its kind declares, with More Image Formats on and off.
@Test @MainActor func eachKindDeclaresItsFolderGlyph() {
  let extensions = PreviewFileTypes.markdown.union(PreviewFileTypes.html).union(PreviewFileTypes.json)
    .union(PreviewFileTypes.notebook).union(PreviewFileTypes.table).union(PreviewFileTypes.text)
    .union(PreviewFileTypes.video).union(PreviewFileTypes.pdf).union(PreviewFileTypes.images(extended: true))
    .union(["", "xyz", "out", "JPG", "PDF"])
  for ext in extensions {
    let name = ext.isEmpty ? "sample" : "sample.\(ext)"
    for extended in [true, false] {
      let kind = BuiltInKinds.catalog.kind(forExtension: ext, extendedImages: extended)
      #expect(BuiltInKinds.catalog.definition(kind).listGlyph == FileKind(name, extended: extended).glyph, "\(ext) \(extended)")
    }
  }
}

/// Every format's name is its kind's identifier, and Notebook Preview and Table Preview are the extensions of the
/// notebook and table kinds, with the plugin ids saved in each host's choices.
@Test func eachFormatNameIsItsKind() throws {
  for format in Format.allCases {
    let decoded = try JSONDecoder().decode(FileKindID.self, from: JSONEncoder().encode(format.rawValue))
    #expect(decoded == format.kind)
    #expect(BuiltInKinds.catalog.contains(format.kind), "\(format)")
  }
  #expect(BuiltInKinds.extensions.first { $0.kinds.contains { $0.id == "notebook" } }?.plugin?.id == "notebook-preview")
  #expect(BuiltInKinds.extensions.first { $0.kinds.contains { $0.id == "table" } }?.plugin?.id == "table-preview")
}

/// A kind declared only in the test target reaches the catalog, statically and through its feature's contribution,
/// and the built-in catalog does not have it. No production file names it.
@Test @MainActor func aKindDeclaredOnlyInTheTestTargetIsSeenByTheCatalog() async throws {
  let plugins = BuiltInKinds.extensions.map { ReaderPlugin(shared: $0) } + [SampleKindPlugin.plugin]
  #expect(plugins.catalog.kind(forExtension: SampleKindPlugin.ext, extendedImages: true) == SampleKindPlugin.kind.id)
  #expect(plugins.catalog.definition(SampleKindPlugin.kind.id).listGlyph == "testtube.2")
  #expect(BuiltInKinds.catalog.kind(forExtension: SampleKindPlugin.ext, extendedImages: true) == .file)

  let runtime = FeatureRuntime()
  let kinds = ReaderContributions<ReaderKeys.FileKinds>()
  try runtime.set(SampleKindPlugin.mounted(into: kinds))
  await runtime.settled()
  #expect(
    KindCatalog(BuiltInKinds.catalog.definitions + kinds.entries).kind(
      forExtension: SampleKindPlugin.ext, extendedImages: true) == SampleKindPlugin.kind.id)
  try runtime.set([])
  await runtime.settled()
  #expect(kinds.entries.isEmpty, "the kind leaves with the plugin's feature")
  _ = await runtime.shutdown()

  #expect(try SampleKindPlugin.productionFilesNamingIt(sources: sources) == [])
}
