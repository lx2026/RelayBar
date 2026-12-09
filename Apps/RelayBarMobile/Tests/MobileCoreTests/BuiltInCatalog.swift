import Foundation
import HouseStyle
import PreviewSupport
import ReaderCore

@testable import MobileCore

// The catalog of the mobile reader's built-in extensions alone, for tests that ask what the app's own plugins answer.
// Production reads the catalog of the reader plugins it mounts.

extension BuiltInKinds {
  /// Every built-in kind and addition, as the reader's own plugins declare them.
  static let catalog = KindCatalog(extensions: extensions)

  /// The viewer that shows a kind, as the built-in catalog names it.
  static func viewer(for kind: FileKindID) -> FileViewerDefinition { viewer(for: kind, in: catalog) }
}

extension Format {
  var definition: FileKindDefinition { definition(in: BuiltInKinds.catalog) }
  var viewer: ReaderViewer { viewer(in: BuiltInKinds.catalog) }
  var offlineLimit: Int? { offlineLimit(in: BuiltInKinds.catalog) }
  var descriptor: PreviewDescriptor { descriptor(.all(BuiltInKinds.catalog)) }

  func render(
    path: String, file: CachedFile, token: String = UUID().uuidString, form: HouseForm? = nil, sourcePositions: Bool = true
  ) async throws -> ReadDocument {
    try await render(path: path, file: file, kinds: BuiltInKinds.catalog, token: token, form: form,
                     sourcePositions: sourcePositions)
  }
}

extension ReadDocument {
  init(path: String, format: Format, file: CachedFile, title: String) {
    self.init(path: path, format: format, file: file, title: title, kinds: BuiltInKinds.catalog)
  }
}

func canFollow(_ path: String) -> Bool { canFollow(path, kinds: BuiltInKinds.catalog) }

extension ReaderPDF {
  nonisolated static func document(path: String, data: Data) -> ReadDocument {
    document(path: path, data: data, kinds: BuiltInKinds.catalog)
  }
}
