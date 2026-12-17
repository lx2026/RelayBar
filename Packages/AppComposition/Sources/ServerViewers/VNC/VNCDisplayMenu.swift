#if os(iOS)
import HouseStyle
#endif
import SwiftUI

struct VNCDisplayMenu: View {
    @ObservedObject var resolution: VNCResolution
    @Binding var viewport: VNCViewport
    @State private var editing = false
    @State private var help = false

    var body: some View {
        Menu {
            Section("Local view") {
                Button("Fit to Window", systemImage: "arrow.down.right.and.arrow.up.left") { viewport.reset(.fit) }
                Button("Actual Pixels (1:1)", systemImage: "1.square") { viewport.reset(.native) }
                Button("Zoom In", systemImage: "plus.magnifyingglass") { viewport.magnify(1.25) }
                Button("Zoom Out", systemImage: "minus.magnifyingglass") { viewport.magnify(0.8) }
            }
            Section(resolution.current?.description ?? "Desktop") {
                if let pending = resolution.pending {
                    Text("Requesting \(pending.description)…")
                } else if resolution.screen != nil {
                    Button("Remote Resolution…", systemImage: "display") { editing = true }
                } else {
                    Text("Server resolution fixed")
                }
            }
            #if os(iOS)
            Button("Gesture Help", systemImage: "questionmark.circle") { help = true }
            #else
            Button("Keyboard & Pointer Help", systemImage: "questionmark.circle") { help = true }
            #endif
        } label: {
            Label("Display", systemImage: "rectangle.on.rectangle")
        }
        .labelStyle(.iconOnly)
        .fixedSize()
        .help("Display options")
        .accessibilityLabel("Display options")
        #if os(iOS)
        .popover(isPresented: $help) {
            Text("Pinch to zoom and drag to pan in view-only mode. With Control on, tap to click and drag with one finger. Tap with two fingers to right-click or swipe with two fingers to scroll. Show the keyboard to type. The ••• menu includes Send Shortcut, text transfer and Mini Keyboard & Trackpad. On the pad, slide to move, tap to click, hold to drag or use two fingers to scroll and right-click.")
                .padding().frame(maxWidth: 290).presentationCompactAdaptation(.popover)
        }
        #else
        .popover(isPresented: $help) {
            Text("In view-only mode, pinch to zoom and drag to pan. Turn on Control to click, scroll or type. Use ⌘C and ⌘V for text.\n\nChoose ••• → Send Shortcut for keys such as Control-Space. Turn on the keyboard button to send system shortcuts while this desktop has focus. Press ⌃⌥Esc to release.")
                .padding().frame(width: 290)
        }
        #endif
        .sheet(isPresented: $editing) {
            ResolutionEditor(resolution: resolution)
        }
        .alert("Remote resolution", isPresented: Binding(
            get: { resolution.notice != nil }, set: { if !$0 { resolution.notice = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(resolution.notice ?? "") }
    }
}

private struct ResolutionEditor: View {
    private enum Choice: String, CaseIterable {
        case server = "Keep server size"
        case auto = "Auto"
        case retina = "Retina"
        case hd = "1920 × 1080"
        case qhd = "2560 × 1440"
        case ultra = "3840 × 2160 (4K)"
        case custom = "Custom"
    }

    @ObservedObject var resolution: VNCResolution
    @Environment(\.dismiss) private var dismiss
    @State private var selection = Choice.server
    @State private var width = ""
    @State private var height = ""

    private var mode: VNCResolution.Mode? {
        switch selection {
        case .server: .server
        case .auto: .automatic
        case .retina: .retina
        case .hd: VNCSize(1920, 1080).map(VNCResolution.Mode.fixed)
        case .qhd: VNCSize(2560, 1440).map(VNCResolution.Mode.fixed)
        case .ultra: VNCSize(3840, 2160).map(VNCResolution.Mode.fixed)
        case .custom: VNCSize(Int(width) ?? 0, Int(height) ?? 0).map(VNCResolution.Mode.fixed)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Current", value: resolution.current?.description ?? "—")
                    Picker("Resolution", selection: $selection) {
                        ForEach(Choice.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.menu)
                    if selection == .custom {
                        HStack {
                            TextField("Width", text: $width)
                            Text("×")
                            TextField("Height", text: $height)
                        }.textFieldStyle(.roundedBorder)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                    }
                    if let mode, let target = resolution.target(for: mode) {
                        LabeledContent("Requested", value: target.description)
                    } else if selection == .custom {
                        Text("Use positive dimensions up to 8192 per side and 10,485,760 pixels total.")
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Auto follows the window in points. Retina uses display pixels and can use more bandwidth. Resizing affects everyone sharing this desktop.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Remote Resolution")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    #if os(iOS)
                    MobileCancelButton { dismiss() }
                    #else
                    Button("Cancel") { dismiss() }
                    #endif
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        if let mode { resolution.choose(mode) }
                        dismiss()
                    }.disabled(mode == nil || resolution.screen == nil || resolution.pending != nil)
                }
            }
        }
        #if os(macOS)
        .frame(width: 420, height: 348)
        #endif
        .onAppear {
            let size = resolution.current
            width = size.map { String($0.width) } ?? ""
            height = size.map { String($0.height) } ?? ""
            switch resolution.mode {
            case .server: selection = .server
            case .automatic: selection = .auto
            case .retina: selection = .retina
            case .fixed: selection = .custom
            }
        }
    }
}
