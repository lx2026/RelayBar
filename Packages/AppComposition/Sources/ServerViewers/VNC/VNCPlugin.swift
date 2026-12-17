import Composition
import HouseStyle
import SwiftUI

private let screenTitle = "Screen"

public extension Plugin {
    static let vnc = Plugin(builtIn: "vnc", parts: [
        ServerViewer(id: "vnc", title: screenTitle, symbol: "display", serviceName: "Screen Sharing",
                     desktopPorts: 5900...5999, startsTunnel: true, hasMacLogin: true) { connection in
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
    private(set) var requiresMacUser = false
    @Published var storageFailed = false

    func clearIssue() {
        issue = nil
        requiresMacUser = false
    }

    func start() {
        pointer = VNCPointer()
        issue = nil
        requiresMacUser = false
        attempt = UUID()
    }

    func stop(_ message: String? = nil) {
        pointer.finish()
        attempt = nil
        frames.image = nil
        ready = false
        issue = message
    }

    func run(_ connection: ServerConnection, port: UInt16, password: String, macUser: String? = nil, id: UUID,
             store: (any VNCLoginStore)? = nil, remember: Bool = false,
             screenStore: (any ScreenLoginStore)? = nil, useSaved: Bool = false) async {
        guard id == attempt else { return }
        let pointer = pointer
        let account = ScreenAccount(username: macUser)
        let credentials = screenStore ?? store?.login(at: port)
        do {
            try await connection.open(port) { stream in
                try Task.checkCancellation()
                let secret: String
                if useSaved {
                    guard let credentials, await self.attempt == id,
                          let saved = try? await credentials.password(for: account)
                    else { throw VNCError.savedLoginUnavailable }
                    secret = saved
                } else {
                    secret = password
                }
                try Task.checkCancellation()
                try await pointer.run(stream, password: secret, macUser: macUser) { image in
                    try Task.checkCancellation()
                    try await self.present(image, id: id) {
                        // Saving is opt-in per attempt. Only the explicit Forget action removes an entry.
                        guard remember, !useSaved else { return }
                        if pointer.usedPassword {
                            try credentials?.save(secret, for: account)
                        } else if !account.macUser {
                            try store?.rememberPort(port)
                        }
                    }
                }
            }
            if id == attempt { stop() }
        } catch {
            guard id == attempt, !Task.isCancelled else { return }
            requiresMacUser = (error as? VNCError) == .macUserRequired
            stop((error as? VNCError)?.errorDescription
                 ?? "Unable to reach the VNC server. Check the SSH connection and port.")
        }
    }

    private func present(_ image: CGImage, id: UUID, firstFrame: @MainActor () throws -> Void) throws {
        guard attempt == id, !Task.isCancelled else { throw CancellationError() }
        pointer.setSize(CGSize(width: image.width, height: image.height))
        frames.image = image
        if !ready {
            ready = true
            do { try firstFrame() } catch { storageFailed = true }
        }
    }
}

#if os(macOS)
struct VNCSessionBar: View {
    let pointer: VNCPointer
    let ready: Bool
    @Binding var viewport: VNCViewport
    let microphone: AnyView?
    let disconnect: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            VNCControlSwitch(pointer: pointer, ready: ready)
            VNCEditing(pointer: pointer)
            VNCDisplayMenu(resolution: pointer.resolution, viewport: $viewport).disabled(!ready)
            Spacer(minLength: 0)
            if ready, let microphone {
                microphone
                Divider().frame(height: 16)
            }
            Button("Disconnect", systemImage: "power", role: .destructive, action: disconnect)
                .labelStyle(.iconOnly).help("Disconnect")
                .frame(minWidth: 28, minHeight: 28)
        }
        .buttonStyle(.borderless)
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .padding(.horizontal, 12).frame(minHeight: 48)
    }
}
#endif

private struct VNCView: View {
    let connection: ServerConnection
    @StateObject private var monitor = VNCMonitor()
    @State private var viewport = VNCViewport()
    @Environment(\.vncLoginStore) private var store
    @Environment(\.screenLoginStore) private var screenStore
    @State private var form = VNCLoginForm()
    @Environment(\.screenSessionActive) private var sessionActive
    #if os(iOS)
    @Environment(\.screenDraft) private var screenDraft
    #endif
    #if os(macOS)
    @Environment(\.screenLogin) private var screen
    @State private var initialized = false
    #endif
    private var port: UInt16? { connection.fixedPort ?? UInt16(form.portText) }

    var body: some View {
        let attempt = monitor.attempt
        VStack(spacing: 0) {
            if let attempt {
                #if os(macOS)
                VNCSessionBar(pointer: monitor.pointer, ready: monitor.ready, viewport: $viewport,
                              microphone: monitor.ready ? screen?.microphone?(form.account) : nil,
                              disconnect: disconnect)
                    .id(attempt)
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
                    ToolbarItem(placement: .cancellationAction) {
                        if monitor.ready {
                            MobileDesktopExit(host: connection.host, usesSSH: !connection.isSampleDesktop,
                                              disconnect: disconnect)
                        } else {
                            MobileCancelButton("Cancel connection", action: disconnect)
                        }
                    }
                    if monitor.ready {
                        ToolbarItemGroup(placement: .topBarTrailing) {
                            VNCDisplayMenu(resolution: monitor.pointer.resolution, viewport: $viewport)
                            VNCControlSwitch(pointer: monitor.pointer, ready: true)
                        }
                    }
                }
                #endif
            } else {
                #if os(iOS)
                MobileScreenSignIn(connection: connection, monitor: monitor, form: $form, connect: connect)
                    .onAppear {
                        if !connection.isSampleDesktop {
                            form.openMobile(store, suggestedUser: connection.suggestedUsername ?? "",
                                            restoring: screenDraft?.wrappedValue, retrying: monitor.issue != nil,
                                            requiresMacUser: monitor.requiresMacUser)
                        }
                    }
                #else
                if let screen { screenForm(screen) }
                else { login }
                #endif
            }
        }
        #if os(iOS)
        .background(attempt == nil ? HouseColor.paper : Color.black)
        #else
        .background(HouseColor.paper)
        #endif
        .task(id: attempt) {
            guard let attempt, let port else { return }
            let account = form.account
            let submitted = form.password
            let useSaved = form.useSaved
            form.password = ""
            await monitor.run(connection, port: port, password: submitted, macUser: account, id: attempt,
                              store: store, remember: form.remember, screenStore: screenStore, useSaved: useSaved)
        }
        .alert("Couldn’t update Keychain", isPresented: $monitor.storageFailed) {
            Button("OK") {}
        } message: {
            Text("Your desktop is connected. The saved login could not be changed.")
        }
        .onChange(of: attempt != nil) { _, active in sessionActive?.wrappedValue = active }
        #if os(iOS)
        .onChange(of: form.draft) { _, next in screenDraft?.wrappedValue = next }
        #endif
        .onDisappear {
            if monitor.attempt != nil { sessionActive?.wrappedValue = false }
            form.password = ""
            monitor.stop()
        }
    }

    #if os(macOS)
    private func screenForm(_ screen: ScreenLogin) -> some View {
        ScreenSignIn(screen: screen, connection: connection, monitor: monitor, form: $form, connect: connect)
            .onAppear {
                if !initialized || monitor.requiresMacUser {
                    form.selectMacUser(screen.macUser || monitor.requiresMacUser, suggestedUser: connection.suggestedUsername ?? "")
                    form.remember = true
                    if monitor.requiresMacUser { screen.chooseLogin(true) }
                    initialized = true
                }
                if let screenStore { form.openScreen(screenStore, retrying: monitor.issue != nil) }
            }
    }

    private var introduction: some View {
        Group {
            Label { Text(screenTitle) } icon: { LibraryIcon("display", size: 25) }.font(.title2.bold())
            Text(connection.host).font(.headline).textSelection(.enabled)
            Text("Starts in view-only mode. Turn on Control to click, type and transfer text.")
                .foregroundStyle(HouseColor.muted)
        }
    }

    private var usernameField: some View {
        TextField("Mac username", text: $form.username)
            .accessibilityLabel("Mac username")
            .autocorrectionDisabled()
    }

    private var signInMethod: some View {
        Picker("Sign in with", selection: Binding(
            get: { form.macUser },
            set: { form.selectMacUser($0, suggestedUser: connection.suggestedUsername ?? "") }
        )) {
            Text("VNC password").tag(false)
            Text("Mac User").tag(true)
        }.pickerStyle(.segmented).labelsHidden()
    }

    private var login: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                introduction
                signInMethod
                if form.macUser && !monitor.requiresMacUser {
                    Text("Use an account allowed to share this Mac’s screen.")
                        .font(.callout).foregroundStyle(HouseColor.muted)
                }
                if let fixed = connection.fixedPort {
                    if let destination = connection.forwardedTo {
                        Text("Local port \(String(fixed)) → \(destination)").monospacedDigit()
                    } else {
                        Text("Local port \(String(fixed))").monospacedDigit()
                    }
                } else {
                    TextField("VNC port", text: $form.portText).accessibilityLabel("VNC port")
                }
                if connection.startsTunnelOnConnect {
                    Text("Connect starts the SSH tunnel if needed. It stays on after you disconnect.")
                        .font(.callout).foregroundStyle(HouseColor.muted)
                }
                if form.macUser { usernameField }
                SecureField(form.macUser ? "Mac password" : "VNC password (if required)", text: $form.password)
                    .accessibilityLabel(form.macUser ? "Mac password" : "VNC password")
                    .onSubmit(connect)
                if form.macUser && !form.valid && !form.username.isEmpty && !form.password.isEmpty {
                    Text(VNCError.macCredentials.localizedDescription).font(.callout)
                } else if let issue = monitor.issue {
                    Label(issue, systemImage: "exclamationmark.circle").font(.callout)
                }
                Button(action: connect) {
                    Text(monitor.issue == nil ? "Connect" : "Try again").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled((port ?? 0) == 0 || !form.valid)
            }
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: 390).padding(24).frame(maxWidth: .infinity)
            .onAppear {
                if monitor.requiresMacUser {
                    form.selectMacUser(true, suggestedUser: connection.suggestedUsername ?? "")
                }
            }
        }
    }
    #endif

    private func disconnect() {
        if !monitor.ready { monitor.stop() }
        else { monitor.pointer.finish() }
    }

    private func connect() {
        guard monitor.attempt == nil, form.valid, let port, port > 0 else { return }
        viewport = VNCViewport()
        monitor.start()
    }
}
