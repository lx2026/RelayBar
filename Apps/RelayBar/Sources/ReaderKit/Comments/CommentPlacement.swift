import CoreGraphics
import DocumentReview

/// Where the Comment button and the editor go beside a passage: in the margin right of the text column, level with
/// the passage's first line; in a page too narrow for that, below the passage, or above the line before it when
/// there is no room below. Neither ever covers the passage or the line above it.
public enum CommentPlacement {
  /// Space kept between the text column, or the passage, and a box beside it, and from the view's edges.
  public static let gap: CGFloat = 12

  public enum Alignment: Equatable { case centredOnFirstLine, topOfFirstLine }

  public struct Spot: Equatable {
    public let origin: CGPoint
    public let inMargin: Bool
  }

  /// Where a box of `size` goes for a passage at `geometry`, in a view of `view` points, top-left origin.
  public static func spot(for size: CGSize, beside geometry: CommentPageReport.Geometry, in view: CGSize,
                          alignment: Alignment) -> Spot {
    let right = min(view.width, geometry.width ?? view.width)
    let column = max(geometry.edge ?? geometry.rect.maxX, geometry.rect.maxX)
    let first = geometry.first, last = geometry.last
    if right - column >= size.width + 2 * gap {
      let y = alignment == .centredOnFirstLine ? first.midY - size.height / 2 : first.minY - 6
      let top = min(max(gap, y), max(gap, view.height - size.height - gap))
      // In the margin the box is clear of the column wherever it is held on screen.
      return Spot(origin: CGPoint(x: column + gap, y: top), inMargin: true)
    }
    let x = min(max(gap, last.minX), max(gap, right - size.width - gap))
    let below = last.maxY + 6
    if below + size.height <= view.height - gap || first.minY - first.height - 6 - size.height < gap {
      return Spot(origin: CGPoint(x: x, y: below), inMargin: false)
    }
    // Above the line before the passage, leaving that line and the passage clear.
    let x0 = min(max(gap, first.minX), max(gap, right - size.width - gap))
    return Spot(origin: CGPoint(x: x0, y: first.minY - first.height - 6 - size.height), inMargin: false)
  }
}
