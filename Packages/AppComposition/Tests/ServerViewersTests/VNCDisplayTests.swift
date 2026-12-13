import SwiftUI
import XCTest
@testable import ServerViewers

@MainActor
final class VNCDisplayTests: XCTestCase {
    private let hd = VNCSize(1920, 1080)!
    private let uhd = VNCSize(3840, 2160)!
    private let screen = VNCScreen(id: Data([4, 3, 2, 1]), flags: Data([1, 2, 3, 4]))

    func testOptInPreservesScreenAndOrdersReleaseBeforeResize() async throws {
        let pointer = VNCPointer()
        let settings = pointer.resolution
        settings.measure(hd.points, scale: 2)
        pointer.setSize(hd.points)
        settings.choose(.retina)
        XCTAssertNil(settings.pending)
        settings.receive(.changed(hd, screen, reason: 0))
        XCTAssertTrue(pointer.drain().isEmpty)
        pointer.setEnabled(true)
        pointer.press(.zero, in: hd.points)
        settings.choose(.retina)
        let edges = Data([5, 1, 0, 0, 0, 0, 5, 0, 0, 0, 0, 0])
        let request = Data([251, 0, 15, 0, 8, 112, 1, 0, 4, 3, 2, 1, 0, 0, 0, 0, 15, 0, 8, 112, 1, 2, 3, 4])
        XCTAssertEqual(pointer.drain(), edges + request)
        XCTAssertFalse(pointer.enabled)
        XCTAssertEqual(settings.pending, uhd)
        settings.receive(.refused(4))
        XCTAssertEqual(settings.pending, uhd)
        settings.receive(.changed(uhd, screen, reason: 0))
        XCTAssertNil(settings.pending)
        XCTAssertTrue(pointer.drain().isEmpty)
        pointer.finish()
    }

    func testCoalescesWindowChangesAndStopsOnDenial() async throws {
        var sent = [Data]()
        let settings = VNCResolution { sent.append($0) }
        settings.receive(.changed(hd, screen, reason: 0))
        settings.measure(hd.points, scale: 2)
        settings.choose(.automatic)
        XCTAssertTrue(sent.isEmpty)
        for width in 1100...1300 {
            settings.measure(CGSize(width: width, height: 800), scale: 2)
        }
        try await Task.sleep(for: .milliseconds(460))
        let first = VNCSize(1300, 800)!
        XCTAssertEqual(sent, [screen.request(first)])
        settings.measure(CGSize(width: 1600, height: 900), scale: 2)
        try await Task.sleep(for: .milliseconds(460))
        XCTAssertEqual(sent.count, 1)
        settings.receive(.changed(first, screen, reason: 1))
        XCTAssertEqual(sent, [screen.request(first), screen.request(VNCSize(1600, 900)!)])
        settings.receive(.refused(1))
        XCTAssertEqual(settings.mode, .server)
        XCTAssertNotNil(settings.notice)
        XCTAssertEqual(settings.current, first)
        settings.choose(.retina)
        settings.receive(.changed(hd, screen, reason: 2))
        XCTAssertEqual(settings.mode, .server)
        XCTAssertNil(settings.pending)
        settings.choose(.fixed(uhd))
        settings.expire()
        XCTAssertNil(settings.screen)
        XCTAssertEqual(settings.current, hd)
        settings.choose(.fixed(uhd))
        XCTAssertEqual(sent.count, 4)
    }

    func testPixelBoundsAndAspect() throws {
        XCTAssertNil(VNCSize(8193, 10))
        XCTAssertNil(VNCSize(4000, 3000))
        XCTAssertNil(VNCSize(-1, 42))
        XCTAssertNil(VNCSize.fitting(.zero, scale: 2))
        let capped = try XCTUnwrap(VNCSize.fitting(CGSize(width: 3500, height: 2000), scale: 3))
        XCTAssertLessThanOrEqual(capped.width * capped.height, VNCSize.maxPixels)
        XCTAssertEqual(Double(capped.width) / Double(capped.height), 1.75, accuracy: 0.002)
    }

    func testNativePixelsAnchoredZoomPanningAndPointerAlignment() {
        var view = VNCViewport(bounds: CGSize(width: 960, height: 600), pixels: uhd.points, displayScale: 2)
        XCTAssertEqual(view.rect, CGRect(x: 0, y: 30, width: 960, height: 540))
        view.magnify(2, around: UnitPoint(x: 0.25, y: 0.5))
        XCTAssertEqual(view.rect.origin, CGPoint(x: -240, y: -240))
        view.reset(.native)
        XCTAssertEqual(view.rect.size, hd.points)
        view.pan(CGSize(width: -5000, height: 5000))
        XCTAssertEqual(view.rect.origin, CGPoint(x: -960, y: 0))
        let pointer = VNCPointer()
        pointer.setSize(uhd.points)
        pointer.setEnabled(true)
        let local = CGPoint(x: 0 - view.rect.minX, y: 50 - view.rect.minY)
        pointer.press(local, in: view.rect.size)
        XCTAssertEqual(pointer.drain(), Data([5, 1, 7, 128, 0, 100]))
        view.reset(.fit)
        XCTAssertEqual(view.offset, .zero)
    }
}
