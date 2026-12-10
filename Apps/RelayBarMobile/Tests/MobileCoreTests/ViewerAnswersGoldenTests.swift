import AssetGrouping
import Composition
import Foundation
import PDFKit
import PreviewSupport
import ReaderCore
import Testing

@testable import MobileCore
@testable import MobileUI
@testable import MobileGallery

/// Every answer the mobile reader gives about a file because of its kind, recorded once before the kinds became open
/// identifiers a plugin declares (Task 120, item 5) and compared with the live answers on every run since. A file of
/// each extension the reader knows, and a few it does not, is asked about in the app's root and in a host's realm of
/// the running composition, with every preview plugin on and each one off for that host, and with the host saved but
/// not connected.
///
/// The record is `Tests/Golden/viewer-answers.jsonl`. It is written again only when `READER_GOLDEN_RECORD=1` is set,
/// which no change that keeps what a person can do should need.
private let record = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .appendingPathComponent("Golden/viewer-answers.jsonl")

/// The kinds of a place with every addition on, and with none.
private let everyKind = PlaceKinds.all(BuiltInKinds.catalog)
private let withoutAdditions = PlaceKinds(
  BuiltInKinds.catalog, additionsOn: [], kindsOn: BuiltInKinds.catalog.switchableKinds)

private var extensions: [String] {
  let known = PreviewFileTypes.markdown.union(PreviewFileTypes.html).union(PreviewFileTypes.json)
    .union(PreviewFileTypes.notebook).union(PreviewFileTypes.table).union(PreviewFileTypes.text)
    .union(PreviewFileTypes.video).union(["pdf"]).union(everyKind.extensions(of: "image"))
  return known.union(["", "ipynb", "csv", "tsv", "xyz", "out", "err"]).sorted() + ["JPG", "Md", "PDF"]
}

private func name(_ ext: String) -> String { ext.isEmpty ? "sample" : "sample.\(ext)" }

private func line(_ row: [String: Any]) throws -> String {
  String(
    decoding: try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys, .withoutEscapingSlashes]),
    as: UTF8.self)
}

private func document(_ kind: FileKindID, _ path: String) -> ReadDocument {
  ReadDocument(
    path: path, kind: BuiltInKinds.catalog.facts(kind), format: Format(rawValue: kind.rawValue),
    file: CachedFile(stamp: FileStamp(size: 0, directory: false), data: Data(), date: Date(timeIntervalSince1970: 0)),
    title: (path as NSString).lastPathComponent, kinds: BuiltInKinds.catalog)
}

/// Every built-in format, and then each kind a plugin reads whole for its own viewer, in list order.
private var formats: [FileKindID] {
  let own = Format.allCases.map(\.kind)
  return own + FormatFeature.formats(of: MobileComposition.plugins).filter { !own.contains($0) }
}

/// What a format answers on its own: its viewer, what is kept offline, its registration and the reader screen's
/// questions of a document read as it.
@MainActor private func formatAnswers(_ format: FileKindID) async -> [String: Any] {
  let doc = document(format, "/golden/" + name("x"))
  let viewer = BuiltInKinds.viewer(for: format)
  var row: [String: Any] = [
    "section": "format", "format": format.rawValue,
    "viewer": viewer.id.rawValue,
    "offlineLimit": viewer.remote.keepsOfflineAtMost.map { NSNumber(value: $0) } ?? NSNull(),
    "isHTML": doc.isHTML,
    "takesComments": ReaderScreen.takesPageTools(doc),
    "findsText": ReaderScreen.findsText(doc),
    "readyWhenOpened": ReaderScreen.readyWhenOpened(doc),
    "captionsImage": ReaderScreen.captionsImage(doc),
    "barControl": ReaderScreen.barControl(doc).rawValue,
    "sharedFile": ReaderScreen.sharedFile(doc).rawValue,
    "galleryShowsPicture": MobileGallery.showsPicture(doc),
    "recordsPrompt": PromptSearchFeature.recordsPrompt(doc),
    "readsForPlayer": Reader.readsForPlayer(format.rawValue),
  ]
  // The iPad's On this page button, for a document read with and without a page, a PDF's outline and the source on
  // show, as the session of the document's viewer offers it.
  for html in [false, true] {
    var page = doc
    page.html = html ? "<p>x</p>" : nil
    for entries in [0, 3] {
      for source in [false, true] {
        let session = ViewerStage.session(for: page)
        (session as? DocumentSession)?.source = source
        let outlined = outlinedPDF(entries)
        if entries > 0, session.viewer == outlined.viewer, !(session is DocumentSession) {
          session.show(outlined)
          await session.prepare(find: ReaderFind())
        }
        row["offersOutline.html=\(html).entries=\(entries).source=\(source)"] = ReaderScreen.offersOutline(session)
      }
    }
  }
  for extended in [true, false] {
    let descriptor = KindReading.descriptor(format, extended ? everyKind : withoutAdditions)
    row["descriptor.\(extended ? "moreImages" : "coreImages")"] = [
      "id": descriptor.id, "title": descriptor.title, "extensions": descriptor.extensions.sorted(),
      "maximumBytes": NSNumber(value: descriptor.maximumBytes),
    ]
  }
  return row
}

/// A one-page PDF whose outline has `entries` rows.
private func outlinedPDF(_ entries: Int) -> ReadDocument {
  let pdf = PDFDocument()
  pdf.insert(PDFPage(), at: 0)
  let root = PDFOutline()
  for i in 0..<entries {
    let row = PDFOutline()
    row.label = "Entry \(i)"
    row.destination = PDFDestination(page: pdf.page(at: 0)!, at: .zero)
    root.insertChild(row, at: i)
  }
  pdf.outlineRoot = root
  return ReadDocument(path: "/golden/outline.pdf", bytes: pdf.dataRepresentation() ?? Data())
}

/// What a file of `ext` is by its name alone.
@MainActor private func kindAnswers(_ ext: String) -> [String: Any] {
  let file = "/golden/" + name(ext)
  return [
    "section": "kind", "ext": ext,
    "glyph": everyKind.facts(forName: file).listGlyph,
    "glyphWithoutMoreImages": withoutAdditions.facts(forName: file).listGlyph,
    "listsAsDocument": FileKind(file, kinds: everyKind) == .document,
    "folderTile": FolderTile(file, kinds: everyKind).rawValue,
    "folderTileWithoutMoreImages": FolderTile(file, kinds: withoutAdditions).rawValue,
    "isDocument": Format.isDocument(file),
    "canFollow": canFollow(file),
    "drawsWhileHeld": HostWorkspace.drawsWhileHeld(.document(file)),
    "reportsReady": HostWorkspace.reportsReady(.document(file)),
    "pairsAsMedia": AssetCompanionNames.isMedia(file, media: everyKind.mediaExtensions),
    "pairsAsMediaWithoutMoreImages": AssetCompanionNames.isMedia(file, media: withoutAdditions.mediaExtensions),
    "commentDocument": PreviewFileTypes.commentDocuments.contains(ext.lowercased()),
  ]
}

private struct Config {
  let name: String
  let plugin: PluginDescriptor?
}

private let configs: [Config] =
  [Config(name: "default", plugin: nil)]
  + ["more-images", "notebook-preview", "table-preview", "html-scripts"].map { id in
    let plugin = MobileComposition.plugins.descriptors.first { $0.id == id }!
    return Config(name: "\(id) off", plugin: plugin)
  }

@MainActor private func liveAnswers(
  _ ext: String, config: String, core: MobileComposition, profile: Profile, prefs: PreferenceStore<Preferences>
) -> [String: Any] {
  let file = "/golden/" + name(ext)
  let host = core.runtime.service(Formats.self, realm: profile.realm)?.descriptor(for: file)
  let root = core.runtime.service(Formats.self)?.descriptor(for: file)
  let formats = core.runtime.service(Formats.self)!
  let saved = MobileComposition.savedFormat(file, place: core.placeKinds(for: profile), formats: formats)
  func describe(_ descriptor: PreviewDescriptor?) -> Any {
    descriptor.map { ["id": $0.id, "maximumBytes": NSNumber(value: $0.maximumBytes)] } ?? NSNull()
  }
  return [
    "section": "answers", "ext": ext, "config": config,
    "hostFormat": describe(host),
    "rootFormat": describe(root),
    "savedFormat": saved?.rawValue ?? NSNull(),
    "missingPlugin.document": core.missingPlugin(page: "document", path: file, host: profile)?.id ?? NSNull(),
    "missingPlugin.image": core.missingPlugin(page: "image", path: file, host: profile)?.id ?? NSNull(),
    "extendedImages": prefs.value.enabled(PreviewPlugins.moreImages, host: profile.id),
  ]
}

/// Waits until no feature is loading, unloading or waiting for another to offer what it needs: a loaded Mac can leave
/// a dependent waiting past any fixed quiet moment. The limit only catches a hang.
@MainActor private func settle(_ runtime: FeatureRuntime) async throws {
  let until = ContinuousClock.now + .seconds(60)
  while true {
    await runtime.settled()
    let waiting = runtime.statuses.filter { if case .pending = $0.phase { true } else { false } }
    if waiting.isEmpty { return }
    guard ContinuousClock.now < until else { Issue.record("Still waiting: \(waiting.map(\.id))"); return }
    try await Task.sleep(for: .milliseconds(10))
  }
}

@MainActor private func currentAnswers() async throws -> [String] {
  var lines: [String] = []
  for format in formats { lines.append(try line(await formatAnswers(format))) }
  lines += try extensions.map { try line(kindAnswers($0)) }
  let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: dir) }
  let demo = try DemoHost()
  let core = try MobileComposition(directory: dir, cache: dir.appending(path: "cache"), plugins: MobileComposition.plugins, keys: DemoKeys()) { _, _, _ in
    demo
  }
  do {
    let profile = try await demo.install(in: core)
    core.demand.show(profile.id, in: UUID())
    let until = ContinuousClock.now + .seconds(15)
    while core.runtime.service(Formats.self, realm: profile.realm) == nil, ContinuousClock.now < until {
      try await Task.sleep(for: .milliseconds(10))
    }
    let prefs = core.profiles
    for config in configs {
      if let plugin = config.plugin { try prefs.update { $0.set(plugin, for: profile.id, enabled: false) } }
      try await settle(core.runtime)
      lines += try extensions.map {
        try line(liveAnswers($0, config: config.name, core: core, profile: profile, prefs: prefs))
      }
      if let plugin = config.plugin { try prefs.update { $0.set(plugin, for: profile.id, enabled: nil) } }
    }
  } catch {
    await core.runtime.shutdown()
    throw error
  }
  await core.runtime.shutdown()
  return lines
}

/// The record is of the reader with all its own plugins; without one of them, as when a plugin is taken out to show
/// that nothing else needs it, the record does not apply.
private func recordApplies<S: StringProtocol>(_ recorded: [S]) -> Bool {
  let recordedFormats = Set(recorded.compactMap { line in
    (try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]).flatMap {
      $0["section"] as? String == "format" ? $0["format"] as? String : nil
    }
  })
  return recordedFormats.isSubset(of: formats.map(\.rawValue))
}

@Test @MainActor func everyViewerAnswerIsAsRecorded() async throws {
  let lines = try await currentAnswers()
  if ProcessInfo.processInfo.environment["READER_GOLDEN_RECORD"] == "1" {
    try FileManager.default.createDirectory(at: record.deletingLastPathComponent(), withIntermediateDirectories: true)
    try (lines.joined(separator: "\n") + "\n").write(to: record, atomically: true, encoding: .utf8)
    return
  }
  let recorded = try String(contentsOf: record, encoding: .utf8).split(separator: "\n").map(String.init)
  guard recordApplies(recorded) else { return }
  #expect(lines.count == recorded.count, "the number of cases changed")
  let differences = zip(lines, recorded).filter { $0 != $1 }
  for (live, old) in differences.prefix(20) { Issue.record("was \(old)\nnow \(live)") }
  #expect(differences.isEmpty, "\(differences.count) answers differ from the record")
}

/// The row icon a folder now draws, `facts.listGlyph` from the place's kinds, is the icon the old `FileKind.glyph`
/// gave every extension in the record, with every addition on and with none. At `8e6d4d5` a row drew `listGlyph`
/// once the host's reader had loaded and `FileKind.glyph` before; both are the same icon for every extension here.
@Test func theRowIconIsTheOldGlyphForEveryRecordedExtension() throws {
  let recorded = try String(contentsOf: record, encoding: .utf8).split(separator: "\n")
  guard recordApplies(recorded) else { return }
  var compared = 0
  for line in recorded {
    let row = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
    guard row["section"] as? String == "kind", let ext = row["ext"] as? String else { continue }
    let file = "/golden/" + name(ext)
    #expect(everyKind.facts(forName: file).listGlyph == row["glyph"] as? String, "\(ext)")
    #expect(withoutAdditions.facts(forName: file).listGlyph == row["glyphWithoutMoreImages"] as? String, "\(ext)")
    compared += 1
  }
  #expect(compared == extensions.count)
}
