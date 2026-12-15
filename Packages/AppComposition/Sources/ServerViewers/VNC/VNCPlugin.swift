import Composition
import HouseStyle
import SwiftUI

#if os(macOS)
private let screenTitle = "Screen"
#else
private let screenTitle = "VNC"
#endif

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
        do {
            try await connection.open(port) { stream in
                try Task.checkCancellation()
                let secret: String
                if useSaved {
                    guard let screenStore, await self.attempt == id,
                          let saved = try? await screenStore.password(for: account)
                    else { throw VNCError.savedLoginUnavailable }
                    secret = saved
                } else {
                    secret = password
                }
                try Task.checkCancellation()
                try await pointer.run(stream, password: secret, macUser: macUser) { image in
                    try Task.checkCancellation()
                    try await self.present(image, id: id) {
                        if let screenStore {
                            // An unchecked replacement is a one-time login. Only Forget removes a password.
                            if remember && pointer.usedPassword && !useSaved {
                                try screenStore.save(secret, for: account)
                            }
                            return
                        }
                        guard let store, macUser == nil else { return }
                        if remember {
                            try store.remember(port: port, password: pointer.usedPassword ? password : nil)
                        } else {
                            try store.forget(port: port)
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

private struct VNCView: View {
    let connection: ServerConnection
    @StateObject private var monitor = VNCMonitor()
    @State private var viewport = VNCViewport()
    @Environment(\.vncLoginStore) private var store
    @Environment(\.screenLoginStore) private var screenStore
    @State private var form = VNCLoginForm()
    #if os(iOS)
    @State private var portSelection: TextSelection?
    @FocusState private var portFocused: Bool
    #endif
    #if os(macOS)
    @Environment(\.screenLogin) private var screen
    @Environment(\.screenSessionActive) private var sessionActive
    @State private var initialized = false
    #endif
    private var port: UInt16? { connection.fixedPort ?? UInt16(form.portText) }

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
                if let screen { screenForm(screen) }
                else { login(showIntroduction: true) }
                #endif
            }
        }
        .background(HouseColor.paper)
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
        #if os(macOS)
        .onChange(of: attempt != nil) { _, active in sessionActive?.wrappedValue = active }
        #endif
        .onDisappear {
            #if os(macOS)
            if monitor.attempt != nil { sessionActive?.wrappedValue = false }
            #endif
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
    #endif

    @ViewBuilder private var introduction: some View {
        #if os(macOS)
        Label { Text(screenTitle) } icon: { LibraryIcon("display", size: 25) }.font(.title2.bold())
        #else
        Label { Text("VNC desktop") } icon: { LibraryIcon("display", size: 25) }.font(.title2.bold())
        #endif
        Text(connection.host).font(.headline).textSelection(.enabled)
        Text("Starts in view-only mode. Turn on Control to click, type and transfer text.")
            .foregroundStyle(HouseColor.muted)
    }

    private var portField: some View {
        let value = Binding<String>(
            get: { form.portText }, set: { form.select($0, store: store) }
        )
        #if os(iOS)
        return TextField("VNC port", text: value, selection: $portSelection)
            .keyboardType(.numberPad)
            .accessibilityLabel("VNC port")
            .focused($portFocused)
            .onChange(of: portFocused) { _, focused in
                let text = form.portText
                portSelection = focused ? TextSelection(range: text.startIndex..<text.endIndex) : nil
            }
        #else
        return TextField("VNC port", text: value).accessibilityLabel("VNC port")
        #endif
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

    private var savedLoginFields: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text("Port").fixedSize()
                portField.monospacedDigit().multilineTextAlignment(.trailing)
                if !form.ports.isEmpty {
                    Menu {
                        ForEach(form.ports, id: \.self) { saved in
                            Button(String(saved)) { form.select(String(saved), store: store) }
                        }
                    } label: {
                        Image(systemName: "clock.arrow.circlepath").frame(width: 44, height: 44)
                    }.accessibilityLabel("Saved VNC ports")
                }
            }.frame(minHeight: 54)
            Divider()
            HStack(spacing: 12) {
                Text("Password").layoutPriority(1)
                SecureField("Optional", text: $form.password)
                    .accessibilityLabel("VNC password")
                    .multilineTextAlignment(.trailing)
                    .onSubmit(connect)
                if form.filledFromKeychain {
                    Label("Saved", systemImage: "key.fill").font(.footnote.weight(.medium))
                        .foregroundStyle(HouseColor.muted).accessibilityLabel("Saved in Keychain")
                }
            }.frame(minHeight: 54)
            Divider()
            Toggle("Remember in Keychain", isOn: $form.remember).frame(minHeight: 54)
        }
        .textFieldStyle(.plain)
        .padding(.horizontal, 16)
        .background(HouseColor.card, in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(HouseColor.line).allowsHitTesting(false) }
    }

    private func login(showIntroduction: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if showIntroduction { introduction }
                #if os(macOS)
                signInMethod
                if form.macUser && !monitor.requiresMacUser {
                    Text("Use an account allowed to share this Mac’s screen.")
                        .font(.callout).foregroundStyle(HouseColor.muted)
                }
                #endif
                if store != nil && connection.fixedPort == nil {
                    savedLoginFields
                    if let notice = form.notice {
                        Label(notice, systemImage: "exclamationmark.circle").font(.callout)
                    }
                } else {
                    if let fixed = connection.fixedPort {
                        if let destination = connection.forwardedTo {
                            Text("Local port \(String(fixed)) → \(destination)").monospacedDigit()
                        } else {
                            Text("Local port \(String(fixed))").monospacedDigit()
                        }
                    } else {
                        portField
                    }
                    if connection.startsTunnelOnConnect {
                        Text("Connect starts the SSH tunnel if needed. It stays on after you disconnect.")
                            .font(.callout).foregroundStyle(HouseColor.muted)
                    }
                    if form.macUser { usernameField }
                    SecureField(form.macUser ? "Mac password" : "VNC password (if required)", text: $form.password)
                        .accessibilityLabel(form.macUser ? "Mac password" : "VNC password")
                        .onSubmit(connect)
                }
                if form.macUser && !form.valid && !form.username.isEmpty && !form.password.isEmpty {
                    Text(VNCError.macCredentials.localizedDescription).font(.callout)
                } else if let issue = monitor.issue {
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
                .disabled((port ?? 0) == 0 || !form.valid)
                if let store, let port, form.ports.contains(port) {
                    Button("Forget port " + String(port), role: .destructive) {
                        form.forget(port, store: store)
                    }.foregroundStyle(.red).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: 390).padding(24).frame(maxWidth: .infinity)
            .onAppear {
                if let store { form.open(store, retrying: monitor.issue != nil) }
                #if os(macOS)
                if monitor.requiresMacUser {
                    form.selectMacUser(true, suggestedUser: connection.suggestedUsername ?? "")
                }
                #endif
            }
        }
    }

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
