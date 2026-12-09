import CryptoKit
import Foundation
import PreviewSupport
import XCTest

/// The digest and the semaphore both apps share.
final class SharedUtilityTests: XCTestCase {
    func testTheDigestIsSpelledAsEveryCopyBeforeItSpelledIt() {
        XCTAssertEqual(ContentDigest.sha256Hex(""), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(ContentDigest.sha256Hex("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let bytes = Data((0..<1_000).map { UInt8($0 % 251) })
        XCTAssertEqual(ContentDigest.sha256Hex(bytes), SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined())
        XCTAssertEqual(ContentDigest.sha256Hex("é"), ContentDigest.sha256Hex(Data("é".utf8)))
    }

    func testTheSemaphoreLetsAtMostItsSlotsInAndWakesWaitersInOrder() async {
        let semaphore = AsyncSemaphore(slots: 2)
        await semaphore.acquire()
        await semaphore.acquire()
        XCTAssertEqual(semaphore.freeSlots, 0)
        let order = OrderLog()
        let first = Task { await semaphore.acquire(); await order.add(1) }
        while semaphore.waiters < 1 { await Task.yield() }
        let second = Task { await semaphore.acquire(); await order.add(2) }
        while semaphore.waiters < 2 { await Task.yield() }
        semaphore.release()
        await first.value
        semaphore.release()
        await second.value
        let woken = await order.values
        XCTAssertEqual(woken, [1, 2])
        XCTAssertEqual(semaphore.freeSlots, 0, "Each release handed its slot to a waiter")
        semaphore.release()
        semaphore.release()
        XCTAssertEqual(semaphore.freeSlots, 2)
    }

    @MainActor func testAFreeSlotIsTakenOnTheCallersActorWithoutLettingOtherWorkIn() async {
        let semaphore = AsyncSemaphore(slots: 1)
        var steps: [String] = []
        let other = Task { @MainActor in steps.append("other") }
        await semaphore.acquire()
        steps.append("acquired")
        await other.value
        XCTAssertEqual(steps, ["acquired", "other"])
        semaphore.release()
    }
}

private actor OrderLog {
    var values: [Int] = []
    func add(_ value: Int) { values.append(value) }
}
