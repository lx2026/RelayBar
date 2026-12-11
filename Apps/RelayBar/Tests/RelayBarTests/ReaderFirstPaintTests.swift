import PreviewSupport
import AppKit
import Combine
import Composition
import Observation
import ReaderCore
@testable import ReaderKit
import XCTest
@testable import RelayBar

/// Whether, in RelayBar, a folder's rows can appear before the reader's part of the tree is placed, and what a person
/// sees then. `activeAdditionChanges` reads the placements on RelayBar's runtime; RelayBar's own plugins are placed
/// before the reader's, so the first value it publishes does not yet have the reader's More Image Formats.
@MainActor
final class ReaderFirstPaintTests: XCTestCase {
    func testAMoreImageFormatsFileIsNeverListedAsAnotherFileBeforeTheReaderIsPlaced() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("FirstPaint-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)
        let png = try XCTUnwrap(rep?.representation(using: .png, properties: [:]))
        try png.write(to: folder.appendingPathComponent("picture.gif"))
        try Data("# Note".utf8).write(to: folder.appendingPathComponent("note.md"))

        let fixture = try HostFixture(showsWindows: false)
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        try await fixture.app.setPlugin(PreviewPlugins.moreImages, enabled: true)
        await fixture.app.runtime.settled()

        // The fact: with RelayBar's own plugins placed and the reader's not, a reader composition on the same runtime
        // first publishes the additions without More Image Formats, though its plugin is on.
        let placed = fixture.app.runtime.placements
        XCTAssertFalse(placed.isEmpty, "RelayBar's own plugins are placed")
        XCTAssertFalse(placed.contains { $0.plugin.id == PreviewPlugins.moreImages.id }, "the reader's are not yet")
        let probe = ReaderComposition(
            runtime: fixture.app.runtime, at: "first-paint-probe", plugins: RelayBarComposition.plugins,
            preferencesURL: folder.appendingPathComponent("probe.json"))
        var published: [Set<String>] = []
        let watching = probe.activeAdditionChanges.sink { published.append($0) }
        XCTAssertEqual(published.first, [], "the first value has no More Image Formats")
        watching.cancel()

        // What a person sees: rows appear only once the reader is started, which places its part of the tree first,
        // so no row ever shows the GIF as another file.
        await fixture.app.startReaderClosed()
        let session = try XCTUnwrap(fixture.app.reader)
        let store = session.store
        @MainActor final class Recorder {
            var kinds: [FileKindID] = []
            var stopped = false
            func observe(_ store: LibraryStore) {
                guard !stopped else { return }
                withObservationTracking { _ = store.publishedPhotos } onChange: { [weak self] in
                    Task { @MainActor in
                        guard let self, !self.stopped else { return }
                        if let gif = store.publishedPhotos.first(where: { $0.name == "picture.gif" }) {
                            self.kinds.append(gif.kind)
                        }
                        self.observe(store)
                    }
                }
            }
        }
        let recorder = Recorder()
        recorder.observe(store)
        defer { recorder.stopped = true }
        XCTAssertTrue(fixture.app.runtime.placements.contains {
            $0.plugin.id == PreviewPlugins.moreImages.id && $0.isActive
        }, "the reader's More Image Formats is placed before any folder is listed")
        await store.openRoot(folder)
        let listed = await waitUntil(seconds: 10, every: .milliseconds(10)) { store.photos.count >= 2 && !recorder.kinds.isEmpty }
        XCTAssertTrue(listed)
        XCTAssertFalse(recorder.kinds.isEmpty)
        XCTAssertEqual(Set(recorder.kinds), ["image"], "every row showing the GIF shows it as an image")
    }
}
