import SwiftUI

/// The active fold and its margins, in the receiving view’s coordinates.
public extension GeometryProxy {
  var activeDivision: CGRect? {
    #if os(iOS)
      if #available(iOS 27.1, *), let fold = reservedRegions(kind: .division).first {
        let region = fold.frame
        return CGRect(x: region.minX - fold.margins.leading, y: region.minY - fold.margins.top,
                      width: region.width + fold.margins.leading + fold.margins.trailing,
                      height: region.height + fold.margins.top + fold.margins.bottom)
      }
    #endif
    return nil
  }
}
