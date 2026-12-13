import Composition
import HouseStyle
import SwiftUI

/// The service disappears as soon as the plugin is switched off.
struct KeepAwakeHost: ViewModifier {
    @ObservedObject var port: ServicePort<KeepAwake>
    func body(content: Content) -> some View { content.environment(port.value) }
}

private extension KeepAwake.Mode {
    var symbol: String {
        switch self {
        case .normal: "moon"
        case .system: "cup.and.saucer"
        case .display: "display"
        }
    }

    var detail: String {
        switch self {
        case .normal: "Follow macOS sleep settings."
        case .system: "Run builds while the display sleeps."
        case .display: "Keep the screen on for visual tests."
        }
    }
}

private extension KeepAwake {
    var status: String {
        if mode == .normal { return "Normal" }
        let until = end.map { "Until " + $0.formatted(date: .omitted, time: .shortened) } ?? "Until stopped"
        return paused ? "Waiting for AC · " + until : until
    }
}

struct KeepAwakeShortcut: View {
    let session: KeepAwake
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Image(systemName: symbol).imageScale(.medium)
                if session.paused {
                    Text("Paused")
                } else if let end = session.end {
                    TimelineView(.periodic(from: end.addingTimeInterval(-Double(session.length.rawValue * 60)), by: 60)) { _ in
                        let minutes = max(1, Int(ceil(end.timeIntervalSinceNow / 60)))
                        Text("\(minutes) min").monospacedDigit()
                    }
                } else {
                    Text(session.mode == .normal ? "Keep Awake" : "Awake")
                }
            }
        }
        .buttonStyle(PopoverTextButtonStyle(tint: session.mode == .normal || session.paused ? HouseColor.ink : HouseColor.running))
        .fixedSize()
        .accessibilityLabel("Keep Awake")
        .accessibilityValue(detail)
        .help(detail)
    }

    private var detail: String {
        session.mode == .normal ? "Choose when this Mac stays awake" : session.mode.rawValue + " · " + session.status
    }

    private var symbol: String {
        if session.paused { return "pause.circle" }
        return session.mode == .display ? "display" : session.mode == .system ? "cup.and.saucer.fill" : "cup.and.saucer"
    }
}

struct KeepAwakePanel: View {
    let session: KeepAwake
    let back: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                Button(action: back) { Image(systemName: "chevron.left") }
                    .buttonStyle(PopoverIconButtonStyle())
                    .accessibilityLabel("Back")
                    .keyboardShortcut(.cancelAction)
                Text("Keep Awake").fontWeight(.semibold)
                Spacer(minLength: 4)
                Text(session.status).font(.system(size: 12))
                    .foregroundStyle(session.paused ? HouseColor.retrying : HouseColor.muted)
            }
            .padding(.leading, RelayBarPopoverLayout.headerButtonInset)
            .padding(.trailing, RelayBarPopoverLayout.contentInset)
            .frame(height: RelayBarPopoverLayout.headerHeight)
            HouseDivider()

            VStack(spacing: 0) {
                ForEach(KeepAwake.Mode.allCases, id: \.self) { mode in
                    choice(mode)
                }
                HouseDivider().padding(.vertical, 9)
                HStack {
                    Label("Duration", systemImage: "timer")
                    Spacer()
                    Picker("Duration", selection: Binding(get: { session.length }, set: { session.setLength($0) })) {
                        ForEach(KeepAwake.Length.allCases, id: \.self) { length in Text(length.title).tag(length) }
                    }
                    .labelsHidden().fixedSize().pickerStyle(.menu)
                }.frame(height: 37)
                HStack {
                    Label("Only on AC power", systemImage: "powerplug")
                    Spacer()
                    Toggle("Only on AC power", isOn: Binding(get: { session.acOnly }, set: { session.setACOnly($0) }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                .frame(height: 37)
                .help("Pauses on battery. The original end time stays the same.")
                Spacer(minLength: 6)
                Text(session.error ?? notice)
                    .font(.system(size: 12)).foregroundStyle(session.error == nil ? HouseColor.muted : HouseColor.failure)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, RelayBarPopoverLayout.contentInset)
            .padding(.vertical, 12)
        }
        .font(.system(size: 13))
        .animation(Motion.fade(Motion.state), value: session.mode)
    }

    private var notice: String {
        if session.paused {
            return session.end == nil ? "Plug in to resume, or choose Normal to stop."
                : "Plug in to resume. Time on battery still counts toward the session."
        }
        if session.mode == .system { return "Choose Normal to stop. Your screen can still lock." }
        return "Screen saver and lock settings stay in effect. Visual tests need an unlocked Mac."
    }

    private func choice(_ mode: KeepAwake.Mode) -> some View {
        let selected = session.mode == mode
        let detail = mode == .normal && !selected ? "End this session and follow macOS settings." : mode.detail
        return Button { session.select(mode) } label: {
            HStack(spacing: 12) {
                Image(systemName: mode.symbol).font(.system(size: 17)).frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text(mode.rawValue).fontWeight(.medium)
                    Text(detail).font(.system(size: 12)).foregroundStyle(HouseColor.muted)
                }
                Spacer(minLength: 2)
                if selected { Image(systemName: "checkmark").fontWeight(.semibold) }
            }
            .padding(.horizontal, 12)
            .frame(height: 63)
            .background(selected ? HouseColor.fill : Color.clear,
                        in: RoundedRectangle(cornerRadius: RelayBarPopoverLayout.cardCornerRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mode.rawValue)
        .accessibilityHint(detail)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
