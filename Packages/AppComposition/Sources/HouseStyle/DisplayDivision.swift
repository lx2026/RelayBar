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

/// One uninterrupted region for controls, plus the opposite panel when usable.
/// The system has already included the clearance on both sides of the hinge.
public struct MobilePanes: Equatable {
    public let controls: CGRect
    public let opposite: CGRect?

    public init(size: CGSize, division: CGRect?, preferLeft: Bool = false) {
        // During a sheet transition the keyboard can temporarily consume the whole proposal.
        let bounds = CGRect(x: 0, y: 0, width: size.width.isFinite ? max(0, size.width) : 0,
                            height: size.height.isFinite ? max(0, size.height) : 0)
        guard let division, !division.intersection(bounds).isEmpty else {
            controls = bounds
            opposite = nil
            return
        }
        let book = division.height > division.width
        let edge: CGRectEdge = book ? .minXEdge : .minYEdge
        let fold = division.intersection(bounds)
        let first = bounds.divided(atDistance: book ? fold.minX : fold.minY, from: edge).slice
        let second = bounds.divided(atDistance: book ? fold.maxX : fold.maxY, from: edge).remainder
        let (preferred, other) = book && preferLeft ? (first, second) : (second, first)
        // A keyboard can leave very little space below the fold.
        if (preferred.width < 280 || preferred.height < 190)
            && other.width * other.height > preferred.width * preferred.height {
            controls = other
            opposite = nil
        } else {
            controls = preferred
            opposite = other.width >= 240 && other.height >= 155 ? other : nil
        }
    }
}

public extension EnvironmentValues {
    var mobileRailOnLeft: Bool {
        #if os(iOS)
        if #available(iOS 27.1, *), let edge = toolbarVerticalEdge {
            return edge == (layoutDirection == .leftToRight ? .leading : .trailing)
        }
        #endif
        return false
    }
}

public extension View {
    func inMobilePane(_ rect: CGRect) -> some View {
        frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
    }
}
