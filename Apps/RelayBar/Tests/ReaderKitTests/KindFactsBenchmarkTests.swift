import Foundation
import ReaderCore
import XCTest
@testable import ReaderKit

/// Risk R5 of the reader core design: kind lookups over 100,000 listed files. A file holds its kind's facts from the
/// moment it is listed, so the type filter, its counts and the media test read a stored value; the way B1 answered
/// them, through the format's definition copied out of the catalog for every question, is timed beside it as today's
/// timing. The new way may not be slower; the numbers go to the verification record. Which of two loops is quicker
/// in an unoptimised build changes with the compiler and the machine, so this measures only when asked to.
final class KindFactsBenchmarkTests: XCTestCase {
  static let count = 100_000
  static let names = ["a.png", "b.jpg", "c.webp", "d.mov", "e.md", "f.html", "g.pdf", "h.txt", "i.json", "j.zip"]

  static func files() -> [PhotoItem] {
    let rootID = UUID()
    return (0..<count).map { index in
      let name = "\(index)-" + names[index % names.count]
      return PhotoItem(id: name, rootID: rootID, url: URL(fileURLWithPath: "/bench/" + name), relativePath: name,
                       folderRelativePath: "", name: name, kind: BuiltInKinds.catalog.facts(forName: name), fileSize: 1,
                       createdAt: nil, modifiedAt: nil, fileIdentifier: nil)
    }
  }

  static func seconds(_ body: () -> Void) -> Double {
    var best = Double.infinity
    for _ in 0..<3 {
      let start = ContinuousClock.now
      body()
      let elapsed = start.duration(to: .now)
      best = min(best, Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18)
    }
    return best
  }

  func testKindQuestionsOverAHundredThousandFilesAreNoSlowerThanThroughTheDefinition() throws {
    try XCTSkipIf(ProcessInfo.processInfo.environment["RELAYBAR_BENCH"] == nil, "Set RELAYBAR_BENCH=1 to measure.")
    let files = Self.files()
    var sink = 0

    let listing = Self.seconds { for file in files { sink &+= BuiltInKinds.catalog.facts(forName: file.name).isMedia ? 1 : 0 } }
    let listingBefore = Self.seconds { for file in files { sink &+= PhotoFormat.browsing(pathExtension: (file.name as NSString).pathExtension).isMedia ? 1 : 0 } }

    let counts = Self.seconds {
      var counts: [FileTypeFilter: Int] = [:]
      for file in files { FileTypeFilter.count(file.facts, into: &counts) }
      sink &+= counts[.all] ?? 0
    }
    let countsBefore = Self.seconds {
      var counts: [FileTypeFilter: Int] = [:]
      for file in files { for kind in FileTypeFilter.allCases where kind.group.map({ file.format.definition.group == $0 }) ?? true { counts[kind, default: 0] += 1 } }
      sink &+= counts[.all] ?? 0
    }

    let filter = Self.seconds { sink &+= files.filter { FileTypeFilter.images.includes($0) }.count }
    let filterBefore = Self.seconds { sink &+= files.filter { $0.format.definition.group == .images }.count }

    let media = Self.seconds { sink &+= files.filter(\.isMedia).count }
    let mediaBefore = Self.seconds { sink &+= files.filter { $0.format.definition.pairing == .media }.count }

    XCTAssertGreaterThan(sink, 0)
    let rows = [("listing", listing, listingBefore), ("type counts", counts, countsBefore),
                ("type filter", filter, filterBefore), ("media", media, mediaBefore)]
    for (name, now, before) in rows {
      print(String(format: "R5 %@: %.1f ms with stored facts, %.1f ms through the definition (100,000 files)",
                   name, now * 1000, before * 1000))
    }
    // Listing reads the catalog once per file either way; each question after it reads the file's own facts.
    XCTAssertLessThanOrEqual(listing, listingBefore * 1.5 + 0.005)
    XCTAssertLessThan(counts, countsBefore)
    XCTAssertLessThan(filter, filterBefore)
    XCTAssertLessThan(media, mediaBefore)
  }
}
