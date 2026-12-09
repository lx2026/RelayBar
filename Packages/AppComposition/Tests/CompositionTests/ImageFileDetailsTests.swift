import CompositionFixtures
import Foundation
import ImageIO
import PreviewSupport
import XCTest

/// Image details as both apps read them: RelayBar from a file on this Mac, the mobile app from fetched bytes.
final class ImageFileDetailsTests: XCTestCase {
    func testAFileAndItsBytesGiveTheSameFacts() throws {
        for fixture in PNGFixture.allCases {
            let data = try fixture.data()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
            try data.write(to: url)
            defer { try? FileManager.default.removeItem(at: url) }
            let fromFile = ImageFileDetails.read(url: url)
            let fromBytes = try XCTUnwrap(ImageFileDetails.read(data: data), fixture.rawValue)
            XCTAssertEqual(fromFile.dimensions, fromBytes.dimensions, fixture.rawValue)
            XCTAssertEqual(fromFile.cameraFields.map { "\($0)=\($1)" }, fromBytes.cameraFields.map { "\($0)=\($1)" }, fixture.rawValue)
            // The words as both apps showed them before they shared this reader.
            let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
            let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
            let width = try XCTUnwrap(properties[kCGImagePropertyPixelWidth as String]), height = try XCTUnwrap(properties[kCGImagePropertyPixelHeight as String])
            XCTAssertEqual(fromBytes.dimensions, "\(width) × \(height)", fixture.rawValue)
            XCTAssertFalse(fromBytes.cameraFields.contains { $0.0.hasPrefix("PNG") && $0.0.contains("Text") }, "PNG text is read by PNGTextReader")
        }
    }

    func testBytesThatAreNotAPictureHaveNoFactsAndAFileHasEmptyOnes() throws {
        XCTAssertNil(ImageFileDetails.read(data: Data("not a picture".utf8)))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        try Data("not a picture".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let facts = ImageFileDetails.read(url: url)
        XCTAssertNil(facts.dimensions)
        XCTAssertTrue(facts.cameraFields.isEmpty)
    }

    func testCompanionTextStaysWithinTheBudgetInOrder() {
        var remaining = 10
        let read = CompanionText.read(["a", "skip", "b", "c"], remaining: &remaining) { $0 == "skip" ? nil : String(repeating: $0, count: 6) }
        XCTAssertEqual(read.map(\.name), ["a", "b"], "A skipped file spends nothing and reading stops when the characters run out")
        XCTAssertEqual(read.map(\.text), ["aaaaaa", "bbbb"])
        XCTAssertEqual(read.map(\.whole), [true, false])
        XCTAssertEqual(remaining, 0)
        var plenty = PreviewLimits.companionCharacters
        let many = CompanionText.read((0..<100).map(String.init), remaining: &plenty) { $0 }
        XCTAssertEqual(many.count, PreviewLimits.companions)
    }

    func testCompanionTextReadFromAHostStopsOnAThrow() async {
        struct Gone: Error {}
        var remaining = 100
        do {
            _ = try await CompanionText.read(["a", "b"], remaining: &remaining) { name async throws -> String? in
                if name == "b" { throw Gone() }
                return name
            }
            XCTFail("The throw reaches the caller")
        } catch { XCTAssertTrue(error is Gone) }
        XCTAssertEqual(remaining, 99)
    }
}
