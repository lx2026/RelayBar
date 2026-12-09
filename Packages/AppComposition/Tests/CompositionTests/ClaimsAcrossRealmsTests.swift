import Composition
import XCTest

/// A key whose claims are compared across the realms a collector sees together, and that refuses an entry on its own.
enum SeenTogether: ContributionKey {
    typealias Entry = Set<String>
    static var claimsAcrossRealms: Bool { true }
    static func claims(of entry: Set<String>) -> Set<String> { entry }
    static func refusal(of entry: Set<String>) -> String? { entry.contains("bad") ? "it claims bad." : nil }
}

struct SeenTogetherFeature: Feature {
    let id: String
    let names: Set<String>
    var gate: String?
    var replacesOuter = false
    @Constant var log: Log
    @Contribute(SeenTogether.self) var entries
    @MainActor func run(_ context: FeatureContext) async throws {
        if let gate { await log.wait(gate) }
        try entries.add(names, id: id, replacesOuter: replacesOuter)
    }
}

/// G1: claims of a key a collector sees across realms are compared across those realms, by tree order alone.
@MainActor
final class ClaimsAcrossRealmsTests: XCTestCase {
    /// An entry in a realm that shares a claim with an enclosing realm's entry of another id is refused, whichever lands
    /// first: the feature later in the tree fails, naming the claim and the feature that gave it first.
    func testAnInnerRealmsClaimIsComparedWithItsEnclosingRealmsByTreeOrder() async throws {
        let log = Log(), runtime = FeatureRuntime()
        try runtime.set {
            FeatureNode("outer") { SeenTogetherFeature(id: "outer", names: ["cmd-f"], gate: "outer", log: log) }
            FeatureNode.realm("host", isolating: [SeenTogether.self]) {
                FeatureNode("inner") { SeenTogetherFeature(id: "inner", names: ["cmd-f", "other"], log: log) }
            }
        }
        try await until("the inner entry to land first") { runtime.status("host/inner")?.phase == .active }
        log.open("outer")
        await runtime.settled()
        XCTAssertEqual(runtime.status("outer")?.phase, .active)
        guard case .failed(let reason)? = runtime.status("host/inner")?.phase else { return XCTFail("Not refused") }
        XCTAssertTrue(reason.contains("(claiming cmd-f)") && reason.contains("outer"), reason)
        XCTAssertEqual(runtime.contributions(SeenTogether.self, realm: "host").all.map(\.id), ["outer"])
    }

    /// Realms side by side never see each other's entries, so they may claim alike; an inner entry with the outer one's
    /// id that says it replaces it replaces it there and is no rival.
    func testSiblingRealmsAndAReplacingEntryDoNotClash() async throws {
        let log = Log(), runtime = FeatureRuntime()
        try runtime.set {
            FeatureNode("outer") { SeenTogetherFeature(id: "shared", names: ["cmd-g"], log: log) }
            FeatureNode.realm("a", isolating: [SeenTogether.self]) {
                FeatureNode("one") { SeenTogetherFeature(id: "one", names: ["cmd-k"], log: log) }
            }
            FeatureNode.realm("b", isolating: [SeenTogether.self]) {
                FeatureNode("two") { SeenTogetherFeature(id: "two", names: ["cmd-k"], log: log) }
                FeatureNode("again") { SeenTogetherFeature(id: "shared", names: ["cmd-g"], replacesOuter: true, log: log) }
            }
        }
        await runtime.settled()
        for id in ["outer", "a/one", "b/two", "b/again"] { XCTAssertEqual(runtime.status(id)?.phase, .active, id) }
    }

    /// An entry the key refuses on its own fails its feature with the key's reason, whatever else is given.
    func testAnEntryTheKeyRefusesFailsItsFeatureWithTheReason() async throws {
        let log = Log(), runtime = FeatureRuntime()
        try runtime.set { FeatureNode("bad") { SeenTogetherFeature(id: "bad", names: ["bad"], log: log) } }
        await runtime.settled()
        guard case .failed(let reason)? = runtime.status("bad")?.phase else { return XCTFail("Not refused") }
        XCTAssertTrue(reason.hasSuffix("entry bad is refused: it claims bad."), reason)
        XCTAssertTrue(runtime.contributions(SeenTogether.self).all.isEmpty)
    }
}
