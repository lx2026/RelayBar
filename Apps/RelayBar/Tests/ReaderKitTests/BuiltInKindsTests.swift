import Composition
import Foundation
import PreviewSupport
import ReaderCore
import XCTest
@testable import ReaderKit
@testable import ReaderViews

/// RelayBar's built-in kinds and viewers, declared as extensions declare them (Task 120, item 5): each declaration
/// agrees with what the reader does today, saved data written under the old names still reads, and a kind a plugin
/// declares only in this test target is seen by the catalog.
@MainActor
final class BuiltInKindsTests: XCTestCase {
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
    for ext in ViewerAnswersGoldenTests.extensions {
      for place in ViewerAnswersGoldenTests.Place.allCases {
        let photo = ViewerAnswersGoldenTests.photo(ext, place: place)
        let kind = photo.kind, viewer = BuiltInKinds.viewer(for: kind)
        let capabilities = viewer.capabilities(kind), label = "\(ext) \(place)"
        XCTAssertEqual(viewer.id.rawValue, photo.format.viewer.rawValue, label)
        XCTAssertEqual(capabilities.contains(.find), LibraryStore.findsText(in: photo), label)
        XCTAssertEqual(capabilities.contains(.refreshReloads), LibraryStore.refreshReloadsPage(photo), label)
        XCTAssertEqual(capabilities.contains(.readingProgress), store.previews.showsReadingProgress(photo), label)
        XCTAssertEqual(capabilities.contains(.comments), store.previews.showsCommentsButton(photo), label)
        XCTAssertEqual(capabilities.contains(.history), store.previews.showsPageHistory(photo), label)
        XCTAssertEqual(capabilities.contains(.sourceToggle), ReaderComposition.showsSourceSwitch(photo), label)
        XCTAssertEqual(viewer.remote.cacheVersion == .content, RelayRemoteClient.keysByContent(photo), label)
        XCTAssertEqual(viewer.presentation == .stage, FileView.place(photo, previews: store.previews) == .stage, label)
        // The picture held over the next viewer: PDFKit's pages are drawn into it, as a viewer that draws while held.
        let shownIn = FileView.place(photo, previews: store.previews)
        XCTAssertEqual(viewer.heldDrawing == .faint, FileView.heldPicture(for: shownIn) == .pdfPages, label)
        XCTAssertEqual(viewer.readiness, FileView.readiness(photo, previews: store.previews), label)
        // How a host's file reaches its viewer: the page fetches through its renderer, a video for the player and
        // an image or a PDF as its whole original.
        let route: RemoteLoadPolicy.Fetch = switch shownIn {
        case .reader: .renderer
        case .pdf: .wholeOriginal
        case .stage: FileView.readiness(photo, previews: store.previews) == .afterWait ? .playerFile : .wholeOriginal
        }
        XCTAssertEqual(viewer.remote.fetch, route, label)
        // Over the viewing limit, a host's file offers Export Exact Copy…; on this Mac it never does.
        for size in ViewerAnswersGoldenTests.sizes {
          let sized = ViewerAnswersGoldenTests.photo(ext, place: place, size: size)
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
      XCTAssertEqual(BuiltInKinds.catalog.definition(FileKindID(rawValue: descriptor.id)).extensions(extendedImages: true),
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
    let previews = composition.preferences.store.value.previews
    XCTAssertEqual(previews.count, 7)
    for (key, value) in previews {
      XCTAssertTrue(BuiltInKinds.catalog.contains(FileKindID(rawValue: key)), key)
      XCTAssertEqual(composition.enabledKinds.contains(key), value.enabled, key)
    }
    XCTAssertEqual(composition.maximumBytes("pdf"), 5000)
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
      + #""test-sample-kind":{"enabled":false,"maximumBytes":999999999999},"pdf":{"enabled":true,"maximumBytes":5000}},"#
      + #""recentFiles":{}},"version":1}"#
    try Data(written.utf8).write(to: url)
    let composition = ReaderComposition(preferencesURL: url)
    try await composition.start()
    XCTAssertEqual(composition.maximumBytes("pdf"), 5000)
    try composition.preferences.store.update { $0.display.showsMediaInfo = false }
    let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    let previews = try XCTUnwrap((saved["preferences"] as? [String: Any])?["previews"] as? [String: Any])
    XCTAssertEqual(Set(previews.keys), ["test-sample-kind", "pdf"])
    XCTAssertEqual((previews["test-sample-kind"] as? [String: Any])?["maximumBytes"] as? Int64, 999_999_999_999)
    await composition.stop()

    var invalid = ReaderPreferenceDocument()
    invalid.previews["pdf"] = .init(enabled: true, maximumBytes: Int64(PreviewLimits.pdf) + 1)
    XCTAssertThrowsError(try invalid.validate(), "a known kind over its limit is still refused")
    for limit: Int64 in [0, -1] {
      for kind in ["pdf", "image", "test-sample-kind"] {
        var document = ReaderPreferenceDocument()
        document.previews[kind] = .init(enabled: true, maximumBytes: limit)
        XCTAssertThrowsError(try document.validate(), "\(kind) at \(limit) bytes is refused, known to this build or not")
      }
    }
  }

  /// A kind a plugin declares only in this test target: the catalog of the built-in extensions and that plugin sees
  /// it, through the plugin's static declaration and through its feature's contribution, and the built-in catalog
  /// does not. No production file names it.
  func testAKindDeclaredOnlyInTheTestTargetIsSeenByTheCatalog() async throws {
    let plugins = BuiltInKinds.extensions.map { ReaderPlugin(shared: $0) } + [SampleKindPlugin.plugin]
    let catalog = plugins.catalog
    XCTAssertEqual(catalog.kind(forExtension: SampleKindPlugin.ext, extendedImages: true), SampleKindPlugin.kind.id)
    XCTAssertEqual(catalog.definition(SampleKindPlugin.kind.id).symbol, "testtube.2")
    XCTAssertEqual(catalog.chip(forName: "a." + SampleKindPlugin.ext, kind: SampleKindPlugin.kind.id), "SMPL")
    XCTAssertEqual(BuiltInKinds.catalog.kind(forExtension: SampleKindPlugin.ext, extendedImages: true), .file)
    for ext in ViewerAnswersGoldenTests.extensions {
      XCTAssertEqual(catalog.kind(forExtension: ext, extendedImages: true),
                     BuiltInKinds.catalog.kind(forExtension: ext, extendedImages: true), "the plugin takes nothing else")
    }

    let runtime = FeatureRuntime(), kinds = ReaderContributions<ReaderKeys.FileKinds>()
    try runtime.set(SampleKindPlugin.mounted(into: kinds))
    await runtime.settled()
    XCTAssertEqual(KindCatalog(BuiltInKinds.catalog.definitions + kinds.entries)
      .kind(forExtension: SampleKindPlugin.ext, extendedImages: true), SampleKindPlugin.kind.id)
    try runtime.set([])
    await runtime.settled()
    XCTAssertTrue(kinds.entries.isEmpty, "the kind leaves with the plugin's feature")
    _ = await runtime.shutdown()

    try SampleKindPlugin.assertNoProductionFileNamesIt(
      sources: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources"))
  }
}
