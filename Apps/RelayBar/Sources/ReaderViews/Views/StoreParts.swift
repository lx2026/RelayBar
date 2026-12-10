import ReaderKit
import SwiftUI

extension View {
  /// Hands the views below the store's parts. The store does not pass its parts' change notices on, so a view that
  /// reads a part, directly or through a member of the store that reads it, observes that part itself
  /// (`@EnvironmentObject`); a SwiftUI root, a split column and a sheet are each handed the parts here.
  public func observingParts(of store: LibraryStore) -> some View {
    environmentObject(store.fileWork).environmentObject(store.scans).environmentObject(store.searchState)
      .environmentObject(store.mutations).environmentObject(store.transfers)
  }
}
