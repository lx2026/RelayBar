import Composition
import HouseStyle
import SwiftUI

public extension Plugin {
    static let vnc = Plugin(builtIn: "vnc", parts: [
        ServerViewer(id: "vnc", title: "VNC", symbol: "display") { connection in
            AnyView(VNCView(connection: connection))
        }
    ])
}

/// Only the latest attempt may publish an image or a failure. Closing the view cancels
/// its task, including a read waiting indefinitely for the next desktop change.
@MainActor
final class VNCMonitor: ObservableObject {
    private(set) var pointer = VNCPointer()
    @Published private(set) var attempt: UUID?
    let frames = VNCFrames()
    @Published private(set) var ready = false
    @Published private(set) var issue: String?

    func start() {
        pointer = VNCPointer()
        issue = nil
        attempt = UUID()
    }

    func stop(_ message: String? = nil) {
        pointer.finish()
        attempt = nil
        frames.image = nil
        ready = false
        issue = message
    }

    func run(_ connection: ServerConnection, port: UInt16, password: String, id: UUID) async {
        guard id == attempt else { return }
        let pointer = pointer
        do {
            try await connection.open(port) { stream in
                try await pointer.run(stream, password: password) { image in
                    try Task.checkCancellation()
                    try await self.present(image, id: id)
                }
            }
            if id == attempt { stop() }
        } catch {
            guard id == attempt, !Task.isCancelled else { return }
            stop((error as? VNCError)?.errorDescription
                 ?? "Unable to reach the VNC server. Check the SSH connection and port.")
        }
    }

    private func present(_ image: CGImage, id: UUID) throws {
        guard attempt == id else { throw CancellationError() }
        pointer.setSize(CGSize(width: image.width, height: image.height))
        frames.image = image
        if !ready { ready = true }
    }
}

private struct VNCView: View {
    let connection: ServerConnection
    @StateObject private var monitor = VNCMonitor()
    @State private var viewport = VNCViewport()
    @State private var portText = "5900"
    @State private var password = ""
    private var port: UInt16? { connection.fixedPort ?? UInt16(portText) }

    var body: some View {
        let attempt = monitor.attempt
        VStack(spacing: 0) {
            if let attempt {
                #if os(macOS)
                HStack {
                    VNCControlSwitch(pointer: monitor.pointer, ready: monitor.ready)
                    VNCEditing(pointer: monitor.pointer)
                    VNCGestureHelp()
                    VNCDisplayMenu(resolution: monitor.pointer.resolution, viewport: $viewport).disabled(!monitor.ready)
                    Spacer(minLength: 0)
                    Button("Disconnect", systemImage: "power", role: .destructive, action: disconnect)
                        .labelStyle(.iconOnly).help("Disconnect")
                }.padding(.horizontal, 12).frame(minHeight: 48)
                #endif
                ZStack {
                    Color.black
                    if monitor.ready {
                        #if os(iOS)
                        VNCPhoneDesktop(frames: monitor.frames, pointer: monitor.pointer,
                                        keyboard: monitor.pointer.keyboard, viewport: $viewport)
                        #else
                        VNCDesktop(frames: monitor.frames, pointer: monitor.pointer, viewport: $viewport)
                        #endif
                    } else {
                        ProgressView("Connecting…").tint(.white).foregroundStyle(.white)
                            .task {
                                try? await Task.sleep(for: .seconds(20))
                                if !Task.isCancelled, monitor.attempt == attempt, !monitor.ready {
                                    monitor.stop("The server didn’t send a desktop. Check the VNC port and try again.")
                                }
                            }
                    }
                }
                .overlay(alignment: .top) { VNCInputNotice(keyboard: monitor.pointer.keyboard) }
                #if os(iOS)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        VNCControlSwitch(pointer: monitor.pointer, ready: monitor.ready)
                    }
                    ToolbarItem {
                        VNCDisplayMenu(resolution: monitor.pointer.resolution, viewport: $viewport)
                            .disabled(!monitor.ready)
                    }
                    ToolbarItem {
                        Button("Disconnect", systemImage: "power", role: .destructive, action: disconnect)
                    }
                }
                #endif
            } else {
                #if os(iOS)
                GeometryReader { geometry in
                    // Keep a single form mounted as the hinge or keyboard moves.
                    let division = geometry.activeDivision
                    let across = division.map { $0.height > $0.width } ?? false
                    let fold = division.flatMap { region in
                        let room = across ? geometry.size.width - region.maxX : geometry.size.height - region.maxY
                        return room >= 180 ? region : nil
                    }
                    ZStack(alignment: .topLeading) {
                        if let fold {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 16) { introduction }
                                    .frame(maxWidth: 390, alignment: .leading).padding(24)
                            }
                            .frame(width: across ? max(0, fold.minX) : nil,
                                   height: across ? nil : max(0, fold.minY))
                        }
                        login(showIntroduction: fold == nil)
                            .padding(.leading, across ? fold?.maxX ?? 0 : 0)
                            .padding(.top, across ? 0 : fold?.maxY ?? 0)
                    }
                }
                #else
                login(showIntroduction: true)
                #endif
            }
        }
        .background(HouseColor.paper)
        .task(id: attempt) {
            guard let attempt, let port else { return }
            let submitted = password
            password = ""
            await monitor.run(connection, port: port, password: submitted, id: attempt)
        }
        .onDisappear {
            password = ""
            monitor.stop()
        }
    }

    @ViewBuilder private var introduction: some View {
        Label { Text("VNC desktop") } icon: { LibraryIcon("display", size: 25) }.font(.title2.bold())
        Text(connection.host).font(.headline).textSelection(.enabled)
        Text("Starts in view-only mode. Turn on Control to click, type and transfer text.")
            .foregroundStyle(HouseColor.muted)
    }

    private func login(showIntroduction: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if showIntroduction { introduction }
                if let fixed = connection.fixedPort {
                    Text("Local port \(String(fixed))").monospacedDigit()
                } else {
                    TextField("VNC port", text: $portText)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                        .accessibilityLabel("VNC port")
                }
                SecureField("VNC password (if required)", text: $password)
                    .onSubmit(connect)
                    .onChange(of: portText) { _, _ in password = "" }
                if let issue = monitor.issue {
                    Label(issue, systemImage: "exclamationmark.circle").font(.callout)
                }
                Button(action: connect) {
                    Text(monitor.issue == nil ? "Connect" : "Try again").frame(maxWidth: .infinity)
                }
                #if os(iOS)
                .buttonStyle(.glassProminent)
                .tint(HouseColor.button)
                .foregroundStyle(HouseColor.buttonText)
                #else
                .buttonStyle(.borderedProminent)
                #endif
                .controlSize(.large)
                .disabled((port ?? 0) == 0)
            }
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: 390).padding(24).frame(maxWidth: .infinity)
        }
    }

    private func disconnect() {
        if !monitor.ready { monitor.stop() }
        else { monitor.pointer.finish() }
    }

    private func connect() {
        guard monitor.attempt == nil, let port, port > 0 else { return }
        viewport = VNCViewport()
        monitor.start()
    }
}
