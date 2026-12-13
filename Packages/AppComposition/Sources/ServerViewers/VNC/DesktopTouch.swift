import CoreGraphics

/// Wait for movement or lift before committing a single finger to a click. This lets
/// a second finger start a scroll or secondary tap without clicking underneath it.
@MainActor
enum DesktopTouch {
    case idle
    case tap(CGPoint)
    case drag(CGPoint)
    case pair(origin: CGPoint, previous: CGFloat, scrolling: Bool)

    mutating func begin(_ points: [CGPoint], pointer: VNCPointer) {
        guard pointer.enabled else { return }
        switch (self, points.count) {
        case (.idle, 1): self = .tap(points[0])
        case (.idle, 2), (.tap, 2):
            let center = Self.center(points)
            self = .pair(origin: center, previous: center.y, scrolling: false)
        default: cancel(pointer)
        }
    }

    mutating func move(_ points: [CGPoint], in bounds: CGSize, pointer: VNCPointer) {
        guard pointer.enabled else { return cancel(pointer) }
        switch (self, points.count) {
        case (.tap(let origin), 1):
            let point = points[0]
            guard hypot(point.x - origin.x, point.y - origin.y) >= 3 else { return }
            pointer.press(origin, in: bounds)
            pointer.move(point, in: bounds)
            self = .drag(point)
        case (.drag, 1):
            pointer.move(points[0], in: bounds)
            self = .drag(points[0])
        case (.pair(let origin, let previous, let scrolling), 2):
            let point = Self.center(points)
            guard scrolling || hypot(point.x - origin.x, point.y - origin.y) >= 6 else { return }
            pointer.scroll((point.y - previous) / 32, at: origin, in: bounds)
            self = .pair(origin: origin, previous: point.y, scrolling: true)
        default: cancel(pointer)
        }
    }

    mutating func end(in bounds: CGSize, pointer: VNCPointer) {
        switch self {
        case .tap(let point):
            pointer.press(point, in: bounds)
            pointer.release(point, in: bounds)
        case .drag(let point): pointer.release(point, in: bounds)
        case .pair(let origin, _, false):
            pointer.press(origin, in: bounds, secondary: true)
            pointer.release(origin, in: bounds)
        default: break
        }
        cancel(pointer)
    }

    mutating func cancel(_ pointer: VNCPointer) {
        pointer.cancel()
        self = .idle
    }

    private static func center(_ points: [CGPoint]) -> CGPoint {
        CGPoint(x: (points[0].x + points[1].x) / 2, y: (points[0].y + points[1].y) / 2)
    }
}
