import Foundation
import PreviewSupport
import ReaderCore
import XCTest

@testable import ReaderKit

/// A search asks a source's `reads` only about a file its filter admits, so each source's filter must admit every file
/// its `reads` accepts: checked over every extension the reader knows, in either case, on this Mac and on a host, with
/// companions, archives, companion files and sizes over each limit.
final class SearchFileFilterTests: XCTestCase {
  func testEverySourcesFilterAdmitsEveryFileItReads() {
    let catalog = BuiltInKinds.catalog
    let known = catalog.definitions.flatMap(\.extensions) + catalog.additions.flatMap(\.extensions)
    let extensions = Set(known + known.map { $0.uppercased() } + ["", "bin", "smps", "Md", "tXt", "a b"])
    let host = PromptText.hostSource(kinds: catalog) { try await $0() }
    // Prompt Search's source on this Mac declares the same filter as on a host (`PromptText.asks`).
    let sources: [(id: String, reads: (SearchFile) -> Bool, asks: SearchFileFilter)] = [
      ("documents", ReaderDocumentText.reads, ReaderDocumentText.asks),
      ("pdf", ReaderPDFText.reads, ReaderPDFText.asks),
      ("prompt on this Mac", { PromptText.reads($0, kinds: catalog) }, host.asks),
      ("prompt on a host", host.reads, host.asks),
    ]
    let root = UUID()
    var read = Set<String>()
    for ext in extensions {
      let name = ext.isEmpty ? "plain" : "a." + ext
      for onHost in [false, true] {
        func place(_ name: String) -> ViewerFile.Place {
          onHost ? .host(source: "h", path: "/p/" + name) : .local(rootID: root, root: URL(fileURLWithPath: "/p"), path: name)
        }
        let companionPlace = place("a.json")
        let companion = ViewerFile(id: "/p/a.json", name: "a.json", kind: "json", place: companionPlace, size: 10,
                                   modified: nil, stamp: "10:1")
        for size in [Int64(10), Int64(PreviewLimits.pdf) + 1] {
          for archived in [false, true] {
            for isCompanion in [false, true] {
              for companions in [[], [companion]] {
                let file = ViewerFile(id: "/p/" + name, name: name, kind: catalog.facts(forName: name).id, place: place(name),
                                      size: size, modified: nil, stamp: "1:1")
                let searched = SearchFile(file: file, isArchived: archived, isCompanion: isCompanion, companions: companions)
                for source in sources where source.reads(searched) {
                  read.insert(source.id)
                  XCTAssertTrue(source.asks.admits(searched), "\(source.id) reads \(name) but its filter turns it down")
                }
              }
            }
          }
        }
      }
    }
    // Each source read some file, so the check is not empty.
    XCTAssertEqual(read, Set(sources.map(\.id)))
  }
}
