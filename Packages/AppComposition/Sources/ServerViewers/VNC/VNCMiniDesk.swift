#if os(iOS)
import HouseStyle
import SwiftUI

struct VNCPhoneDesktop: View {
    let frames: VNCFrames
    @ObservedObject var pointer: VNCPointer
    @ObservedObject var keyboard: VNCKeyboard
    @Binding var viewport: VNCViewport

    var body: some View {
        GeometryReader { geometry in
            let split = VNCDeckLayout(size: geometry.size, fold: geometry.activeDivision,
                                      requested: pointer.enabled && keyboard.mini == true)
            let mini = pointer.enabled && keyboard.mini != false && split != nil
            let screen = split?.screen ?? CGRect(origin: .zero, size: geometry.size)
            VNCDesktop(frames: frames, pointer: pointer, viewport: $viewport)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !mini { VNCEditing(pointer: pointer) }
                }
                .frame(width: screen.width, height: screen.height)
                .position(x: screen.midX, y: screen.midY)
            if let deck = split?.deck {
                Group {
                    if mini {
                        MiniDesk(pointer: pointer, keyboard: keyboard)
                    } else {
                        Button {
                            pointer.setEnabled(true)
                            keyboard.showing = false
                            keyboard.mini = true
                        } label: {
                            Label(pointer.enabled ? "Mini Keyboard & Trackpad" : "Control with Mini Keyboard",
                                  systemImage: "laptopcomputer")
                        }.buttonStyle(.glass)
                    }
                }
                .frame(width: deck.width, height: deck.height)
                .position(x: deck.midX, y: deck.midY)
            }
        }
    }
}

struct VNCCursor: View {
    @ObservedObject var trackpad: VNCTrackpad
    let pixels: CGSize

    var body: some View {
        if let point = trackpad.position {
            GeometryReader { geometry in
                Image(systemName: "cursorarrow")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black, radius: 1).shadow(color: .black, radius: 2)
                    .offset(x: point.x / pixels.width * geometry.size.width,
                            y: point.y / pixels.height * geometry.size.height)
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

private struct MiniDesk: View {
    let pointer: VNCPointer
    @ObservedObject var keyboard: VNCKeyboard
    @State private var shift = false
    @State private var numbers = false

    var body: some View {
        GeometryReader { geometry in
            let keyHeight = min(48, max(35, (geometry.size.height - 148) / 4))
            VStack(spacing: 5) {
                HStack(spacing: 3) {
                    function("Esc", .escape)
                    function("Tab", .tab)
                    Button("Ctrl") { keyboard.nextControl.toggle() }
                        .frame(minWidth: 44, minHeight: 44)
                        .foregroundStyle(keyboard.nextControl ? Color.accentColor : .primary)
                        .accessibilityValue(keyboard.nextControl ? "Next key" : "Off")
                    Spacer(minLength: 0)
                    EditMenu(keyboard: keyboard)
                    Button {
                        pointer.trackpad.hide()
                        keyboard.mini = false
                    } label: {
                        Image(systemName: "keyboard.chevron.compact.down").frame(width: 44, height: 44)
                    }.accessibilityLabel("Close mini keyboard")
                }
                .font(.subheadline.weight(.medium)).buttonStyle(.plain)
                VStack(spacing: 5) {
                    HStack(spacing: 4) { letters(numbers ? "1234567890" : "qwertyuiop") }
                    HStack(spacing: 4) { letters(numbers ? "-/:;()$&@" : "asdfghjkl") }
                        .padding(.horizontal, min(30, geometry.size.width * 0.046))
                    HStack(spacing: 4) {
                        Button { shift.toggle() } label: {
                            Image(systemName: shift ? "shift.fill" : "shift")
                        }.accessibilityLabel("Shift").accessibilityValue(shift ? "On" : "Off")
                        letters(numbers ? (shift ? "[]{}<>=" : ".,?!'\"#") : "zxcvbnm")
                        Button { keyboard.press(VNCKey.backspace.rawValue) } label: {
                            Image(systemName: "delete.backward")
                        }.accessibilityLabel("Backspace").buttonRepeatBehavior(.enabled)
                    }
                    HStack(spacing: 4) {
                        Button(numbers ? "ABC" : "123") { numbers.toggle(); shift = false }
                            .frame(width: 59)
                        Button { keyboard.press(VNCKey.left.rawValue) } label: { Image(systemName: "arrow.left") }
                            .frame(width: 44).accessibilityLabel("Left arrow").buttonRepeatBehavior(.enabled)
                        Button { keyboard.type(" ") } label: { Image(systemName: "space") }
                            .accessibilityLabel("Space")
                        Button { keyboard.press(VNCKey.right.rawValue) } label: { Image(systemName: "arrow.right") }
                            .frame(width: 44).accessibilityLabel("Right arrow").buttonRepeatBehavior(.enabled)
                        Button { keyboard.press(VNCKey.enter.rawValue) } label: { Image(systemName: "return") }
                            .buttonStyle(Keycap(height: keyHeight, accent: true))
                            .frame(width: 65).accessibilityLabel("Return")
                    }
                }
                .font(.system(size: 17, weight: .medium, design: .rounded))
                .buttonStyle(Keycap(height: keyHeight))
                MiniTrackpad(pointer: pointer)
                    .frame(maxWidth: 330, maxHeight: 190).padding(.top, 5)
            }
            .padding(.horizontal, 10).padding(.bottom, 10)
            .frame(maxWidth: 680, maxHeight: .infinity)
            .frame(maxWidth: .infinity)
        }
        .background(HouseColor.paper)
        .foregroundStyle(HouseColor.ink)
        .onDisappear { pointer.trackpad.drag(pointer, active: false); pointer.trackpad.hide() }
    }

    private func letters(_ row: String) -> some View {
        ForEach(Array(row), id: \.self) { letter in
            let text = shift ? letter.uppercased() : String(letter)
            Button(text) { keyboard.type(text); shift = false }
        }
    }

    private func function(_ label: String, _ key: VNCKey) -> some View {
        Button { keyboard.press(key.rawValue) } label: {
            Text(label).frame(minWidth: 44, minHeight: 44)
        }
    }
}

private struct Keycap: ButtonStyle {
    let height: CGFloat
    var accent = false
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: min(height * 0.26, 12), style: .continuous)
        configuration.label
            .frame(maxWidth: .infinity).frame(height: height)
            .foregroundStyle(accent ? HouseColor.buttonText : HouseColor.ink)
            .background(accent ? HouseColor.button : scheme == .dark ? Color.white.opacity(0.12) : .white, in: shape)
            .overlay(shape.strokeBorder(.primary.opacity(0.07)))
            .shadow(color: .black.opacity(0.17), radius: 0.6, y: configuration.isPressed ? 0 : 1.5)
            .contentShape(shape)
            .offset(y: configuration.isPressed ? 1.5 : 0)
            .opacity(configuration.isPressed ? 0.68 : 1)
            .animation(Motion.movement(0.1), value: configuration.isPressed)
            .sensoryFeedback(.selection, trigger: configuration.isPressed) { _, new in new }
    }
}
#endif
