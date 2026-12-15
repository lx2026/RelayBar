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
        if mode == .normal { return closedLid.enabled == true ? "Closed-lid mode on" : "Normal" }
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
                if session.closedLid.enabled == true {
                    Text("Sleep off")
                } else if session.paused {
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
        .buttonStyle(PopoverTextButtonStyle(tint: tint))
        .fixedSize()
        .accessibilityLabel("Keep Awake")
        .accessibilityValue(detail)
        .help(detail)
        .onAppear { session.closedLid.refresh() }
    }

    private var tint: Color {
        if session.closedLid.enabled == true { return HouseColor.retrying }
        return session.mode == .normal ? HouseColor.ink : (session.paused ? HouseColor.muted : HouseColor.running)
    }

    private var detail: String {
        if session.closedLid.enabled == true { return "Closed-lid mode is on. System sleep is disabled on AC and battery." }
        return session.mode == .normal ? "Choose when this Mac stays awake" : session.mode.rawValue + " · " + session.status
    }

    private var symbol: String {
        if session.closedLid.enabled == true { return "laptopcomputer" }
        if session.paused { return "pause.circle" }
        return session.mode == .display ? "display" : session.mode == .system ? "cup.and.saucer.fill" : "cup.and.saucer"
    }
}

struct KeepAwakePanel: View {
    let session: KeepAwake
    let back: () -> Void
    @State private var review: ClosedLidMode.Change?
    private var lid: ClosedLidMode { session.closedLid }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                Button { if review != nil { review = nil } else { back() } } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(PopoverIconButtonStyle())
                    .accessibilityLabel("Back")
                    .keyboardShortcut(.cancelAction)
                Text(review == nil ? "Keep Awake" : "Closed-Lid Mode").fontWeight(.semibold)
                Spacer(minLength: 4)
                if review == nil {
                    Text(session.status).font(.system(size: 12))
                        .foregroundStyle(session.paused ? HouseColor.retrying : HouseColor.muted)
                }
            }
            .padding(.leading, RelayBarPopoverLayout.headerButtonInset)
            .padding(.trailing, RelayBarPopoverLayout.contentInset)
            .frame(height: RelayBarPopoverLayout.headerHeight)
            HouseDivider()

            PopoverScrollContainer(topInset: 8, bottomInset: 8) {
                if let review {
                    confirmation(review)
                } else {
                    options
                }
            }
        }
        .font(.system(size: 13))
        .animation(Motion.fade(Motion.state), value: session.mode)
        .task {
            while !Task.isCancelled {
                lid.refresh()
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
            }
        }
    }

    private var options: some View {
        VStack(spacing: 0) {
            ForEach(KeepAwake.Mode.allCases, id: \.self) { choice($0) }
            VStack(spacing: 0) {
                HStack {
                    Label("Duration", systemImage: "timer")
                    Spacer()
                    Picker("Duration", selection: Binding(get: { session.length }, set: { session.setLength($0) })) {
                        ForEach(KeepAwake.Length.allCases, id: \.self) { length in Text(length.title).tag(length) }
                    }
                    .labelsHidden().fixedSize().pickerStyle(.menu)
                }.frame(minHeight: 32)
                HStack {
                    Label("Only on AC power", systemImage: "powerplug")
                    Spacer()
                    Toggle("Only on AC power", isOn: Binding(get: { session.acOnly }, set: { session.setACOnly($0) }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                .frame(minHeight: 32)
                .help("Pauses on battery. The original end time stays the same.")
            }
            .padding(.horizontal, 12)
            .padding(.top, 4)
            Text(session.error ?? notice)
                .font(.system(size: 12)).foregroundStyle(session.error == nil ? HouseColor.muted : HouseColor.failure)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.top, 4)
            HouseDivider().padding(.vertical, 9)
            lidChoice
            Text(lid.message ?? "Applies to this Mac on AC and battery, even after you quit RelayBar or restart.")
                .font(.system(size: 12))
                .foregroundStyle(lid.message == nil ? HouseColor.muted : HouseColor.failure)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.top, 4)
        }
    }

    private var notice: String {
        if session.paused { return "Plug in to resume. Time on battery still counts." }
        if lid.enabled == true { return "The timer and AC switch affect only this session." }
        return "These sessions allow lid sleep and screen locking."
    }

    private var lidChoice: some View {
        let on = lid.enabled == true
        let detail: String
        if lid.requesting { detail = "Waiting for approval…" }
        else if lid.enabled == nil { detail = "Can’t read system sleep status" }
        else { detail = on ? "On · Admin required" : "Administrator required" }
        return Button {
            lid.refresh()
            if let enabled = lid.enabled { review = enabled ? .restore : .enable }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "laptopcomputer").font(.system(size: 17)).frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Closed-Lid Mode").fontWeight(.medium)
                    HStack(spacing: 4) {
                        Image(systemName: "lock.fill").foregroundStyle(HouseColor.retrying)
                        Text(detail).fontWeight(.medium)
                    }.font(.system(size: 12))
                }
                Spacer(minLength: 0)
                if on { Text("Restore…").font(.system(size: 12, weight: .medium)) }
                else { Image(systemName: "chevron.right").foregroundStyle(HouseColor.muted) }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 56)
            .background(on ? HouseColor.fill : Color.clear, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(lid.enabled == nil || lid.requesting)
        .accessibilityLabel("Closed-Lid Mode")
        .accessibilityValue(detail)
    }

    private func confirmation(_ change: ClosedLidMode.Change) -> some View {
        let enable = change.disablingSleep
        return VStack(alignment: .leading, spacing: 16) {
            Label {
                Text("Administrator required").fontWeight(.medium)
            } icon: {
                Image(systemName: "lock.shield").foregroundStyle(HouseColor.retrying)
            }
            Text(enable ? "Keep this Mac awake with the lid closed?" : "Restore system sleep?")
                .font(.title3.weight(.semibold))
            Text(enable
                ? "Disables system sleep for everyone on this Mac, even on battery. It stays on after quitting or restarting, until you restore sleep here."
                : "This removes the override for everyone, even if it was set outside RelayBar. Your current Keep Awake session is unchanged.")
            Text(enable
                ? "Keep the Mac plugged in and ventilated. Restore sleep before putting it in a bag. Screen locking stays on your usual schedule."
                : "Open the lid first. A closed Mac may sleep immediately and disconnect remote sessions.")
            Text(change.command).font(.system(size: 12, design: .monospaced)).foregroundStyle(HouseColor.muted)
            HStack {
                Spacer()
                Button("Cancel") { review = nil }
                Button(enable ? "Disable Sleep…" : "Restore Sleep…") {
                    review = nil
                    Task { await lid.confirm(change) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(lid.requesting || lid.enabled != !enable)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
    }

    private func choice(_ mode: KeepAwake.Mode) -> some View {
        let selected = session.mode == mode
        let showNoSession = mode == .normal && lid.enabled == true
        let detail = showNoSession ? "Closed-lid mode stays on." : mode.detail
        return Button { session.select(mode) } label: {
            HStack(spacing: 12) {
                Image(systemName: mode.symbol).font(.system(size: 17)).frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text(showNoSession ? "No Session" : mode.rawValue).fontWeight(.medium)
                    Text(detail).font(.system(size: 12)).foregroundStyle(HouseColor.muted)
                }
                Spacer(minLength: 2)
                if selected { Image(systemName: "checkmark").fontWeight(.semibold) }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 52)
            .background(selected ? HouseColor.fill : Color.clear,
                        in: RoundedRectangle(cornerRadius: RelayBarPopoverLayout.cardCornerRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(showNoSession ? "No Session" : mode.rawValue)
        .accessibilityHint(detail)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
