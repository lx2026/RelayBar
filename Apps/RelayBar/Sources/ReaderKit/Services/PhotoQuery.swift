import Foundation
import DocumentReview

public enum PhotoQuery {
  public static func visiblePhotos(
    in photos: [PhotoItem],
    folderRelativePath: String,
    filter: PhotoFilter,
    favorites: Set<PhotoItem.ID>,
    includeSubfolders: Bool = true,
    fileType: FileTypeFilter = .all,
    includeCompanions: Bool = true,
    onThisMac: Bool = false
  ) -> [PhotoItem] {
    let prefix = folderRelativePath + "/"
    let checksFavorites = filter == .favorites || filter == .notFavorited
    return photos.filter { photo in
      let inFolder: Bool
      if !includeSubfolders && filter != .archive {
        inFolder = photo.folderRelativePath.isSameFolder(folderRelativePath, onThisMac: onThisMac)
      } else if folderRelativePath.isEmpty || folderRelativePath == "/" {
        inFolder = true
      } else {
        inFolder =
          photo.folderRelativePath.isSameFolder(folderRelativePath, onThisMac: onThisMac)
          || photo.folderRelativePath.hasFolderPrefix(prefix, onThisMac: onThisMac)
      }
      let favorite = checksFavorites && favorites.contains(photo.favoriteID)
      let passesFavorite = (filter != .favorites || favorite) && (filter != .notFavorited || !favorite)
      let passesArchive = (filter == .archive) == (photo.archiveID != nil)
      let passesCompanion = includeCompanions || photo.companionOwnerID == nil
      return inFolder && passesFavorite && passesArchive && passesCompanion && fileType.includes(photo.format)
    }
  }
}
