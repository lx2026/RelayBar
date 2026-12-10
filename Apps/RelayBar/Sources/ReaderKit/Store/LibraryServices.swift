import Combine
import Foundation
import ReaderCore
import RemoteHostContracts

/// What a library's place can do, handed out by its folder index. A part of the store asks for the service that does
/// the thing and uses what it gets: remove these files, archive these, copy this file in or a folder out, export this
/// file, walk the library, read its text. Where a library cannot do something the service is absent, and the command
/// is unavailable. No part asks which kind of place it is; each fact a service states is one a library could have on
/// its own.
@MainActor struct LibraryServices {
  /// Move to Trash or Delete.
  var removal: (any FileRemoval)?
  /// Archive and Restore.
  var archiving: (any FileArchiving)?
  /// Upload… into a folder and Download Folder… out of one.
  var copying: HostCopying?
  /// Export Exact Copy… of a file.
  var exporting: (any FileExporting)?
  /// The walk of the whole library kept with an index of every folder, behind Subfolders, search and Quick Open.
  var libraryWalk: LocalLibraryWalk?
  /// The walk below the folder on show behind Subfolders, which lists what it found as it goes.
  var folderWalk: HostFolderWalk?
  /// How the library's files and text are read for search and Quick Open.
  var reading: (any LibraryReading)?

  init(removal: (any FileRemoval)? = nil, archiving: (any FileArchiving)? = nil, copying: HostCopying? = nil,
              exporting: (any FileExporting)? = nil, libraryWalk: LocalLibraryWalk? = nil,
              folderWalk: HostFolderWalk? = nil, reading: (any LibraryReading)? = nil) {
    self.removal = removal; self.archiving = archiving; self.copying = copying; self.exporting = exporting
    self.libraryWalk = libraryWalk; self.folderWalk = folderWalk; self.reading = reading
  }
}

/// What a removal, an archive or a restore did, and how the window shows it: the files that left, the folders to list
/// again, the file selected after, the notice, what VoiceOver hears and the failures line.
struct FileChange {
  /// Which file is selected after the change.
  enum Selection: Sendable {
    /// The one after the removed files in the order shown before, or before them at the end.
    case next
    /// The first file of the list as it is now.
    case first
  }
  /// The files that left the library.
  var removed: [PhotoItem] = []
  /// How many of the files were processed, failed ones included.
  var processed = 0
  var failures: [FileActionFailure] = []
  /// The folders listed again after the change, and the Archive read again; nil lists nothing.
  var relist: Set<String>?
  /// Archived files with the removed ids or paths stay, in the Archive.
  var keepsArchived = false
  /// The folder tree is built again from the files that stay.
  var rebuildsTree = false
  var selection: Selection = .next
  var notice: String
  /// The notice's button.
  var noticeAction: String?
  /// What VoiceOver hears, if anything.
  var announcement: String?
  /// The line above the failures, when there are any.
  var failureSummary: String

  init(notice: String, failureSummary: String) { self.notice = notice; self.failureSummary = failureSummary }
}

/// Move to Trash or Delete: takes files out of the library.
@MainActor protocol FileRemoval: AnyObject {
  /// The feature behind it is running now.
  var isAvailable: Bool { get }
  /// The command's title and its help.
  var title: String { get }
  var help: String { get }
  /// What the strip says while it runs.
  var progressTitle: String { get }
  /// A final removal cannot be put back: it waits with Undo before it runs, and the opened times of what it removed
  /// are dropped after. One that is not final can be put back afterwards, so those times are kept.
  var isFinal: Bool { get }
  /// Removes `files`, shown in `folder`. Nil when the feature went away before anything was asked.
  func remove(_ files: [PhotoItem], in folder: String, progress: @escaping @MainActor (Int) -> Void) async throws -> FileChange?
  func cancel()
}

/// Archive and Restore.
@MainActor protocol FileArchiving: AnyObject {
  var isAvailable: Bool { get }
  func progressTitle(restoring: Bool) -> String
  /// Archives `files`, or restores them when `restoring`. Nil when the feature went away before anything was asked.
  func apply(_ files: [PhotoItem], restoring: Bool, in folder: String,
             progress: @escaping @MainActor (Int) -> Void) async throws -> FileChange?
  func cancel()
}


/// Where Export Exact Copy… puts a file: one file at a chosen place, or a file with its companions into a folder.
enum ExportTarget {
  case file(ExportDestination)
  case folder(URL)
}

/// Export Exact Copy… of one of the library's files.
@MainActor protocol FileExporting: AnyObject {
  var isAvailable: Bool { get }
  /// The copy crosses a connection: the strip shows its bytes, Cancel and Retry while it runs, and the window is busy.
  var showsTransfer: Bool { get }
  /// The names at the target a copy would replace, which the person is asked about first, when they can be told at
  /// once; nil when they must be worked out first (`replacements`).
  func replacementsKnownNow(of photo: PhotoItem, at target: ExportTarget) -> [String]?
  /// The names at the target a copy would replace, worked out.
  func replacements(of photo: PhotoItem, at target: ExportTarget) async throws -> [String]
  /// Copies `photo` to `target`, telling how many bytes have arrived.
  func export(_ photo: PhotoItem, to target: ExportTarget,
              progress: @escaping @Sendable (RemoteTransferProgress) -> Void) async throws
  /// The bytes a copy of `photo` counts to, if known.
  func size(of photo: PhotoItem, at target: ExportTarget) -> Int64?
}




/// How the library's files and text are read for search.
@MainActor protocol LibraryReading: AnyObject {
  /// Each read crosses a connection, so a query waits longer after typing before it runs.
  var readsAcrossConnection: Bool { get }
  /// Keys the search provider: a new one when it changes.
  var providerKey: String { get }
  /// The search over the listed files, or the place's own search wrapped around it.
  func provider(listed: FileListSearch) -> any LibrarySearchProvider
  /// The text sources a search reads besides names.
  func textSources() -> SearchSources
  /// What Quick Open asks the place for its names, if it gives them.
  var names: HostLibraryNames? { get }
}


