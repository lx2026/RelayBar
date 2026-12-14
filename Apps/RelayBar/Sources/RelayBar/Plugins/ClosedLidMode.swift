import Foundation
import IOKit
import Observation

/// This is the Mac's persistent sleep policy. It can predate RelayBar and
/// coexist with a display assertion. Only an explicit confirmation writes it.
@MainActor @Observable
final class ClosedLidMode {
    enum Change: CaseIterable, Sendable {
        case enable, restore

        var disablingSleep: Bool { self == .enable }
        var command: String { "/usr/bin/pmset -a disablesleep " + (disablingSleep ? "1" : "0") }

        // The command and the authorization prompt are fixed. Neither takes user input.
        var script: String {
            let purpose = disablingSleep ? "disable system sleep on AC and battery" : "restore system sleep"
            return """
            try
                do shell script "\(command)" with prompt "RelayBar wants to \(purpose)." with administrator privileges
                return "ok"
            on error number -128
                return "cancelled"
            end try
            """
        }
    }

    enum Result: Sendable { case finished, cancelled, failed }

    private(set) var enabled: Bool?
    private(set) var requesting = false
    private(set) var message: String?
    private let read: () -> Bool?
    private let authorize: (Change) async -> Result
    private var closed = false

    init(read: @escaping () -> Bool? = ClosedLidMode.readSystem,
         authorize: @escaping (Change) async -> Result = ClosedLidMode.request) {
        self.read = read
        self.authorize = authorize
        enabled = read()
    }

    func refresh() {
        guard !closed, !requesting else { return }
        let current = read()
        if enabled != current {
            enabled = current
            message = nil
        }
    }

    func close() { closed = true }

    func confirm(_ change: Change) async {
        guard !closed, !requesting else { return }
        refresh()
        guard enabled == !change.disablingSleep else { return }
        requesting = true
        message = nil
        let outcome = await authorize(change)
        requesting = false
        enabled = read()
        guard enabled != change.disablingSleep else { return }
        switch outcome {
        case .finished: message = "Couldn’t verify the change. Check the Mac’s sleep setting."
        case .cancelled: message = "Administrator approval cancelled."
        case .failed: message = "Couldn’t change system sleep. Try again with an administrator account."
        }
    }

    nonisolated static func readSystem() -> Bool? {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return nil }
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, "SleepDisabled" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Bool
    }

    private nonisolated static func request(_ change: Change) async -> Result {
        await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", change.script]
            process.standardInput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            let output = Pipe()
            process.standardOutput = output
            do { try process.run() } catch { return Result.failed }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return .failed }
            switch String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) {
            case "ok": return .finished
            case "cancelled": return .cancelled
            default: return .failed
            }
        }.value
    }
}
