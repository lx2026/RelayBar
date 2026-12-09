import Combine
import Foundation
import RemoteHostContracts

/// How the store holds its parts: each is told of the store through the narrow context it states, and each one's
/// changes reach the views through the store's own change notice, exactly as they did when the store held them.
extension LibraryStore {
  func attachParts() {
    transfers.attach(self)
    for part in [transfers.objectWillChange] {
      partObservations.append(part.sink { [weak self] _ in self?.objectWillChange.send() })
    }
  }
}

extension LibraryStore: TransfersContext {}
