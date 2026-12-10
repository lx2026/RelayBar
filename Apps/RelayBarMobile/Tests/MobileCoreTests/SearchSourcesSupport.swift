import DocumentReview
import Foundation
import PreviewSupport
import ReaderCore

@testable import MobileCore

extension NameIndex {
  /// An index as the File Search plugin mounts it with no other source in the realm: names, and document text through
  /// File Search's own source, every kind on.
  init(
    files: any RemoteFiles, directory: URL, profile: Profile, fingerprint: String, home: String,
    pins: [String], fileLimit: Int = 20_000, folderLimit: Int = 3_000, documentLimit: Int = 2_000, byteLimit: Int = 32 << 20,
    fold: @escaping @Sendable (ReadText) -> KeyedSearchTextCache<PathKey>.Entry = { $0.entry }
  ) {
    self.init(
      files: files, directory: directory, profile: profile, fingerprint: fingerprint, home: home, pins: pins,
      sources: [MobileDocumentText.source { try await $0() }], kinds: placeKinds(extended: true), fileLimit: fileLimit,
      folderLimit: folderLimit, budgets: [.documents(files: documentLimit, bytes: byteLimit)], fold: fold)
  }
}

extension SearchReadBudget {
  /// File Search's budget for documents, at `files` files and `bytes` bytes.
  static func documents(files: Int, bytes: Int) -> SearchReadBudget {
    let documents = MobileDocumentText.budget
    return SearchReadBudget(source: documents.source, title: documents.title, noun: documents.noun, files: files,
                            bytes: Int64(bytes), firstClaim: true)
  }
}
