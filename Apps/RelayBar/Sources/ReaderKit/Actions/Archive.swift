import Composition
import ReaderCore

extension LibraryActions {
  public static let archive = action(
    "archive", [.appMenu(.media, group: 2, order: 0), .viewerBar(order: 1)],
    title: { library, _ in library.store.filter == .archive ? "Restore Selected Assets" : "Archive Selected Assets" },
    symbol: { library, _ in library.store.filter == .archive ? "arrow.uturn.backward" : "archivebox" },
    tint: { _, _ in .standard },
    help: { library, _ in library.store.mutations.groupedActionHelp ?? (library.store.filter == .archive ? "Restore selected groups" : "Move selected groups to Archive") },
    accessibilityLabel: { library, _ in library.store.filter == .archive ? "Restore" : "Archive" },
    isEnabled: { library, _ in library.store.mutations.canArchive }, perform: { library, _ in library.store.mutations.archiveSelected() })
}

extension Plugin {
  public static let archive = Plugin.actions("archive", LibraryActions.archive)
}
