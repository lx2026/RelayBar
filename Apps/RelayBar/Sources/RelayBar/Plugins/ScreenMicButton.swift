import AppKit
import SwiftUI

struct ScreenMicButton: View {
    let host: String
    let user: String?
    let localToHost: Bool
    let socket: @MainActor () -> URL?
    @StateObject var session = ScreenMicSession()
    @State private var details = false
    private var muted: Bool { session.phase == .muted }
    private var recording: Bool { session.phase == .sending || session.phase == .live }

    var body: some View {
        HStack(spacing: 2) {
            Button { details.toggle() } label: {
                if session.phase == .checking || session.phase == .authorizing {
                    ProgressView().controlSize(.small).frame(width: 28, height: 28)
                } else {
                    Image(systemName: recording ? "mic.fill" : muted ? "mic.slash.fill" : "mic.slash")
                        .foregroundStyle(recording ? Color.orange : .primary)
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
            }
            .accessibilityLabel("Microphone")
            .accessibilityValue(session.phase.title)
            .help(session.phase.title + " · " + host)
            .popover(isPresented: $details) { setup.buttonStyle(.automatic) }
            if session.phase.isOpen {
                Button { session.stop() } label: {
                    Image(systemName: "stop.fill").frame(width: 28, height: 28).contentShape(Rectangle())
                }.accessibilityLabel("Stop microphone").help("Stop microphone")
            }
        }
        .padding(.horizontal, 4)
        .background(recording ? Color.orange.opacity(0.12) : session.phase.isOpen ? Color.secondary.opacity(0.1) : .clear,
                    in: Capsule())
        .fixedSize()
        .onChange(of: session.phase) { _, phase in
            if case .failed = phase { details = true }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in
            session.stop()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidResignActiveNotification)) { _ in
            session.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willHideNotification)) { _ in
            session.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            session.stop()
        }
        .onDisappear { session.stop() }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(session.phase.title, systemImage: recording ? "mic.fill" : "mic.slash").font(.headline)
            Text(verbatim: [user, host].compactMap { $0 }.joined(separator: " · "))
                .lineLimit(2).truncationMode(.middle).foregroundStyle(.secondary)
            if !localToHost {
                Text("Microphone forwarding needs Screen Sharing on the SSH host. This forward points to another machine.")
            } else if let user {
                if case .failed(let failure) = session.phase {
                    Text(failure.localizedDescription).foregroundStyle(.secondary)
                    if failure == .permission {
                        Button("Open Microphone Settings") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                } else if !session.phase.isOpen {
                    Text("Send this Mac’s microphone over SSH. The remote Mac needs this version of RelayBar in Applications and BlackHole 2ch.")
                }
                if session.phase == .live || muted || !session.phase.isOpen {
                    Text("Choose BlackHole 2ch as the microphone in the remote app.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                HStack {
                    if session.phase.isOpen {
                        if recording || muted {
                            Button(muted ? "Unmute" : "Mute") { session.toggleMute() }
                        }
                        Spacer()
                        Button("Stop Microphone") { session.stop() }
                    } else {
                        Text("Stops on disconnect").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Start Microphone") {
                            session.start(user: user) {
                                guard let socket = socket() else { throw MicFailure.tunnel }
                                return try SSHMicChannel(socket: socket)
                            }
                        }.buttonStyle(.borderedProminent)
                    }
                }
            } else {
                Text("Connect with Mac User to send your microphone. Use the same account for SSH and Screen Sharing.")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(16).frame(width: 325, alignment: .leading)
    }
}
