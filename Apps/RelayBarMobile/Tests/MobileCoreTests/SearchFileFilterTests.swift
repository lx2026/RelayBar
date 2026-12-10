import Foundation
import PreviewSupport
import ReaderCore
import Testing

@testable import MobileCore

/// File Search makes a search file only for a file some source's filter admits, so each source's filter must admit
/// every file its `reads` accepts: checked over every extension the app knows, in either case, with and without the
/// kinds' additions, companions, archives and sizes over each limit.
@Test func everySourcesFilterAdmitsEveryFileItReads() {
  let catalog = BuiltInKinds.catalog
  let known = catalog.definitions.flatMap(\.extensions) + catalog.additions.flatMap(\.extensions)
  let extensions = Set(known + known.map { $0.uppercased() } + ["", "bin", "smps", "Md", "tXt", "a b"])
  let sources = [
    MobileDocumentText.source { try await $0() },
    PromptText.hostSource(kinds: catalog) { try await $0() },
  ]
  let companion = ViewerFile(id: "/p/a.json", name: "a.json", kind: "json", place: .host(source: "h", path: "/p/a.json"),
                             size: 10, modified: nil, stamp: "10:1")
  var read = Set<String>()
  for extended in [true, false] {
    let kinds = placeKinds(extended: extended)
    for ext in extensions {
      let name = ext.isEmpty ? "plain" : "a." + ext
      for size in [Int64(10), Int64(PreviewLimits.companionBytes) + 1] {
        for archived in [false, true] {
          for companions in [[], [companion]] {
            let file = ViewerFile(id: "/p/" + name, name: name, kind: kinds.facts(forName: name).id,
                                  place: .host(source: "h", path: "/p/" + name), size: size, modified: nil, stamp: "1:1")
            let searched = SearchFile(file: file, isArchived: archived, companions: companions)
            for source in sources where source.reads(searched) {
              read.insert(source.id)
              #expect(source.asks.admits(searched), "\(source.id) reads \(name) but its filter turns it down")
              #expect(source.isAsked(searched))
            }
          }
        }
      }
    }
  }
  // Each source read some file, so the check is not empty.
  #expect(read == Set(sources.map(\.id)))
}
