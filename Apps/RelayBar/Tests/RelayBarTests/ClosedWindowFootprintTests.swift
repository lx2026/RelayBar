import AppKit
import CompositionFixtures
@testable import ReaderKit
import XCTest
@testable import RelayBar

/// RelayBar's memory with the file window closed on a library of 5,000 files, measured in this test process with the
/// window off screen. Runs only when `RELAYBAR_FOOTPRINT_SECONDS` says how long to hold the window closed; each
/// second's figure goes to the output, and the last line gives the figures the verification record quotes.
@MainActor
final class ClosedWindowFootprintTests: XCTestCase {
    func testFootprintWithTheWindowClosedOnFiveThousandFiles() async throws {
        guard let value = ProcessInfo.processInfo.environment["RELAYBAR_FOOTPRINT_SECONDS"], let seconds = Int(value),
              seconds > 0 else {
            throw XCTSkip("Set RELAYBAR_FOOTPRINT_SECONDS to measure the footprint with the window closed.")
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderFootprint-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        try Self.makeLibrary(folder, files: 5_000)
        print("footprint: before the reader opened \(Self.megabytes()) MB")

        let fixture = try HostFixture()
        addTeardownBlock { await fixture.close() }
        await fixture.app.start()
        await fixture.app.openReaderNow()
        let session = try XCTUnwrap(fixture.app.reader)
        let store = session.store
        await store.start(modelContext: session.container.mainContext)
        await store.openRoot(folder)
        let listed = await waitUntil(seconds: 60) { store.photos.count >= 5_000 }
        XCTAssertTrue(listed, "listed \(store.photos.count) files")
        // A document in the viewer, then the contact sheet, so the web view and the thumbnails have both been used.
        let document = try XCTUnwrap(store.photos.first { $0.name.hasSuffix(".md") })
        store.selectFile(document)
        store.inspect(document)
        _ = await waitUntil(seconds: 10) { store.showsSearchableDocument }
        try await Task.sleep(for: .seconds(2))
        store.toggleContactSheet()
        try await Task.sleep(for: .seconds(3))
        let open = Self.megabytes()
        print("footprint: window open \(open) MB")

        let window = try XCTUnwrap(fixture.app.readerWindow.window)
        window.performClose(nil)
        var figures: [Int] = []
        for second in 1...seconds {
            try await Task.sleep(for: .seconds(1))
            let figure = Self.megabytes()
            figures.append(figure)
            print("footprint: closed \(second) s \(figure) MB")
        }
        let tail = figures.suffix(10)
        print("footprint: open \(open) MB; closed for \(seconds) s: last \(figures.last ?? 0) MB, "
              + "last ten seconds \(tail.min() ?? 0) to \(tail.max() ?? 0) MB; reader kept: \(fixture.app.reader != nil)")
    }

    /// Four thousand short Markdown notes and a thousand small pictures in one folder.
    static func makeLibrary(_ folder: URL, files: Int) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 256, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)
        let picture = try XCTUnwrap(rep?.representation(using: .png, properties: [:]))
        for index in 0..<files {
            if index % 5 == 4 {
                try picture.write(to: folder.appendingPathComponent(String(format: "picture-%05d.png", index)))
            } else {
                let text = "# Note \(index)\n\nA generated note for the footprint check, with the word relay in it.\n"
                try Data(text.utf8).write(to: folder.appendingPathComponent(String(format: "note-%05d.md", index)))
            }
        }
    }

    /// The process's physical footprint, as Activity Monitor's Memory column shows it, in megabytes.
    static func megabytes() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return -1 }
        return Int(info.phys_footprint / 1_048_576)
    }

    private func waitUntil(seconds: Double, _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }
}
