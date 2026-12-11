import Composition
import Foundation
import PreviewSupport
import ReaderCore
import RemoteHostContracts
import XCTest
@testable import ReaderKit
@testable import ReaderViews

/// RelayBar's built-in kinds and viewers, declared as extensions declare them (Task 120, item 5): each declaration
/// agrees with what the reader does today, saved data written under the old names still reads, and a kind a plugin
/// declares only in this test target is seen by the catalog.
@MainActor
final class BuiltInKindsTests: XCTestCase {
  private enum Place: String, CaseIterable { case local, host, limitedHost }

  private static var sampleExtensions: [String] {
    let known = PreviewFileTypes.markdown.union(PreviewFileTypes.html).union(PreviewFileTypes.json)
      .union(PreviewFileTypes.notebook).union(PreviewFileTypes.table).union(PreviewFileTypes.text)
      .union(PreviewFileTypes.video).union(["pdf"]).union(BuiltInKinds.catalog.extensions(of: "image", additionIsOn: { _ in true }))
    return known.union(["", "ipynb", "csv", "tsv", "xyz", "out"]).sorted() + ["JPG", "Md", "PDF"]
  }

  private static let sampleSizes: [Int64] = [0, 11 << 20, 50 << 20, 150 << 20, 600 << 20]

  private static func samplePhoto(_ ext: String, place: Place, size: Int64 = 1024) -> PhotoItem {
    let name = ext.isEmpty ? "sample" : "sample.\(ext)"
    let rootID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    var photo = PhotoItem(id: name, rootID: rootID, url: URL(fileURLWithPath: "/fixture/\(name)"), relativePath: name,
                          folderRelativePath: "", name: name, format: .browsing(pathExtension: ext), fileSize: size,
                          createdAt: nil, modifiedAt: Date(timeIntervalSince1970: 1_700_000_000), fileIdentifier: nil)
    if place != .local {
      var remote = RemoteAssetReference(source: HostSource(id: String(repeating: "a", count: 64), name: "Fixture"),
        listingID: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
        entry: HostEntry(name: name, path: "/fixture/\(name)", directory: false, size: size, modified: "1"))
      remote.limitedHost = place == .limitedHost
      photo.remote = remote
    }
    return photo
  }

  private func store() throws -> LibraryStore {
    let suite = "BuiltInKinds.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    let preferences = FileManager.default.temporaryDirectory.appendingPathComponent("kinds-\(UUID()).json")
    addTeardownBlock {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: preferences)
    }
    return LibraryStore(defaults: defaults,
                        previews: ReaderComposition(preferencesURL: preferences).startingWith(subfolders: false))
  }

  /// Each viewer's declared capabilities, presentation, rail, cache key, readiness, held drawing, fetch, viewing limit
  /// and tiles say what the reader's own answers say, for every extension on this Mac and on a host, with every
  /// Settings kind on.
  func testEachViewerDeclaresWhatTheReaderDoes() throws {
    let store = try store()
    for ext in Self.sampleExtensions {
      for place in Place.allCases {
        let photo = Self.samplePhoto(ext, place: place)
        let kind = photo.kind, viewer = BuiltInKinds.viewer(for: kind)
        let capabilities = viewer.capabilities(kind), label = "\(ext) \(place)"
        XCTAssertEqual(viewer.id, photo.facts.viewer, label)
        XCTAssertEqual(capabilities.contains(.find), store.findsText(in: photo), label)
        XCTAssertEqual(capabilities.contains(.refreshReloads), store.refreshReloadsPage(photo), label)
        // The window shows the viewer the kind declares, and asks it what it can do.
        XCTAssertEqual(store.previews.viewer(for: photo).id, viewer.id, label)
        XCTAssertEqual(store.previews.capabilities(for: photo), capabilities, label)
        XCTAssertEqual(capabilities.contains(.history), store.previews.showsPageHistory(photo), label)
        XCTAssertEqual(viewer.remote.cacheVersion == .content, RelayRemoteClient.keysByContent(photo), label)
        // The picture held over the next viewer: PDFKit's pages are drawn into it, as a viewer that draws while held.
        let session = store.previews.session(for: photo)
        XCTAssertEqual(viewer.heldDrawing == .faint, !(session is PageViewerSession || session is StageSession), label)
        // How a host's file reaches its viewer: the page fetches through its renderer, a video for the player and
        // an image or a PDF as its whole original.
        let route: RemoteLoadPolicy.Fetch = session is PageViewerSession ? .renderer
          : viewer.readiness == .afterWait ? .playerFile : .wholeOriginal
        XCTAssertEqual(viewer.remote.fetch, route, label)
        // Over the viewing limit, a host's file offers Export Exact Copy…; on this Mac it never does.
        for size in Self.sampleSizes {
          let sized = Self.samplePhoto(ext, place: place, size: size)
          let limit: Int64? = switch viewer.limits.remoteViewing {
          case .none: nil
          case .fixed(let bytes): bytes
          case .settings: store.previews.maximumBytes(kind.rawValue)
          case .viewer: Int64(store.documentRenderer.documentLimit)
          }
          XCTAssertEqual(store.exceedsViewingLimit(sized), sized.remote != nil && limit.map { size > $0 } ?? false,
                         "\(label) \(size)")
        }
        let rail: LibraryStore.InfoFlag = switch capabilities.contains(.outline) ? .outline : viewer.rail {
        case .outline: .documentOutline
        case .document: .documentInfo
        case .media: .mediaInfo
        }
        XCTAssertEqual(rail, store.infoFlag(for: photo), label)
        let tiles = viewer.tiles(kind), tile = place == .local ? tiles.local : tiles.remote
        XCTAssertEqual(tile == .page, store.previews.drawsPageTile(photo), label)
        XCTAssertEqual(tile == .glyph, store.previews.drawsGlyphTile(photo), label)
        XCTAssertEqual(tile != .page && tiles.chip, ReaderComposition.firstTileChip(photo).map {
          if case .kind = $0 { true } else { false }
        } ?? false, label)
        XCTAssertEqual(BuiltInKinds.catalog.definition(kind).ownsCaptureDetails ?? "Capture", DetailsRail.captureHeader(photo),
                       label)
      }
    }
  }

  /// The Settings > Previews rows the built-in extensions declare are the reader's rows, in its order.
  func testTheExtensionsDeclareTheSettingsRows() {
    let declared = BuiltInKinds.extensions.flatMap(\.settings).sorted { $0.order < $1.order }
    XCTAssertEqual(declared.map(\.id), ReaderComposition.descriptors.map(\.id))
    XCTAssertEqual(declared.map(\.title), ReaderComposition.descriptors.map(\.title))
    XCTAssertEqual(declared.map(\.maximumBytes), ReaderComposition.descriptors.map(\.maximumBytes))
    for descriptor in ReaderComposition.descriptors where descriptor.id != "file" {
      XCTAssertEqual(BuiltInKinds.catalog.extensions(of: FileKindID(rawValue: descriptor.id), additionIsOn: { _ in true }),
                     descriptor.extensions, descriptor.id)
    }
  }

  /// A format written by build 44, under its old name, reads as the same kind.
  func testAFormatWrittenUnderItsOldNameReadsAsItsKind() throws {
    for format in PhotoFormat.allCases {
      let written = try JSONEncoder().encode(format)
      XCTAssertEqual(try JSONDecoder().decode(FileKindID.self, from: written), format.kind, format.rawValue)
      XCTAssertEqual(try JSONDecoder().decode(PhotoFormat.self, from: written), format, format.rawValue)
    }
  }

  /// The preference document as build 44 wrote it, with a choice for every kind in Settings > Previews: each key is a
  /// kind the catalog knows, the document opens with every choice, and opening it changes nothing.
  func testBuild44PreviewChoicesAreKindsAndOpenIntact() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("build44-\(UUID()).json")
    addTeardownBlock { try? FileManager.default.removeItem(at: url) }
    let written = """
    {
      "preferences" : {
        "display" : {
          "layouts" : {

          },
          "localIncludesSubfolders" : true,
          "showsMediaInfo" : true,
          "showsRemoteFolders" : true,
          "thumbnailWidth" : 180
        },
        "importedDocumentLayouts" : true,
        "previews" : {
          "file" : {
            "enabled" : false,
            "maximumBytes" : 1000
          },
          "html" : {
            "enabled" : true,
            "maximumBytes" : 2000
          },
          "image" : {
            "enabled" : false,
            "maximumBytes" : 3000
          },
          "markdown" : {
            "enabled" : true,
            "maximumBytes" : 4000
          },
          "pdf" : {
            "enabled" : false,
            "maximumBytes" : 5000
          },
          "text" : {
            "enabled" : true,
            "maximumBytes" : 6000
          },
          "video" : {
            "enabled" : false,
            "maximumBytes" : 7000
          }
        },
        "recentFiles" : {

        }
      },
      "version" : 1
    }
    """
    try Data(written.utf8).write(to: url)
    let composition = ReaderComposition(preferencesURL: url)
    try await composition.start()
    // Build 44's `previews` are read into each format's plugin settings, under `preview.<kind>`.
    let document = composition.preferences.store.value
    let kinds = document.pluginSettings.owners.map { String($0.dropFirst("preview.".count)) }
    XCTAssertEqual(kinds.count, 7)
    for key in kinds where mounts(key) || key != "pdf" {
      XCTAssertTrue(BuiltInKinds.catalog.contains(FileKindID(rawValue: key)), key)
      XCTAssertEqual(composition.enabledKinds.contains(key), document.preview(key).enabled, key)
    }
    XCTAssertEqual(composition.maximumBytes("markdown"), 4000)
    XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), written, "opening it changes nothing")
    await composition.stop()
  }

  /// A preview choice for a kind this build does not have, as a build with another plugin would write it, opens and is
  /// kept when the document is saved again; a known kind's choice is still checked.
  func testAChoiceForAKindThisBuildDoesNotHaveIsKept() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("unknown-kind-\(UUID()).json")
    addTeardownBlock { try? FileManager.default.removeItem(at: url) }
    let written = #"{"preferences":{"display":{"layouts":{},"localIncludesSubfolders":true,"showsMediaInfo":true,"#
      + #""showsRemoteFolders":true,"thumbnailWidth":180},"importedDocumentLayouts":true,"previews":{"#
      + #""test-sample-kind":{"enabled":false,"maximumBytes":999999999999},"markdown":{"enabled":true,"maximumBytes":5000}},"#
      + #""recentFiles":{}},"version":1}"#
    try Data(written.utf8).write(to: url)
    let composition = ReaderComposition(preferencesURL: url)
    try await composition.start()
    XCTAssertEqual(composition.maximumBytes("markdown"), 5000)
    try composition.preferences.store.update { $0.display.showsMediaInfo = false }
    // The choices are saved as the formats' plugin settings; the unknown kind's is kept with its own limit.
    struct Saved: Decodable { let preferences: ReaderPreferenceDocument }
    let saved = try JSONDecoder().decode(Saved.self, from: Data(contentsOf: url)).preferences
    XCTAssertEqual(Set(saved.pluginSettings.owners), ["preview.test-sample-kind", "preview.markdown"])
    XCTAssertEqual(saved.preview("test-sample-kind"), .init(enabled: false, maximumBytes: 999_999_999_999))
    await composition.stop()

    var invalid = ReaderPreferenceDocument()
    let markdownLimit = try XCTUnwrap(ReaderComposition.descriptors.first { $0.id == "markdown" }).maximumBytes
    invalid.setPreview("markdown", .init(enabled: true, maximumBytes: markdownLimit + 1), limit: markdownLimit)
    XCTAssertThrowsError(try invalid.validate(ReaderComposition.descriptors), "a known kind over its limit is still refused")
    for limit: Int64 in [0, -1] {
      for kind in ["markdown", "image", "test-sample-kind"] {
        var document = ReaderPreferenceDocument()
        document.setPreview(kind, .init(enabled: true, maximumBytes: limit),
                            limit: ReaderComposition.descriptors.first { $0.id == kind }?.maximumBytes ?? 0)
        // A kind this build does not have defaults to no limit at all, so a choice of 0 bytes for it equals the
        // default and is never stored; every stored limit of 0 or less is refused, known to this build or not.
        guard document.pluginSettings.owners.contains(ReaderPreferenceDocument.owner(kind)) else {
          XCTAssertEqual(kind, "test-sample-kind"); XCTAssertEqual(limit, 0); continue
        }
        XCTAssertThrowsError(try document.validate(), "\(kind) at \(limit) bytes is refused, known to this build or not")
      }
    }
  }

  /// A kind a plugin declares only in this test target: the catalog of the built-in extensions and that plugin sees
  /// it, and the built-in catalog does not. No production file names it.
  func testAKindDeclaredOnlyInTheTestTargetIsSeenByTheCatalog() throws {
    let plugins = ReaderTestHost.plugins + [SampleKindPlugin.plugin]
    let catalog = plugins.catalog
    XCTAssertEqual(catalog.kind(forExtension: SampleKindPlugin.ext), SampleKindPlugin.kind.id)
    XCTAssertEqual(catalog.facts(forName: "a." + SampleKindPlugin.ext).symbol, "testtube.2")
    XCTAssertEqual(catalog.chip(forName: "a." + SampleKindPlugin.ext, kind: SampleKindPlugin.kind.id), "SMPL")
    XCTAssertEqual(BuiltInKinds.catalog.kind(forExtension: SampleKindPlugin.ext), .file)
    for ext in Self.sampleExtensions {
      XCTAssertEqual(catalog.facts(forExtension: ext), BuiltInKinds.catalog.facts(forExtension: ext), "the plugin takes nothing else")
    }

    try SampleKindPlugin.assertNoProductionFileNamesIt(
      sources: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources"))
  }

  /// A kind addition from any plugin the reader mounts, the test-only plugin's included, reaches the image format of
  /// each place through the catalog of the mounted plugins; the stored descriptor keeps the kind's own extensions.
  func testAKindAdditionFromAnyMountedPluginReachesEachPlacesImageFormat() async throws {
    let base = try XCTUnwrap(ReaderComposition.descriptors.first { $0.id == "image" })
    XCTAssertEqual(ReaderPreferenceDocument().descriptor(base).extensions,
                   PreviewFileTypes.coreImages.union(KindAddition.moreImages.extensions), "the Settings row, as recorded")
    let reader = ReaderComposition(plugins: ReaderTestHost.plugins + [SampleKindPlugin.plugin],
                                   preferencesURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    try await reader.start()
    await reader.runtime.settled()
    let place = reader.placeKinds()
    XCTAssertEqual(place.facts(forName: "a." + SampleKindPlugin.addedExt).id, "image", "listed as an image")
    XCTAssertEqual(place.extensions(of: "image"),
                   PreviewFileTypes.coreImages.union(KindAddition.moreImages.extensions).union([SampleKindPlugin.addedExt]))
    XCTAssertEqual(reader.registry.descriptor(for: "a." + SampleKindPlugin.addedExt)?.id, "image", "the image format serves it")
    XCTAssertEqual(reader.registry.descriptor(for: "a.webp")?.id, "image")
    await reader.stop()
  }
}
