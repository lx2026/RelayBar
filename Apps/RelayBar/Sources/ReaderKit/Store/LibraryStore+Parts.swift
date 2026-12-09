import Combine
import Foundation
import RemoteHostContracts

/// How the store holds its parts: each is told of the store through the narrow context it states, and each one's
/// changes reach the views through the store's own change notice, exactly as they did when the store held them.
extension LibraryStore {
  func attachParts() {
    transfers.attach(self, operations: mutations, scans: scans)
    mutations.attach(self, transfers: transfers, search: searchState, scans: scans)
    searchState.attach(self, operations: mutations, scans: scans)
    scans.attach(self, operations: mutations, search: searchState)
    for part in [transfers.objectWillChange, mutations.objectWillChange, searchState.objectWillChange, scans.objectWillChange] {
      partObservations.append(part.sink { [weak self] _ in self?.objectWillChange.send() })
    }
  }
}

extension LibraryStore: TransfersContext {}
extension LibraryStore: FileMutationsContext {}
extension LibraryStore: LibraryScansContext {}
extension LibraryStore: LibrarySearchContext {
  /// The search's results changed: the list the views show is built again when next asked for.
  func searchResultsChanged() { visibleCache = nil }
}
