import DocumentReview
import Foundation
import HouseStyle
import PreviewSupport
import ReaderCore

@testable import MobileCore
@testable import MobileUI

// The catalog of the mobile reader's built-in extensions alone, for tests that ask what the app's own plugins answer.
// Production reads the catalog of the reader plugins it mounts.

extension BuiltInKinds {
  /// Every built-in kind and addition, as the app's own plugins declare them.
  static let catalog = MobileComposition.plugins.catalog

  /// The viewer that shows a kind, as the built-in catalog names it.
  static func viewer(for kind: FileKindID) -> FileViewerDefinition { viewer(for: kind, in: catalog) }
}

extension Format {
  var definition: FileKindDefinition { definition(in: BuiltInKinds.catalog) }
  var viewer: ViewerID { viewer(in: BuiltInKinds.catalog) }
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

extension ReadDocument {
  init(path: String, bytes: Data) { self.init(path: path, bytes: bytes, kinds: BuiltInKinds.catalog) }
}

extension HostWorkspace {
  static func drawsWhileHeld(_ route: Route) -> Bool { drawsWhileHeld(route, kinds: BuiltInKinds.catalog) }
}

extension ReaderScreen {
  /// The key route for `doc` in a session of its viewer, with Source on or off.
  static func keyRoute(_ doc: ReadDocument, source: Bool, typing: Bool, page: PageTyping? = nil) -> ReaderKeyRoute {
    let session = ViewerStage.session(for: doc)
    (session as? DocumentSession)?.source = source
    return keyRoute(doc, session: session, typing: typing, page: page)
  }
}
