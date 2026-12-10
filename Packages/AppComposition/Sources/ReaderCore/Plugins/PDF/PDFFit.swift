import CoreGraphics
import PDFKit

/// How a reader's PDF view sizes its pages, the same in both apps: each PDF opens fitted to the width of its column,
/// and a change of the column's width fits it again unless the person has zoomed this document. Zoom runs from a
/// quarter of the fitted scale to eight times actual size (or the fitted scale, if that is larger). On the Mac the
/// paper around the pages is given in points on screen at the fitted scale (`Margins`); PDFKit keeps margins in the
/// page's own units, so they grow and shrink with the person's zoom as the pages do.
@MainActor public final class PDFFit {
  /// Paper at the sides, between pages and above the first page, in points on screen.
  public struct Margins: Equatable, Sendable {
    public var side: CGFloat
    public var gap: CGFloat
    public var top: CGFloat
    public init(side: CGFloat, gap: CGFloat, top: CGFloat) { self.side = side; self.gap = gap; self.top = top }
    /// RelayBar's: 20 points at the sides and between pages, 16 above the first page.
    public static let reader = Margins(side: 20, gap: 20, top: 16)
  }

  /// The smallest zoom as a share of the fitted scale, and the largest as a multiple of actual size.
  public static let smallestOfFit: CGFloat = 0.25
  public static let largest: CGFloat = 8
  /// How many pages are measured for the widest; a long PDF's later pages are rarely wider than its first ones.
  static let measuredPages = 64

  /// Nil keeps PDFKit's own paper around the pages.
  public let margins: Margins?
  /// The scale last fitted, until another document replaces it.
  public private(set) var fitted: CGFloat?

  public init(margins: Margins?) { self.margins = margins }

  /// True when the person has zoomed this document away from its fitted scale.
  public func isZoomed(_ view: PDFView) -> Bool {
    guard let fitted else { return false }
    return abs(view.scaleFactor - fitted) > fitted * 0.001
  }

  /// A new document: forget the zoom of the one before and fit this one to `width`.
  @discardableResult public func reset(_ view: PDFView, width: CGFloat) -> Bool {
    fitted = nil
    return fit(view, width: width)
  }

  /// Fits the pages to `width` unless the person has zoomed this document. False with no document or no width yet.
  @discardableResult public func refit(_ view: PDFView, width: CGFloat) -> Bool {
    guard !isZoomed(view) else { return true }
    return fit(view, width: width)
  }

  private func fit(_ view: PDFView, width: CGFloat) -> Bool {
    view.autoScales = false
    guard let document = view.document, width > 1, let page = Self.widestPage(document, box: view.displayBox),
          page > 0 else { fitted = nil; return false }
    let scale: CGFloat
    if let margins {
      scale = max(width - 2 * margins.side, 1) / page
      // PDFKit draws its margins at the view's scale; these give the points asked for at the fitted scale. The gap
      // between pages is the bottom margin of one and the top margin of the next.
      let top = margins.top / scale
      view.pageBreakMargins = PDFEdgeInsets(top: top, left: margins.side / scale,
                                            bottom: max(margins.gap / scale - top, 0), right: margins.side / scale)
    } else {
      let insets = view.pageBreakMargins
      scale = width / (page + insets.left + insets.right)
    }
    view.minScaleFactor = scale * Self.smallestOfFit
    view.maxScaleFactor = max(Self.largest, scale)
    view.scaleFactor = scale
    fitted = scale
    return true
  }

  /// The width of the widest of the first pages as shown, turned as each page is turned.
  static func widestPage(_ document: PDFDocument, box: PDFDisplayBox) -> CGFloat? {
    let count = min(document.pageCount, measuredPages)
    guard count > 0 else { return nil }
    return (0..<count).compactMap { document.page(at: $0) }.map { page -> CGFloat in
      let bounds = page.bounds(for: box)
      return page.rotation % 180 == 0 ? bounds.width : bounds.height
    }.max()
  }
}

#if canImport(AppKit)
  public typealias PDFEdgeInsets = NSEdgeInsets
#else
  public typealias PDFEdgeInsets = UIEdgeInsets
#endif
