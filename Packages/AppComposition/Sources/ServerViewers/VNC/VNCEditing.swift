import SwiftUI

struct VNCEditing: View {
    @ObservedObject var pointer: VNCPointer

    var body: some View {
        if pointer.enabled {
            #if os(macOS)
            EditMenu(keyboard: pointer.keyboard)
            #else
            TouchKeys(keyboard: pointer.keyboard)
            #endif
        }
    }
}

struct VNCInputNotice: View {
    @ObservedObject var keyboard: VNCKeyboard

    var body: some View {
        if let notice = keyboard.notice {
            Text(notice).font(.callout).multilineTextAlignment(.center)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding(10).allowsHitTesting(false)
        }
    }
}

struct EditMenu: View {
    let keyboard: VNCKeyboard
    var offersMini = false

    var body: some View {
        Menu {
            Button("Copy from Desktop", systemImage: "doc.on.doc") { keyboard.command("c") }
            Button("Cut", systemImage: "scissors") { keyboard.command("x") }
            Button("Paste to Desktop", systemImage: "clipboard") { keyboard.paste() }
            Button("Paste as Keystrokes") { keyboard.paste(asKeys: true) }
            #if os(iOS)
            if offersMini {
                Button("Mini Keyboard & Trackpad", systemImage: "laptopcomputer") {
                    keyboard.showing = false
                    keyboard.mini = true
                }
            }
            #endif
            Section("Editing") {
                Button("Select All") { keyboard.command("a") }
                Button("Undo") { keyboard.command("z") }
                Button("Redo") { keyboard.command("z", shift: true) }
                Button("Save") { keyboard.command("s") }
            }
            Section("Terminal") {
                Button("Copy from Terminal") { keyboard.command("c", shift: true) }
                Button("Paste into Terminal") { keyboard.paste(terminal: true) }
            }
        } label: {
            Label("Edit remote desktop", systemImage: "doc.on.clipboard")
                .labelStyle(.iconOnly)
                #if os(iOS)
                .frame(width: 44, height: 44)
                #endif
        }
        .fixedSize()
        .help("Edit remote desktop")
        .accessibilityLabel("Edit remote desktop")
    }
}

#if os(iOS)
private struct TouchKeys: View {
    @ObservedObject var keyboard: VNCKeyboard

    var body: some View {
        HStack(spacing: 2) {
            Button {
                keyboard.showing.toggle()
                keyboard.nextControl = false
            } label: {
                Image(systemName: keyboard.showing ? "keyboard.chevron.compact.down" : "keyboard")
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(keyboard.showing ? "Hide keyboard" : "Show keyboard")
            EditMenu(keyboard: keyboard, offersMini: true)
            if keyboard.showing {
                Divider().frame(height: 20)
                ScrollView(.horizontal) {
                    HStack(spacing: 1) {
                        key("Esc", .escape)
                        key("Tab", .tab)
                        Button("Ctrl") { keyboard.nextControl.toggle() }
                            .frame(minWidth: 44, minHeight: 44)
                            .background(keyboard.nextControl ? Color.accentColor.opacity(0.3) : .clear, in: Capsule())
                            .accessibilityValue(keyboard.nextControl ? "Next key" : "Off")
                        key("←", .left)
                        key("↑", .up)
                        key("↓", .down)
                        key("→", .right)
                        key("Del", .delete)
                        key("Home", .home)
                        key("End", .end)
                    }
                }.scrollIndicators(.hidden).frame(maxWidth: 475)
            }
        }
        .font(.subheadline.weight(.medium)).buttonStyle(.plain)
        .padding(.horizontal, 5).glassEffect(.regular, in: Capsule())
        .background {
            if keyboard.showing {
                RemoteKeyboardInput(keyboard: keyboard).frame(width: 1, height: 1)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
    }

    private func key(_ label: String, _ value: VNCKey) -> some View {
        Button { keyboard.press(value.rawValue) } label: {
            Text(label).frame(minWidth: 44, minHeight: 44)
        }
    }
}
#endif
