import SwiftUI

/// All measurements are in viewer points except for the remote framebuffer's pixel size.
struct VNCViewport: Equatable {
    enum Zoom: Equatable { case fit, native, relative(CGFloat) }
    var zoom = Zoom.fit
    var offset = CGSize.zero
    var bounds = CGSize.zero
    var pixels = CGSize.zero
    var displayScale: CGFloat = 1

    private var fit: CGFloat {
        guard pixels.width > 0, pixels.height > 0, bounds.width > 0, bounds.height > 0 else { return 1 }
        return min(bounds.width / pixels.width, bounds.height / pixels.height)
    }

    var scale: CGFloat {
        switch zoom {
        case .fit: fit
        case .native: 1 / displayScale
        case .relative(let factor): fit * factor
        }
    }

    var rect: CGRect {
        let size = CGSize(width: pixels.width * scale, height: pixels.height * scale)
        func origin(_ space: CGFloat, _ displacement: CGFloat) -> CGFloat {
            let value = space >= 0 ? space / 2 : min(0, max(space, space / 2 + displacement))
            return (value * displayScale).rounded() / displayScale
        }
        return CGRect(x: origin(bounds.width - size.width, offset.width),
                      y: origin(bounds.height - size.height, offset.height),
                      width: size.width, height: size.height)
    }

    mutating func reset(_ choice: Zoom) {
        zoom = choice
        offset = .zero
    }

    mutating func pan(_ translation: CGSize) {
        let image = rect
        func limit(_ value: CGFloat, _ overflow: CGFloat) -> CGFloat {
            guard overflow > 0 else { return 0 }
            return min(overflow / 2, max(-overflow / 2, value))
        }
        offset = CGSize(width: limit(image.midX + translation.width - bounds.width / 2, image.width - bounds.width),
                        height: limit(image.midY + translation.height - bounds.height / 2, image.height - bounds.height))
    }

    mutating func magnify(_ factor: CGFloat, around anchor: UnitPoint = .center) {
        guard factor.isFinite, factor > 0 else { return }
        let old = rect
        let initial = scale
        let relative = min(max(8, 4 / (displayScale * fit)), initial * factor / fit)
        if initial < fit && relative < 1 {
            zoom = .relative(max(relative, 1 / (displayScale * fit)))
        } else if relative <= 1 {
            return reset(.fit)
        } else {
            zoom = .relative(relative)
        }
        let ratio = scale / initial
        let x = bounds.width * anchor.x, y = bounds.height * anchor.y
        offset = .zero
        pan(CGSize(width: (old.midX - x) * ratio + x - bounds.width / 2,
                   height: (old.midY - y) * ratio + y - bounds.height / 2))
    }
}

/// Only this leaf observes incoming pixels. Stream traffic does not rebuild the toolbar or settings.
@MainActor
final class VNCFrames: ObservableObject {
    @Published var image: CGImage?
}

struct VNCDesktop: View {
    @ObservedObject var frames: VNCFrames
    @ObservedObject var pointer: VNCPointer
    @Binding var viewport: VNCViewport
    @Environment(\.displayScale) private var scale
    @GestureState private var drag = CGSize.zero
    @GestureState private var pinch: MagnifyGesture.Value?

    var body: some View {
        GeometryReader { geometry in
            if let image = frames.image {
                let pixels = CGSize(width: image.width, height: image.height)
                let area = layout(geometry.size, pixels: pixels)
                let rect = area.rect
                Image(decorative: image, scale: 1).resizable()
                    .interpolation(area.zoom == .native ? .none : .medium)
                    .frame(width: rect.width, height: rect.height)
                    .overlay { VNCInputOverlay(pointer: pointer) }
                    #if os(iOS)
                    .overlay { VNCCursor(trackpad: pointer.trackpad, pixels: pixels) }
                    #endif
                    .position(x: rect.midX, y: rect.midY)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Remote desktop")
                    .accessibilityValue("\(String(image.width)) × \(String(image.height)), \(String(Int((area.scale * scale * 100).rounded())))%")
                    .onChange(of: geometry.size, initial: true) { _, value in measure(value, pixels: pixels) }
                    .onChange(of: scale) { _, _ in measure(geometry.size, pixels: pixels) }
                    .onChange(of: pixels) { _, _ in measure(geometry.size, pixels: pixels) }
                if !pointer.enabled {
                    Color.clear.contentShape(Rectangle()).accessibilityHidden(true)
                        .gesture(MagnifyGesture()
                            .updating($pinch) { value, state, _ in state = value }
                            .onEnded { viewport.magnify($0.magnification, around: $0.startAnchor) }
                            .exclusively(before: DragGesture()
                                .updating($drag) { value, state, _ in state = value.translation }
                                .onEnded { viewport.pan($0.translation) }))
                }
            }
        }.clipped()
    }

    private func layout(_ size: CGSize, pixels: CGSize) -> VNCViewport {
        var result = viewport
        result.bounds = size
        result.displayScale = scale
        if result.pixels != pixels {
            result.pixels = pixels
            result.offset = .zero
        }
        if let pinch { result.magnify(pinch.magnification, around: pinch.startAnchor) }
        else if drag != .zero { result.pan(drag) }
        return result
    }

    private func measure(_ size: CGSize, pixels: CGSize) {
        if viewport.pixels != pixels { viewport.offset = .zero }
        viewport.bounds = size
        viewport.displayScale = scale
        viewport.pixels = pixels
        #if os(iOS)
        // The keyboard and input strip temporarily reduce the visible area.
        // They must not resize the server and turn off Control mid-keystroke.
        guard !pointer.enabled else { return }
        #endif
        pointer.resolution.measure(size, scale: scale)
    }
}
