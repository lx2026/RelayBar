#if os(macOS)
import AppKit
#endif
import XCTest
@testable import ServerViewers

@MainActor
final class VNCPointerTests: XCTestCase {
    private let bounds = CGSize(width: 480, height: 270)
    private let point = CGPoint(x: 100, y: 100)

    func testViewOnlyMarginsScalingAndResize() async {
        let pointer = VNCPointer()
        pointer.setSize(CGSize(width: 1920, height: 1080))
        pointer.press(point, in: bounds)
        pointer.move(point, in: bounds)
        pointer.scroll(1, at: point, in: bounds)
        XCTAssertTrue(pointer.drain().isEmpty)

        pointer.setEnabled(true)
        pointer.press(CGPoint(x: -1, y: 10), in: bounds)
        pointer.press(point, in: .zero)
        XCTAssertTrue(pointer.drain().isEmpty)
        pointer.press(point, in: bounds)
        pointer.release(CGPoint(x: 500, y: -30), in: bounds)
        XCTAssertEqual(pointer.drain(), Data([5, 1, 1, 144, 1, 144, 5, 0, 7, 127, 0, 0]))
        pointer.press(point, in: bounds)
        pointer.setSize(bounds)
        XCTAssertFalse(pointer.enabled)
        XCTAssertEqual(pointer.drain(), Data([5, 1, 1, 144, 1, 144, 5, 0, 1, 144, 1, 144]))
    }

    func testMotionBacklogPreservesLatestPositionAndButtonEdges() async {
        let pointer = VNCPointer()
        pointer.setSize(bounds)
        pointer.setEnabled(true)
        pointer.press(point, in: bounds)
        let elapsed = ContinuousClock().measure {
            for x in 0..<10_000 {
                pointer.move(CGPoint(x: x % 200, y: 2), in: bounds)
            }
        }
        pointer.setEnabled(false)
        let sent = pointer.drain()
        XCTAssertEqual(sent, Data([5, 1, 0, 100, 0, 100, 5, 1, 0, 199, 0, 2, 5, 0, 0, 199, 0, 2]))
        print("10,000 queued movements in \(elapsed), \(sent.count) bytes including press and release")
    }

    func testTouchTapDragAndCancel() async {
        let pointer = VNCPointer()
        pointer.setSize(bounds)
        pointer.setEnabled(true)
        var touch = DesktopTouch.idle
        touch.begin([point], pointer: pointer)
        touch.move([CGPoint(x: 101, y: 100)], in: bounds, pointer: pointer)
        XCTAssertTrue(pointer.drain().isEmpty)
        touch.end(in: bounds, pointer: pointer)
        XCTAssertEqual(pointer.drain(), Data([5, 1, 0, 100, 0, 100, 5, 0, 0, 100, 0, 100]))

        touch.begin([point], pointer: pointer)
        touch.move([CGPoint(x: 50, y: 80)], in: bounds, pointer: pointer)
        touch.cancel(pointer)
        touch.end(in: bounds, pointer: pointer)
        XCTAssertEqual(pointer.drain(), Data([5, 1, 0, 100, 0, 100, 5, 1, 0, 50, 0, 80, 5, 0, 0, 50, 0, 80]))
    }

    func testSecondFingerNeverTriggersPrimaryClick() async {
        let pointer = VNCPointer()
        pointer.setSize(bounds)
        pointer.setEnabled(true)
        var touch = DesktopTouch.idle
        let pair = [point, CGPoint(x: 140, y: 100)]
        touch.begin([point], pointer: pointer)
        touch.begin(pair, pointer: pointer)
        touch.end(in: bounds, pointer: pointer)
        touch.end(in: bounds, pointer: pointer)
        XCTAssertEqual(pointer.drain(), Data([5, 4, 0, 120, 0, 100, 5, 0, 0, 120, 0, 100]))

        touch.begin(pair, pointer: pointer)
        touch.move(pair.map { CGPoint(x: $0.x, y: $0.y - 32) }, in: bounds, pointer: pointer)
        touch.move(pair, in: bounds, pointer: pointer)
        touch.end(in: bounds, pointer: pointer)
        XCTAssertEqual(pointer.drain(), Data([5, 16, 0, 120, 0, 100, 5, 0, 0, 120, 0, 100,
                                             5, 8, 0, 120, 0, 100, 5, 0, 0, 120, 0, 100]))
    }

    #if os(macOS)
    func testNativeMouseUsesTopLeftOriginAndReleasesOnFocusLoss() async throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: bounds), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let pointer = VNCPointer()
        pointer.setSize(bounds)
        pointer.setEnabled(true)
        let surface = VNCSurface.MouseSurface(pointer: pointer)
        window.contentView = surface
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: CGPoint(x: 100, y: 170),
                                                     modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                     context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        surface.rightMouseDown(with: event)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        XCTAssertEqual(pointer.drain(), Data([5, 4, 0, 100, 0, 100, 5, 0, 0, 100, 0, 100]))
        XCTAssertFalse(pointer.enabled)
    }
    #endif

    func testMiniKeyboardUsesOnlyTheTwoSidesOfTheFold() async throws {
        let table = try XCTUnwrap(VNCDeckLayout(size: CGSize(width: 669, height: 870),
            fold: CGRect(x: 0, y: 373, width: 669, height: 49), requested: false))
        XCTAssertEqual(table.screen.maxY, 373)
        XCTAssertEqual(table.deck.minY, 422)
        XCTAssertEqual(table.deck.height, 448)
        let book = try XCTUnwrap(VNCDeckLayout(size: CGSize(width: 950, height: 620),
            fold: CGRect(x: 435, y: 0, width: 58, height: 620), requested: false))
        XCTAssertEqual(book.screen.maxX, 435)
        XCTAssertEqual(book.deck.minX, 493)
        let phone = CGSize(width: 390, height: 600)
        XCTAssertNil(VNCDeckLayout(size: phone, fold: nil, requested: false))
        XCTAssertNotNil(VNCDeckLayout(size: phone, fold: nil, requested: true))
        XCTAssertNil(VNCDeckLayout(size: CGSize(width: 390, height: 250), fold: nil, requested: true))
    }

    func testTrackpadRelativeMotionClickDragAndControlLoss() async {
        let pointer = VNCPointer()
        let pad = pointer.trackpad
        pointer.setSize(CGSize(width: 200, height: 100))
        pad.click(pointer)
        XCTAssertTrue(pointer.drain().isEmpty)
        pointer.setEnabled(true)
        pad.click(pointer, secondary: true)
        XCTAssertEqual(pointer.drain(), Data([5, 4, 0, 100, 0, 50, 5, 0, 0, 100, 0, 50]))
        pad.scroll(1, pointer: pointer)
        XCTAssertEqual(pointer.drain(), Data([5, 8, 0, 100, 0, 50, 5, 0, 0, 100, 0, 50]))
        pad.drag(pointer, active: true)
        pad.move(CGSize(width: 999, height: -999), pointer: pointer)
        XCTAssertEqual(pad.position, CGPoint(x: 199, y: 0))
        pointer.setEnabled(false)
        XCTAssertEqual(pointer.drain(), Data([5, 1, 0, 100, 0, 50, 5, 1, 0, 199, 0, 0, 5, 0, 0, 199, 0, 0]))
        XCTAssertFalse(pad.isDragging)
        XCTAssertNil(pad.position)
        pointer.finish()
    }

    func testClickBacklogStopsInsteadOfReplaying() async {
        let pointer = VNCPointer()
        pointer.setSize(bounds)
        pointer.setEnabled(true)
        for _ in 0..<400 {
            pointer.press(point, in: bounds)
            pointer.release(point, in: bounds)
        }
        XCTAssertFalse(pointer.enabled)
        XCTAssertEqual(pointer.drain(), Data([5, 0, 0, 100, 0, 100]))
    }
}
