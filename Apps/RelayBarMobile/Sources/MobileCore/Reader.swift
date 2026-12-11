import DocumentReview
import AssetGrouping
import Composition
import CryptoKit
import Foundation
import HouseStyle
import ImageIO
import MarkdownRendering
import PreviewSupport
import UniformTypeIdentifiers
import ReaderCore

package struct CacheIdentity: Codable, Hashable, Sendable {
  let profile: UUID
  let account: String
  let fingerprint: String
  let path: String
}

package struct CachedFile: Codable, Sendable {
  package let stamp: FileStamp
  package let data: Data
  package let date: Date
}

package struct DocumentPreview: Codable, Equatable, Sendable {
  package var title: String?
  package var excerpt: String
  package init(_ source: String) {
    var lines = source.components(separatedBy: .newlines)[...]
    var metadataTitle: String?
    if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") {
      metadataTitle = lines.dropFirst().prefix(upTo: end).first { $0.hasPrefix("title:") }
        .map { String($0.dropFirst(6)).trimmingCharacters(in: CharacterSet(charactersIn: " \"'")) }
      lines = lines.suffix(from: end + 1)
    }
    var paragraph: [String] = []
    var fenced = false
    var finished = false
    var heading: String?
    for raw in lines {
      let line = raw.trimmingCharacters(in: .whitespaces)
      if line.hasPrefix("```") || line.hasPrefix("~~~") {
        fenced.toggle()
        continue
      }
      if fenced { continue }
      if heading == nil && line.hasPrefix("# ") { heading = String(line.dropFirst(2)) }
      if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("![") {
        if !paragraph.isEmpty { finished = true }
      } else if !finished {
        paragraph.append(line)
      }
    }
    func plain(_ text: String) -> String {
      (try? AttributedString(markdown: text)).map { String($0.characters) } ?? text
    }
    title = (heading ?? metadataTitle).map(plain)
    excerpt = String(plain(paragraph.joined(separator: " ")).prefix(320))
  }
}

package struct ReadDocument: Identifiable, Sendable {
  package let id = UUID()
  package let path: String
  /// The format it was read as; nil for a kind a plugin's own viewer shows.
  package let format: Format?
  /// What it is, worked out once when it is read: its kind's facts, which decide its viewer.
  package let kind: KindFacts
  /// The viewer that shows it, from the catalog of the mounted reader plugins: the reader screen asks it, and the
  /// session it makes, what to draw.
  package let viewerDefinition: FileViewerDefinition
  package var viewer: ViewerID { kind.viewer }
  package let file: CachedFile
  package var wordCount = 0
  package var source = ""
  package var positionedSource: String?
  package var token = ""
  package var codeBlocks: [String] = []
  package var html: String?
  package var title: String
  package var excerpt = ""
  package var details: [String: String] = [:]
  var cameraFields: [(String, String)] = []
  package var imageDetails: ImageDetails.Details {
    ImageDetails.interpret(pngText: details, flattened: cameraFields)
  }
  package var imagePrompt: String? { imageDetails.prompt }
  /// Prompt Search's text for an opened image, read as RelayBar's search reads it (`PromptText`): its companions'
  /// text, then a PNG's text chunks. Nil for a document of another kind.
  package var promptText: String?
  /// An HTML file, shown as its own page with its scripts and the host's internet permission.
  package var isHTML: Bool { format == .html }
  package var changed = false
  package var position = ReadingPosition()

  /// `kinds` is the catalog of the mounted reader plugins, which says what the format's kind shows.
  package init(path: String, format: Format, file: CachedFile, title: String, kinds: KindCatalog) {
    self.init(path: path, kind: kinds.facts(format.kind), format: format, file: file, title: title, kinds: kinds)
  }

  /// A file of its kind in `kinds` read from its bytes, as the screen gallery draws one.
  package init(path: String, bytes: Data, kinds: KindCatalog) {
    self.init(
      path: path, kind: kinds.facts(forName: path),
      file: CachedFile(stamp: FileStamp(size: UInt64(bytes.count), directory: false), data: bytes, date: Date()),
      title: (path as NSString).lastPathComponent, kinds: kinds)
  }

  /// A file of a kind a plugin's own viewer shows, read as bytes for that viewer.
  package init(path: String, kind: KindFacts, format: Format? = nil, file: CachedFile, title: String, kinds: KindCatalog) {
    self.path = path; self.format = format; self.file = file; self.title = title; self.kind = kind
    viewerDefinition = kinds.viewer(kind.viewer) ?? BuiltInKinds.pageViewer
  }
}

@MainActor package func plainTextPage(_ source: String, form: HouseForm) -> String {
  DocumentPageBuilder.textPage(source, palette: DocumentPaper(form: form).palette)
}

/// How a file of a kind is read into the reader: by its format, or, for a kind a plugin's own viewer shows, such as a
/// PDF, whole for that viewer, which opens it where it is shown and says there if it cannot.
package enum KindReading {
  /// Its registration in a place: the kind's extensions with the additions on there, its title, and its viewer's
  /// limit for it.
  static func descriptor(_ kind: FileKindID, _ place: PlaceKinds) -> PreviewDescriptor {
    .init(
      id: kind.rawValue, title: place.catalog.definition(kind).title,
      extensions: place.extensions(of: kind),
      maximumBytes: BuiltInKinds.viewer(for: kind, in: place.catalog).limits.maximumBytes[kind]
        ?? Int64(PreviewLimits.document))
  }

  static func read(
    _ kind: FileKindID, path: String, file: CachedFile, kinds: KindCatalog, form: HouseForm? = nil
  ) async throws -> ReadDocument {
    if let format = Format(rawValue: kind.rawValue) {
      return try await format.render(path: path, file: file, kinds: kinds, form: form)
    }
    return ReadDocument(
      path: path, kind: kinds.facts(kind), file: file, title: (path as NSString).lastPathComponent, kinds: kinds)
  }
}

package enum Format: String, CaseIterable, Sendable {
  case markdown, text, json, image, html, video, notebook, table
  /// The kind this format is. Every answer below is read from the catalog of the mounted reader plugins it is given.
  package var kind: FileKindID { FileKindID(rawValue: rawValue) }
  package func definition(in kinds: KindCatalog) -> FileKindDefinition { kinds.definition(kind) }
  /// The viewer that shows a file of this format, as its kind declares; switched over wherever the reader differs by it.
  package func viewer(in kinds: KindCatalog) -> ViewerID { definition(in: kinds).viewer }
  /// The most of this format kept in the offline cache, when less than what it may read.
  package func offlineLimit(in kinds: KindCatalog) -> Int? {
    BuiltInKinds.viewer(for: kind, in: kinds).remote.keepsOfflineAtMost
  }
  package static func isDocument(_ name: String) -> Bool {
    let ext = (name as NSString).pathExtension.lowercased()
    return BuiltInKinds.markdown.extensions.contains(ext) || BuiltInKinds.text.extensions.contains(ext)
  }
  /// Its registration in a place: the kind's extensions with the additions on there, its title, and its viewer's limit
  /// for it.
  func descriptor(_ place: PlaceKinds) -> PreviewDescriptor { KindReading.descriptor(kind, place) }

  func render(
    path: String, file: CachedFile, kinds: KindCatalog, token: String = UUID().uuidString, form: HouseForm? = nil,
    sourcePositions: Bool = true
  ) async throws
    -> ReadDocument
  {
    var doc = ReadDocument(
      path: path, format: self, file: file, title: (path as NSString).lastPathComponent, kinds: kinds)
    if self == .video { return doc }
    if self == .image {
      guard let facts = ImageFileDetails.read(data: file.data) else { throw CompositionError("No image preview.") }
      doc.details = PNGTextReader.read(data: file.data)
      if let dimensions = facts.dimensions { doc.details["Dimensions"] = dimensions }
      doc.cameraFields = facts.cameraFields
      return doc
    }
    guard !file.data.contains(0), var source = String(data: file.data, encoding: .utf8) else {
      throw CompositionError("No text preview.")
    }
    if source.first == "\u{feff}" { source.removeFirst() }
    doc.source = source
    let kind: DocumentPageBuilder.Kind
    switch self {
    case .markdown: kind = .markdown
    case .html: kind = .html
    case .json: kind = .json
    case .notebook: kind = .notebook
    case .table: kind = .table(delimiter: path.lowercased().hasSuffix(".tsv") ? "\t" : ",")
    default: kind = .text
    }
    // A table or a notebook is drawn as the shared page draws it, its palette laid over in the viewer; a page that is
    // the file's own text is drawn by the viewer from `source`.
    let palette = self == .markdown || self == .json ? await Self.palette(form) : ""
    let page = try DocumentPageBuilder.build(
      file.data, source: source, kind: kind,
      options: .init(referenceToken: token, palette: palette, sourcePositions: sourcePositions, structured: .drawn,
                     enrichmentCountsFileBytes: true))
    doc.html = page.showsOwnText ? nil : page.html
    // A rendered table or notebook marks its cells with the lines of the file's own text, which comments map through.
    doc.positionedSource = page.positionedSource
    if self == .markdown {
      let summary = DocumentPageBuilder.summary(of: source)
      doc.wordCount = summary.wordCount
      doc.token = token
      doc.codeBlocks = page.codeBlocks
      if let title = summary.title { doc.title = title }
      doc.excerpt = summary.excerpt
    }
    try Task.checkCancellation()
    return doc
  }

  @MainActor private static func palette(_ form: HouseForm?) -> String { DocumentPaper(form: form ?? HousePalette.form).palette }
}

package struct AssetFolder: Sendable {
  package let document: String
  package let files: any RemoteFiles
  package init(document: String, files: any RemoteFiles) {
    self.document = document
    self.files = files
  }
  package func read(relative: String) async throws -> Data {
    guard !relative.hasPathPrefix("/"), !relative.containsPathByte("\\"), !relative.isEmpty,
      relative.rangeOfCharacter(from: .controlCharacters) == nil
    else { throw CompositionError("Invalid asset path.") }
    let folder = try await files.resolve((document as NSString).deletingLastPathComponent)
    var parts = folder.pathParts()
    for part in relative.pathParts() {
      switch part {
      case ".": continue
      case "..":
        guard !parts.isEmpty else { throw CompositionError("Asset is outside the host root.") }
        parts.removeLast()
      default: parts.append(part)
      }
    }
    let target = try await files.resolve("/" + parts.joined(separator: "/"))
    guard !ReaderReservedNames.isReserved(path: relative), !ReaderReservedNames.isReserved(path: target), target.hasPathPrefix("/"), !target.pathParts().contains("..") else {
      throw CompositionError("Invalid asset path.")
    }
    return try await files.read(target, limit: Int(BuiltInKinds.imageLimit))
  }
}

struct ReadRequest {
  let path: String
  let file: CachedFile
  var form: HouseForm? = nil
}

@MainActor package struct Reader {
  /// A video is not read into the document cache: it is fetched for the player when it plays.
  nonisolated static func readsForPlayer(_ formatID: String) -> Bool { formatID == Format.video.rawValue }
  let files: any RemoteFiles
  let cache: DocumentCache
  let registry: FilePreviewRegistry<ReadRequest, ReadDocument>
  let profile: Profile
  let identity: Identity
  let prefs: PreferenceStore<Preferences>
  let observers: Contributions<DocumentObserver>
  let context: FeatureContext
  /// The catalog of the reader plugins the app mounts, which decides what every listed file is.
  package let kinds: KindCatalog
  /// What the host's realm offers while its plugins' nodes run.
  package let place: RealmServices
  /// The kinds of files on this host, as its realm's plugins declare them.
  package var placeKinds: PlaceKinds { place.kinds }
  /// What a file of this name is shown as on this host: listed by the catalog, with the kind additions placed in the
  /// host's realm.
  package func kind(of name: String) -> KindFacts { placeKinds.facts(forName: name) }
  package func preview(path: String, stamp: FileStamp) async throws -> DocumentPreview? {
    guard ["markdown", "text"].contains(registry.descriptor(for: path)?.id ?? "") else {
      return nil
    }
    return try await cache.preview(
      .init(
        profile: profile.id, account: profile.account, fingerprint: identity.fingerprint, path: path
      ),
      stamp: stamp, files: files, saver: place.savesData)
  }
  package func thumbnail(path: String, stamp: FileStamp, limit: Int) async throws -> Data? {
    guard limit > 0 else { return nil }
    return try await cache.thumbnail(
      .init(
        profile: profile.id, account: profile.account, fingerprint: identity.fingerprint, path: path
      ),
      files: files, stamp: stamp, limit: limit)
  }
  package func save(position: ReadingPosition, path: String, excerpt: String? = nil) throws {
    try prefs.update { value in
      if let i = value.history.firstIndex(where: { $0.profile == profile.id && $0.path == path }) {
        value.history[i].position = position
        if let excerpt { value.history[i].excerpt = excerpt }
      }
    }
  }
  /// `holding` is the file the screen already shows, used again while it has not changed, so a file too large to keep
  /// for offline reading is not fetched whole again when the screen returns from the background or the host reconnects.
  package func open(_ path: String, holding: CachedFile? = nil) async throws -> ReadDocument {
    try await context.perform("Read document") { try await load(path, holding: holding) }
  }
  private func load(_ path: String, holding: CachedFile?) async throws -> ReadDocument {
    let key = CacheIdentity(
      profile: profile.id, account: profile.account, fingerprint: identity.fingerprint, path: path)
    guard let descriptor = registry.descriptor(for: path) else {
      let kind = kind(of: path)
      // While Notebook Preview or Table Preview is on but its preview node is down, read the file as plain text,
      // matching RelayBar.
      if kind.id == Format.notebook.kind || kind.id == Format.table.kind {
        let limit = Int(Format.text.descriptor(placeKinds).maximumBytes)
        let entry = try await cache.load(key, files: files, limit: limit, keepsAtMost: nil, held: holding)
        let doc = try await Format.text.render(path: path, file: entry, kinds: kinds, form: place.form)
        return try record(doc, entry: entry, format: Format.text.rawValue)
      }
      // A kind no format reads, which a plugin declares with a viewer, is read whole within that viewer's limit.
      guard kind.id != .file, Format(rawValue: kind.id.rawValue) == nil, let viewer = placeKinds.catalog.viewer(kind.viewer)
      else {
        throw CompositionError("No preview for this format.")
      }
      let entry = try await cache.load(
        key, files: files, limit: Int(viewer.limits.maximumBytes[kind.id] ?? Int64(PreviewLimits.document)),
        keepsAtMost: viewer.remote.keepsOfflineAtMost, held: holding)
      return try record(
        ReadDocument(path: path, kind: kind, file: entry, title: (path as NSString).lastPathComponent, kinds: kinds),
        entry: entry, format: nil)
    }
    let entry: CachedFile
    if Self.readsForPlayer(descriptor.id) {
      entry = CachedFile(stamp: try await files.stat(path), data: Data(), date: Date())
    } else {
      entry = try await cache.load(
        key, files: files, limit: Int(descriptor.maximumBytes),
        keepsAtMost: BuiltInKinds.viewer(for: FileKindID(rawValue: descriptor.id), in: placeKinds.catalog).remote
          .keepsOfflineAtMost, held: holding)
    }
    let preview = try await registry.open(
      filename: path, bytes: Int64(entry.data.count),
      request: .init(
        path: path, file: entry,
        form: place.form))
    var doc = preview.content
    await preview.close()
    if doc.viewer == .image {
      let folder = (path as NSString).deletingLastPathComponent
      let names = (try? await files.list(folder))?.filter { !$0.stamp.directory }.map(\.name) ?? []
      let media = placeKinds.mediaExtensions
      let owners = names.filter { AssetCompanionNames.isMedia($0, media: media) }
      let companions =
        AssetCompanionNames.groups(media: owners, files: names)[
          (path as NSString).lastPathComponent] ?? []
      var remaining = PreviewLimits.companionCharacters, bytes: [String: Data] = [:]
      let texts = try await CompanionText.read(companions, remaining: &remaining) { name -> String? in
        try Task.checkCancellation()
        let sidecar = (folder as NSString).appendingPathComponent(name)
        guard let data = try? await files.read(sidecar, limit: PreviewLimits.companionBytes),
          !data.contains(0), let text = String(data: data, encoding: .utf8)
        else { return nil }
        bytes[name] = data
        return text
      }
      doc.promptText = await PromptText.read(
        companions: texts.map(\.text), read: { $0 },
        chunks: PromptText.isPNG(path) ? { [data = entry.data] in PNGTextReader.read(data: data) } : nil
      ).text
      for companion in texts {
        if companion.whole, let data = bytes[companion.name],
          let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
          for (key, value) in fields where value is String || value is NSNumber {
            doc.details[key] = String(describing: value)
          }
        } else {
          doc.details[companion.name] = companion.text
        }
      }
    }
    return try record(doc, entry: entry, format: descriptor.id)
  }

  /// Keeps the place read and records the document in the host's history.
  private func record(_ document: ReadDocument, entry: CachedFile, format: String?) throws -> ReadDocument {
    var doc = document
    let path = doc.path
    try Task.checkCancellation()
    if let previous = prefs.value.history.first(where: {
      $0.profile == profile.id && $0.path == path
    }) {
      doc.position = previous.position
      doc.changed = previous.stamp != entry.stamp
      if !doc.changed { doc.excerpt = previous.excerpt }
    }
    try context.checkActive()
    try prefs.update {
      for observer in observers.entries { observer.record(doc, &$0) }
      $0.record(
        .init(
          profile: profile.id, path: path, title: doc.title,
          plainTable: format == "text"
            && Format.table.descriptor(.all(placeKinds.catalog)).extensions.contains(
              (path as NSString).pathExtension.lowercased())
            ? true : nil, excerpt: doc.excerpt,
          date: Date(), stamp: entry.stamp, position: doc.position))
    }
    return doc
  }
}

/// A folder's rows with each file's companions under it, for the media of the place.
package func groupedRows(_ rows: [FileRow], kinds: PlaceKinds) -> [FileRow] {
  let names = rows.filter { !$0.stamp.directory }.map(\.name)
  let media = kinds.mediaExtensions
  let groups = AssetCompanionNames.groups(
    media: names.filter { AssetCompanionNames.isMedia($0, media: media) }, files: names)
  // By byte: a file whose name is another Unicode spelling of a companion is its own file and stays in the list.
  let companions = Set(groups.values.flatMap { $0 }.map(\.pathKey))
  return rows.compactMap { row in
    guard row.stamp.directory || !companions.contains(row.name.pathKey) else { return nil }
    var owner = row
    owner.companions = groups[row.name] ?? []
    return owner
  }
}
