import SwiftUI

private struct MobileFont: ViewModifier {
  #if os(macOS)
    @Environment(\.dynamicTypeSize) var typeSize
    let base: CGFloat
    // macOS does not scale ScaledMetric with the iOS content size category.
    // Match the iOS Body point sizes for the gallery sizes.
    var points: CGFloat {
      switch typeSize {
      case .xxxLarge: base * 23 / 17
      case .xSmall: base * 14 / 17
      case .accessibility5: base * 53 / 17
      default: base
      }
    }
  #else
    @ScaledMetric var points: CGFloat
  #endif
  var weight: Font.Weight
  init(_ points: CGFloat, _ weight: Font.Weight) {
    #if os(macOS)
      base = points
    #else
      _points = ScaledMetric(wrappedValue: points, relativeTo: .body)
    #endif
    self.weight = weight
  }
  func body(content: Content) -> some View { content.font(.system(size: points, weight: weight)) }
}
extension View {
  public func mobileFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View {
    modifier(MobileFont(size, weight)).dynamicTypeSize(
      ...(size >= 22 ? DynamicTypeSize.xxxLarge : .accessibility5))
  }
}
