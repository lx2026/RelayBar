#if os(macOS)
import ApplicationServices
import Carbon.HIToolbox
import SwiftUI

/// Own a single, foreground-only system shortcut override. Ordinary key events still
/// reach the viewer through its first responder. No global keyboard listener is needed.
@MainActor
final class ScreenKeyCapture: ObservableObject {
    @Published private(set) var active = false
    weak var surface: VNCSurface.MouseSurface?
    private var restore: (() -> Void)?

    enum Failure: Error { case access, focus }

    func start() throws {
        guard AXIsProcessTrusted() else { throw Failure.access }
        guard let surface, let window = surface.window,
              window.makeFirstResponder(surface) else { throw Failure.focus }
        try begin(focused: surface.ownsKeyboard) {
            guard let token = PushSymbolicHotKeyMode(OptionBits(kHIHotKeyModeAllDisabledExceptUniversalAccess)) else {
                return nil
            }
            // AppKit normally dispatches Command equivalents to the application
            // menus before keyDown. Only route events from this exact window.
            guard let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak surface] event in
                guard let surface, surface.ownsKeyboard, surface.window === event.window,
                      surface.pointer.keyboard.capture.active else { return event }
                return surface.handleShortcut(event) ? nil : event
            }) else {
                PopSymbolicHotKeyMode(token)
                return nil
            }
            return {
                NSEvent.removeMonitor(monitor)
                PopSymbolicHotKeyMode(token)
            }
        }
    }

    func begin(focused: Bool, push: () -> (() -> Void)?) throws {
        guard !active else { return }
        guard focused, let pop = push() else { throw Failure.focus }
        restore = pop
        active = true
    }

    func release() {
        guard let pop = restore else { return }
        restore = nil
        pop()
        active = false
    }
}

struct SystemKeysButton: View {
    @ObservedObject var capture: ScreenKeyCapture
    @State private var problem: ScreenKeyCapture.Failure?

    var body: some View {
        Button {
            if capture.active { capture.release() }
            else {
                do { try capture.start() }
                catch { problem = error as? ScreenKeyCapture.Failure ?? .focus }
            }
        } label: {
            if capture.active {
                Label("⌃⌥Esc", systemImage: "keyboard.fill").foregroundStyle(.tint)
                    .padding(.horizontal, 8).frame(height: 26).background(.tint.opacity(0.12), in: Capsule())
            } else {
                Label("Send system shortcuts", systemImage: "keyboard").labelStyle(.iconOnly)
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }
        }
        .fixedSize()
        .accessibilityLabel(capture.active ? "Release system shortcuts" : "Send system shortcuts")
        .accessibilityValue(capture.active ? "On. Control Option Escape to release." : "Off")
        .help(capture.active ? "Shortcuts go to the remote desktop. Press ⌃⌥Esc to release."
                             : "Send system shortcuts to the remote desktop")
        .alert(problem == .access ? "Allow system shortcuts" : "Click the remote desktop",
               isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            if problem == .access {
                Button("Open Accessibility Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if problem == .access {
                Text("Allow RelayBar in Accessibility, then turn on the keyboard button again. You can always use ••• → Send Shortcut without permission.")
            } else {
                Text("Turn on Control and click the desktop before sending shortcuts.")
            }
        }
    }
}
#endif
