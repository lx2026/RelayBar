import SwiftUI

/// Remote resizing is a session choice. Local zoom never writes to the connection.
@MainActor
final class VNCResolution: ObservableObject {
    enum Mode: Equatable {
        case server, automatic, retina, fixed(VNCSize)
    }

    @Published private(set) var mode = Mode.server
    @Published private(set) var current: VNCSize?
    @Published private(set) var screen: VNCScreen?
    @Published private(set) var pending: VNCSize?
    @Published var notice: String?
    private var viewport = CGSize.zero
    private var scale: CGFloat = 1
    private var debounce: Task<Void, Never>?
    private var timeout: Task<Void, Never>?
    private let send: (Data) -> Void

    init(send: @escaping (Data) -> Void) { self.send = send }

    func target(for choice: Mode) -> VNCSize? {
        switch choice {
        case .server: nil
        case .automatic: VNCSize.fitting(viewport, scale: 1)
        case .retina: VNCSize.fitting(viewport, scale: scale)
        case .fixed(let size): size
        }
    }

    func measure(_ size: CGSize, scale: CGFloat) {
        guard size != viewport || self.scale != scale else { return }
        viewport = size
        self.scale = scale
        guard mode == .automatic || mode == .retina else { return }
        debounce?.cancel()
        debounce = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            self?.debounce = nil
            self?.submit()
        }
    }

    func choose(_ choice: Mode) {
        guard choice == .server || screen != nil else { return }
        debounce?.cancel()
        debounce = nil
        mode = choice
        notice = nil
        submit()
    }

    private func submit() {
        guard pending == nil, debounce == nil, let screen,
              let size = target(for: mode), size != current else { return }
        pending = size
        send(screen.request(size))
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            self?.expire()
        }
    }

    func expire() {
        guard pending != nil else { return }
        // An unanswered request has no sequence number. Do not overlap it with a retry.
        screen = nil
        stop("No resize confirmation. Keeping the server’s resolution.")
    }

    private func stop(_ message: String?) {
        timeout?.cancel()
        pending = nil
        choose(.server)
        notice = message
    }

    func receivedFrame(_ size: VNCSize) {
        if current != size { current = size }
    }

    func receive(_ change: VNCLayout) {
        switch change {
        case .legacy:
            screen = nil
            stop(nil)
        case .refused(4):
            // The host forwarded the request to another system. Wait for its layout notification.
            break
        case .refused:
            stop("The server declined resizing. You can still zoom locally.")
        case .changed(let size, let next, let reason):
            let changed = current != size || screen != next
            current = size
            screen = next
            guard next != nil else {
                stop(mode == .server ? nil : "This screen layout supports local zoom only.")
                return
            }
            if reason == 2 {
                stop("Another viewer resized this desktop. Following the server.")
            } else if let pending, reason == 1 || pending == size {
                guard pending == size else {
                    stop("The server chose a different resolution.")
                    return
                }
                timeout?.cancel()
                self.pending = nil
                // A drag may have settled at another size while this request was in flight.
                submit()
            } else if changed && mode != .server && pending == nil {
                stop("The desktop changed on the server. Automatic resizing stopped.")
            }
        }
    }

    func finish() {
        screen = nil
        stop(nil)
    }
}
