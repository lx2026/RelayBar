import AssetGrouping
import Composition
import Foundation
import PreviewSupport
import ReaderCore
import RemoteHostContracts
import XCTest
@testable import ReaderKit
@testable import ReaderViews

/// Every answer the reader gives about a file because of its kind, recorded once before the kinds became open
/// identifiers a plugin declares (Task 120, item 5) and compared with the live answers on every run since. A file of
/// each extension the reader knows, and a few it does not, is asked about on this Mac, on a host and on a host with no
/// Python 3, with every Settings > Previews kind on and each one off, a lowered limit, and each preview plugin off.
///
/// The record is `Tests/Golden/viewer-answers.jsonl`. It is written again only when `READER_GOLDEN_RECORD=1` is set,
/// which no change that keeps what a person can do should need.
@MainActor
final class ViewerAnswersGoldenTests: XCTestCase {
  static let record = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Golden/viewer-answers.jsonl")

  /// Each extension of `PreviewFileTypes`, none, the notebook and table ones, one nobody knows, and three in capitals.
  static var extensions: [String] {
    let known = PreviewFileTypes.markdown.union(PreviewFileTypes.html).union(PreviewFileTypes.json)
      .union(PreviewFileTypes.notebook).union(PreviewFileTypes.table).union(PreviewFileTypes.text)
      .union(PreviewFileTypes.video).union(["pdf"]).union(BuiltInKinds.catalog.extensions(of: "image", additionIsOn: { _ in true }))
    return known.union(["", "ipynb", "csv", "tsv", "xyz", "out"]).sorted() + ["JPG", "Md", "PDF"]
  }

  enum Place: String, CaseIterable { case local, host, limitedHost }

  struct Config {
    let name: String
    let apply: @MainActor (ReaderComposition) async throws -> Void
  }

  static var configs: [Config] {
    var configs = [Config(name: "default") { _ in }]
    for kind in ReaderComposition.descriptors.map(\.id) {
      configs.append(Config(name: "\(kind) off") { try await $0.setEnabled(kind, false) })
    }
    if mounts("pdf") { configs.append(Config(name: "pdf at 40 MiB") { try await $0.setMaximumBytes("pdf", 40 << 20) }) }
    configs.append(Config(name: "text at 1 MiB") { try await $0.setMaximumBytes("text", 1 << 20) })
    for plugin in [PreviewPlugins.moreImages, PreviewPlugins.notebook, PreviewPlugins.table, PreviewPlugins.promptSearch,
                   ReaderPlugins.comments] {
      configs.append(Config(name: "\(plugin.id) off") { try await $0.setPlugin(plugin, enabled: false) })
    }
    return configs
  }

  static let sizes: [Int64] = [0, 11 << 20, 50 << 20, 150 << 20, 600 << 20]

  static func name(_ ext: String) -> String { ext.isEmpty ? "sample" : "sample.\(ext)" }

  static func photo(_ ext: String, place: Place, size: Int64 = 1024) -> PhotoItem {
    let name = name(ext)
    let rootID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    var photo = PhotoItem(id: name, rootID: rootID, url: URL(fileURLWithPath: "/golden/\(name)"), relativePath: name,
                          folderRelativePath: "", name: name, format: .browsing(pathExtension: ext), fileSize: size,
                          createdAt: nil, modifiedAt: Date(timeIntervalSince1970: 1_700_000_000), fileIdentifier: nil)
    if place != .local {
      var remote = RemoteAssetReference(source: HostSource(id: String(repeating: "a", count: 64), name: "Golden"),
        listingID: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
        entry: HostEntry(name: name, path: "/golden/\(name)", directory: false, size: size, modified: "1"))
      remote.limitedHost = place == .limitedHost
      photo.remote = remote
    }
    return photo
  }

  /// What a file of `ext` is, whatever the settings: its format, viewer, words and pictures.
  /// What the reader's own plugins declare for files on this Mac, read from the tree before anything runs.
  static let placed = ReaderComposition(preferencesURL: FileManager.default.temporaryDirectory
    .appendingPathComponent("golden-placed-\(UUID()).json")).declarations()

  static func fixedAnswers(_ ext: String) -> [String: Any] {
    let local = photo(ext, place: .local)
    var row: [String: Any] = [
      "section": "kind", "ext": ext,
      "scannedFormat": PhotoFormat(pathExtension: ext)?.rawValue ?? NSNull(),
      "browsingFormat": local.typeName,
      "viewer": local.facts.viewer.rawValue,
      "isImage": local.isImage, "isVideo": local.isVideo, "isMedia": local.isMedia,
      "symbol": local.facts.symbol,
      "chip": local.kindChip,
      "words": local.kindDescription,
      "typeRow": local.typeName,
      "filters": FileTypeFilter.allCases.filter { $0.includes(local) }.map(\.rawValue),
      "thumbnailSource": { switch ImageRepository.thumbnailSource(for: local) {
        case .poster: "poster"; case .image: "image"; case .drawn: "firstPage" } }(),
      "readsFileFactsOnly": ImageMetadataReader.readsFileFactsOnly(local),
      "captureHeader": DetailsRail.captureHeader(local),
      "showsSourceSwitch": BuiltInKinds.viewer(for: local.kind).capabilities(local.kind).contains(.sourceToggle),
      "firstTileChip": ReaderComposition.firstTileChip(local).map { String(describing: $0) } ?? NSNull(),
      "tileIsFirstPage": local.facts.definition.drawsTile != nil,
      "findsText": BuiltInKinds.viewer(for: local.kind).capabilities(local.kind).contains(.find),
      "refreshReloadsPage": BuiltInKinds.viewer(for: local.kind).capabilities(local.kind).contains(.refreshReloads),
      "keysByContent": RelayRemoteClient.keysByContent(local),
      "hostTakesComments": PreviewFileTypes.commentDocuments.contains(ext.lowercased()),
      "pairsAsMedia": AssetCompanionNames.isMedia(name(ext), media: BuiltInKinds.catalog.mediaExtensions(additionIsOn: { _ in true })),
      "pairsAsMediaWithoutMoreImages": AssetCompanionNames.isMedia(
        name(ext), media: BuiltInKinds.catalog.mediaExtensions(additionIsOn: { _ in false })),
      "hostOriginalLimit": PreviewLimits.original(named: name(ext)),
      "settingsKinds": ReaderComposition.descriptors.filter { $0.extensions.contains(ext.lowercased()) }.map(\.id),
      "structuredPlugin": placed.declaring(ReaderDeclarations.Rendered.self, ext.lowercased())?.id ?? NSNull()
    ]
    for place in Place.allCases {
      row["missingPictureSymbol.\(place.rawValue)"] = ReaderComposition.missingPictureSymbol(photo(ext, place: place))
    }
    return row
  }

  /// A file of `ext` as the reader lists it under the current settings: with More Image Formats off, an image only it
  /// adds is another file, as the store shows it.
  static func listed(_ ext: String, place: Place, size: Int64 = 1024, store: LibraryStore) -> PhotoItem {
    store.displayed(photo(ext, place: place, size: size))
  }

  /// The sources library search reads a file's text from, in order: none, or `documents`, `pdf` and `prompt-search`.
  static func searchReads(_ file: PhotoItem, place: Place, store: LibraryStore) -> [String] {
    store.previews.searchSources(remote: place != .local, reviewLibrary: place == .host).entries.filter { $0.reads(file.searchFile) }
      .map(\.id)
  }

  /// What the reader does with a file of `ext` at `place` under the current settings.
  static func liveAnswers(_ ext: String, place: Place, config: String, store: LibraryStore) -> [String: Any] {
    let previews = store.previews
    let file = listed(ext, place: place, store: store)
    let descriptor = previews.registry.descriptor(for: file.name)
    // The viewer the window shows the file in, what it can do, and its session, which pictures what the window's own
    // picture leaves out: a page's WebKit snapshot or a PDF's pages.
    let shownBy = previews.viewer(for: file), capabilities = previews.capabilities(for: file)
    let session = previews.session(for: file)
    var row: [String: Any] = [
      "section": "answers", "ext": ext, "place": place.rawValue, "config": config,
      "kind": previews.kind(for: file),
      "showsPDF": shownBy.id == "pdf",
      "mayRenderStructured": previews.mayRenderStructured(file),
      "registryKind": descriptor?.id ?? NSNull(),
      "registryLimit": descriptor.map { NSNumber(value: $0.maximumBytes) } ?? NSNull(),
      "settingsLimit": previews.maximumBytes(previews.kind(for: file)).map { NSNumber(value: $0) } ?? NSNull(),
      "infoFlag": store.infoFlag(for: file).rawValue,
      "fileViewPlace": shownBy.presentation == .stage ? "stage" : shownBy.id == "pdf" ? "pdf" : "reader",
      "showsReadingProgress": capabilities.contains(.readingProgress),
      "showsCommentsButton": capabilities.contains(.pageTools),
      "showsPageHistory": previews.showsPageHistory(file),
      "drawsPageTile": previews.drawsPageTile(file),
      "drawsGlyphTile": previews.drawsGlyphTile(file),
      "readiness": String(describing: shownBy.readiness),
      "heldPicture": session is PageViewerSession ? "pageSnapshot" : session is StageSession ? "window" : "pdfPages"
    ]
    for size in sizes {
      let sized = listed(ext, place: place, size: size, store: store)
      row["exceedsViewingLimit@\(size >> 20)MiB"] = store.exceedsViewingLimit(sized)
      row["hasNoPreview@\(size >> 20)MiB"] = store.hasNoPreview(sized)
      row["searchReads@\(size >> 20)MiB"] = searchReads(sized, place: place, store: store)
    }
    // An archived file, a companion of another file and an image or video with a companion of its own.
    var archived = file, companion = file, owner = file
    archived.archiveID = UUID(uuidString: "00000000-0000-0000-0000-000000000003")
    companion.companionOwnerID = "owner"
    owner.companions = [AssetFile(url: URL(fileURLWithPath: "/golden/\(name(ext)).json"),
                                  relativePath: "\(name(ext)).json", size: 10, modifiedAt: nil, identifier: nil)]
    row["searchReads.archived"] = searchReads(archived, place: place, store: store)
    row["searchReads.companion"] = searchReads(companion, place: place, store: store)
    row["searchReads.withCompanion"] = searchReads(owner, place: place, store: store)
    return row
  }

  static func line(_ row: [String: Any]) throws -> String {
    String(decoding: try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys, .withoutEscapingSlashes]),
           as: UTF8.self)
  }

  func currentAnswers() async throws -> [String] {
    var lines = try Self.extensions.map { try Self.line(Self.fixedAnswers($0)) }
    lines.append(try Self.line(["section": "settings", "descriptors": ReaderComposition.descriptors.map {
      ["id": $0.id, "title": $0.title, "extensions": $0.extensions.sorted(), "maximumBytes": NSNumber(value: $0.maximumBytes)]
    }]))
    for config in Self.configs {
      let suite = "ReaderGolden.\(UUID())"
      let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      let preferences = FileManager.default.temporaryDirectory.appendingPathComponent("golden-\(UUID()).json")
      defer { try? FileManager.default.removeItem(at: preferences) }
      // A host's session, so the remote realm runs its features as it does once RelayBar is connected.
      let session = SessionDoubles()
      let store = LibraryStore(defaults: defaults, previews: ReaderComposition(preferencesURL: preferences,
                               remoteSession: session).startingWith(subfolders: false))
      try await store.previews.start()
      await store.previews.runtime.settled()
      try await config.apply(store.previews)
      await store.previews.runtime.settled()
      for ext in Self.extensions {
        for place in Place.allCases {
          lines.append(try Self.line(Self.liveAnswers(ext, place: place, config: config.name, store: store)))
        }
      }
      await store.shutdown()
    }
    return lines
  }

  func testEveryAnswerIsAsRecorded() async throws {
    let lines = try await currentAnswers()
    if ProcessInfo.processInfo.environment["READER_GOLDEN_RECORD"] == "1" {
      try FileManager.default.createDirectory(at: Self.record.deletingLastPathComponent(), withIntermediateDirectories: true)
      try (lines.joined(separator: "\n") + "\n").write(to: Self.record, atomically: true, encoding: .utf8)
      return
    }
    let recorded = try String(contentsOf: Self.record, encoding: .utf8).split(separator: "\n").map(String.init)
    // The record is of the reader with all its own plugins; without one of them, as when a plugin is taken out to show
    // that nothing else needs it, the record does not apply.
    let settings = try XCTUnwrap(recorded.first { $0.contains(#""section":"settings""#) })
    let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(settings.utf8)) as? [String: Any])["descriptors"]
    let missing = Set(((rows as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String })
      .subtracting(ReaderComposition.descriptors.map(\.id))
    try XCTSkipUnless(missing.isEmpty, "recorded with Settings rows of plugins not mounted: \(missing.sorted())")
    XCTAssertEqual(lines.count, recorded.count, "the number of cases changed")
    var differences = 0
    for (live, old) in zip(lines, recorded) where live != old {
      differences += 1
      if differences <= 20 { XCTFail("was \(old)\nnow \(live)") }
    }
    XCTAssertEqual(differences, 0, "answers that differ from the record")
  }
}
