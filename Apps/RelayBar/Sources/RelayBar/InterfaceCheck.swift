import AppKit
import CoreText
import Foundation
import IOKit
import ReaderKit

/// `RelayBar --check-interface [--now] [--pictures <folder>]`: drives a second copy of the app on screen, as a person
/// would use it, and prints one line per row. The copy is this bundle under the identifier `checkIdentifier`, run in a
/// new home with a library the check writes, so it never reads or writes the person's preferences, catalog, defaults
/// or files; a running RelayBar is left as it is. The rows themselves are `InterfaceCheckDriver`'s.
///
/// The check uses the screen and the keyboard, so it starts only after five minutes without keyboard or pointer use
/// (or at once with `--now`) and stops the moment the person uses either.
enum InterfaceCheck {
    static let flag = "--check-interface"
    /// The suffix the copy's bundle identifier gets. Its preferences domain, caches and saved state are its own.
    static let identifierSuffix = ".interface-check"
    static let idleRequired: TimeInterval = 300
    /// The longest a run may take once it has started.
    static let deadline: TimeInterval = 900

    enum Exit: Int32 {
        case passed = 0, failed = 1, refused = 3, interrupted = 4, usage = 64
    }

    /// The driver's stages, in the order it runs them; each row line starts with its stage.
    static let stages = ["opened", "folder", "popover", "settings", "returned", "files", "closed", "source", "trash",
                         "export"]

    /// The run's result from what the copy printed and how it ended. A copy that crashed, ended before its summary,
    /// or skipped a stage fails the run, and the lines name the stages that did not run.
    static func judge(output: String, crashed: Bool, status: Int32) -> (exit: Exit, lines: [String]) {
        let printed = output.split(separator: "\n").map(String.init)
        let seen = Set(printed.compactMap { $0.split(separator: " ", maxSplits: 1).first.map(String.init) })
        let ran = stages.filter(seen.contains)
        let missing = stages.filter { !seen.contains($0) }
        let summary = printed.contains { $0.hasPrefix("passed: ") || $0.hasPrefix("failed: ") }
        let after = ran.last.map { "after the stage \($0)" } ?? "before its first stage"
        let notRun = "these stages did not run: \(missing.joined(separator: ", "))"
        if crashed {
            return (.failed, ["failed: the copy crashed (signal \(status)) \(after); \(notRun)"])
        }
        if !summary {
            return (.failed, ["failed: the copy ended (status \(status)) \(after) without its summary"
                              + (missing.isEmpty ? "" : "; \(notRun)")])
        }
        if !missing.isEmpty { return (.failed, ["failed: \(notRun)"]) }
        return (status == 0 ? .passed : .failed, [])
    }

    struct Options: Equatable {
        var now = false
        var pictures: String?

        static func parse(_ arguments: [String]) -> Options? {
            var options = Options(), rest = arguments[...]
            while let argument = rest.popFirst() {
                switch argument {
                case "--now": options.now = true
                case "--pictures":
                    guard let folder = rest.popFirst(), !folder.hasPrefix("--") else { return nil }
                    options.pictures = folder
                default: return nil
                }
            }
            return options
        }
    }

    /// When a run may start and when the person has come back, from the seconds since the last keyboard or pointer
    /// event. The count only grows until such an event, so any fall means one happened.
    enum Gate {
        static func mayStart(idle: TimeInterval) -> Bool { idle >= InterfaceCheck.idleRequired }
        static func personReturned(previous: TimeInterval, current: TimeInterval) -> Bool { current < previous }
    }

    /// Seconds since the last keyboard or pointer event, from the HID system's own count. Reading it asks for no
    /// permission.
    static func idleSeconds() -> TimeInterval? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let value = IORegistryEntryCreateCFProperty(service, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? NSNumber
        return value.map { $0.doubleValue / 1_000_000_000 }
    }

    struct ScreenState: Equatable {
        var locked: Bool
        var displayAsleep: Bool

        static func current() -> ScreenState {
            let session = CGSessionCopyCurrentDictionary() as? [String: Any]
            return ScreenState(locked: (session?["CGSSessionScreenIsLocked"] as? Bool) ?? false,
                               displayAsleep: CGDisplayIsAsleep(CGMainDisplayID()) != 0)
        }

        /// Why a run cannot be judged now. Behind a locked screen the login window holds the keyboard focus, and an
        /// asleep display draws nothing, so rows would report the lock, not the app.
        var refusal: String? {
            if locked { return "the screen is locked" }
            if displayAsleep { return "the display is asleep" }
            return nil
        }
    }

    // MARK: Run

    static func runAndExit(_ arguments: [String]) -> Never {
        guard let options = Options.parse(arguments) else {
            say("usage: RelayBar \(flag) [--now] [--pictures <folder>]", error: true)
            exit(Exit.usage.rawValue)
        }
        exit(run(options).rawValue)
    }

    static func run(_ options: Options) -> Exit {
        guard ScreenEffects.allowsInterfaceCheck() else { return .refused }
        if !options.now {
            var announced = false
            while true {
                let idle = idleSeconds() ?? 0
                if Gate.mayStart(idle: idle) { break }
                if !announced {
                    say("waiting: the keyboard or pointer was used \(Int(idle)) s ago; the check starts after "
                        + "\(Int(idleRequired)) s without use, or at once with --now")
                    announced = true
                }
                Thread.sleep(forTimeInterval: 5)
            }
        }
        let screen = ScreenState.current()
        if let refusal = screen.refusal {
            say("refused: \(refusal); a run needs an unlocked screen and an awake display")
            return .refused
        }
        let started = Date(), idleAtStart = idleSeconds() ?? 0
        say("started: idle \(Int(idleAtStart)) s, screen unlocked, display awake")

        // Resolved (/private/var, not /var), so the copy's home and the folders under it read the same way to the
        // copy and to the reader, which shows a folder in the home as ~.
        let work = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("relaybar-interface-check-\(UUID().uuidString)", isDirectory: true)
        let pictures = options.pictures.map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent(
                "relaybar-interface-check-pictures-\(Int(started.timeIntervalSince1970))", isDirectory: true)
        let copy: Copy
        do {
            try FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
            copy = try Copy.make(from: Bundle.main.bundleURL, in: work)
        } catch {
            say("failed: could not prepare the copy: \(error.localizedDescription)")
            try? FileManager.default.removeItem(at: work)
            return .failed
        }
        defer { copy.remove() }
        say("copy: \(copy.identifier), in a new home with a generated library")

        let process = Process()
        process.executableURL = copy.executable
        process.arguments = [InterfaceCheckDriver.flag, copy.library.path, pictures.path,
                             options.pictures == nil ? "failed" : "all"]
        process.environment = copy.environment(ProcessInfo.processInfo.environment)
        let output = Pipe()
        process.standardOutput = output
        let log = pictures.appendingPathComponent("copy.log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        process.standardError = (try? FileHandle(forWritingTo: log)) ?? FileHandle.nullDevice
        let printed = Printed()
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty { FileHandle.standardOutput.write(data); printed.append(data) }
        }
        do { try process.run() } catch {
            say("failed: could not start the copy: \(error.localizedDescription)")
            return .failed
        }

        var previous = idleSeconds() ?? idleAtStart
        var outcome: Exit?
        while process.isRunning {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            let idle = idleSeconds() ?? previous
            if Gate.personReturned(previous: previous, current: idle) {
                stop(process); outcome = .interrupted
                say("interrupted: the keyboard or pointer was used (idle \(String(format: "%.1f", previous)) s, then "
                    + "\(String(format: "%.1f", idle)) s); the copy's windows are closed")
                break
            }
            if ScreenState.current().locked {
                stop(process); outcome = .interrupted
                say("interrupted: the screen locked; the copy's windows are closed")
                break
            }
            if Date().timeIntervalSince(started) > deadline {
                stop(process); outcome = .failed
                say("failed: no result within \(Int(deadline)) s")
                break
            }
            previous = idle
        }
        process.waitUntilExit()
        output.fileHandleForReading.readabilityHandler = nil
        if let rest = try? output.fileHandleForReading.readToEnd(), !rest.isEmpty {
            FileHandle.standardOutput.write(rest); printed.append(rest)
        }
        if let outcome { return outcome }
        let verdict = judge(output: printed.text, crashed: process.terminationReason == .uncaughtSignal,
                            status: process.terminationStatus)
        for line in verdict.lines { say(line) }
        say("ended: \(Int(Date().timeIntervalSince(started))) s, idle \(Int(idleSeconds() ?? 0)) s at the end; "
            + "pictures in \(pictures.path)")
        return verdict.exit
    }

    /// What the copy printed, gathered from the pipe's own queue.
    private final class Printed: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        func append(_ more: Data) { lock.withLock { data.append(more) } }
        var text: String { lock.withLock { String(decoding: data, as: UTF8.self) } }
    }

    /// Asks the copy to close its windows and quit; one that has not gone after two seconds is ended.
    private static func stop(_ process: Process) {
        process.terminate()
        let limit = Date().addingTimeInterval(2)
        while process.isRunning, Date() < limit { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }

    static func say(_ line: String, error: Bool = false) {
        (error ? FileHandle.standardError : FileHandle.standardOutput).write(Data((line + "\n").utf8))
    }

    // MARK: The copy

    /// This bundle under its own identifier, with a home, a temporary folder and a library of its own. Everything is
    /// in one folder that `remove()` deletes, with the copy's preferences domain and its Launch Services record.
    struct Copy {
        let folder: URL
        let app: URL
        let identifier: String
        var home: URL { folder.appendingPathComponent("home", isDirectory: true) }
        var temporary: URL { folder.appendingPathComponent("tmp", isDirectory: true) }
        /// Inside the copy's home, as a person's folders are, so the folder header shows it as `~/library`.
        var library: URL { home.appendingPathComponent("library", isDirectory: true) }
        var executable: URL { app.appendingPathComponent("Contents/MacOS/RelayBar") }

        static func make(from bundle: URL, in folder: URL) throws -> Copy {
            let manager = FileManager.default
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            let app = folder.appendingPathComponent("RelayBar.app", isDirectory: true)
            try manager.copyItem(at: bundle, to: app)
            let identifier = try renameBundle(app)
            let copy = Copy(folder: folder, app: app, identifier: identifier)
            for path in ["Library/Preferences", "Library/Application Support", "Library/Caches"] {
                try manager.createDirectory(at: copy.home.appendingPathComponent(path), withIntermediateDirectories: true)
            }
            try manager.createDirectory(at: copy.temporary, withIntermediateDirectories: true)
            try writeLibrary(at: copy.library)
            // The new identifier breaks the bundle's seal; an ad hoc signature makes it whole again.
            try runTool("/usr/bin/codesign", ["--force", "--deep", "--sign", "-", app.path])
            return copy
        }

        /// Gives the bundle at `app` the check's identifier and returns it.
        static func renameBundle(_ app: URL) throws -> String {
            let plist = app.appendingPathComponent("Contents/Info.plist")
            var format = PropertyListSerialization.PropertyListFormat.xml
            guard var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), options: [],
                                                                       format: &format) as? [String: Any],
                  let current = info["CFBundleIdentifier"] as? String else {
                throw CocoaError(.propertyListReadCorrupt)
            }
            let identifier = current.hasSuffix(identifierSuffix) ? current : current + identifierSuffix
            info["CFBundleIdentifier"] = identifier
            try PropertyListSerialization.data(fromPropertyList: info, format: format, options: 0).write(to: plist)
            return identifier
        }

        /// The person's environment with the copy's own home and temporary folder.
        func environment(_ base: [String: String]) -> [String: String] {
            var environment = base
            environment["HOME"] = home.path
            environment["CFFIXED_USER_HOME"] = home.path
            environment["TMPDIR"] = temporary.path + "/"
            return environment
        }

        func remove() {
            let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/"
                + "Support/lsregister"
            _ = try? runTool(lsregister, ["-u", app.path])
            Copy.removeDefaults(identifier)
            try? FileManager.default.removeItem(at: folder)
        }

        /// The copy's preferences domain, for any host and this host, and its files. The person's are not touched:
        /// the domain is the copy's identifier, which always ends in `identifierSuffix`.
        static func removeDefaults(_ identifier: String) {
            guard identifier.hasSuffix(identifierSuffix) else { return }
            let preferences = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences")
            let byHost = preferences.appendingPathComponent("ByHost")
            func files() -> [URL] {
                let names = (try? FileManager.default.contentsOfDirectory(atPath: byHost.path)) ?? []
                return [preferences.appendingPathComponent(identifier + ".plist")]
                    + names.filter { $0.hasPrefix(identifier + ".") && $0.hasSuffix(".plist") }
                        .map { byHost.appendingPathComponent($0) }
            }
            var quiet = 0
            for _ in 0..<40 where quiet < 5 {
                let present = files().filter { FileManager.default.fileExists(atPath: $0.path) }
                for file in present { try? FileManager.default.removeItem(at: file) }
                quiet = present.isEmpty ? quiet + 1 : 0
                usleep(100_000)
            }
        }
    }

    /// The library the copy opens: a Markdown document with a word to find, JSON, text, an image and a folder
    /// inside with a second document.
    static func writeLibrary(at library: URL) throws {
        let folder = library.appendingPathComponent("Folder", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let notes = """
            # Interface check

            The relay carries this sentence, so a search for relay finds it here.

            A second relay appears in this paragraph, and a third relay below.

            - one relay
            - two

            """
        try Data(notes.utf8).write(to: library.appendingPathComponent(LibraryNames.document))
        try Data("{\"name\": \"check\", \"rows\": [1, 2, 3]}\n".utf8).write(to: library.appendingPathComponent("data.json"))
        try Data("Plain text for the interface check.\n".utf8).write(to: library.appendingPathComponent("plain.txt"))
        try Data("# Inside\n\nA document in a folder.\n".utf8).write(to: folder.appendingPathComponent("inside.md"))
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)
        guard let rep else { throw CocoaError(.fileWriteUnknown) }
        for x in 0..<64 { for y in 0..<64 {
            rep.setColor(NSColor(deviceRed: CGFloat(x) / 64, green: CGFloat(y) / 64, blue: 0.5, alpha: 1), atX: x, y: y)
        } }
        guard let png = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: library.appendingPathComponent("picture.png"))
        try writePDF(to: library.appendingPathComponent(LibraryNames.pdf))
    }

    /// A two-page PDF holding `LibraryNames.pdfWord` twice, dated before the other files so it is listed last.
    static func writePDF(to url: URL) throws {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { throw CocoaError(.fileWriteUnknown) }
        let font = CTFontCreateWithName("Helvetica" as CFString, 18, nil)
        for line in ["The harbour chart for the interface check.", "A second harbour on the second page."] {
            context.beginPDFPage(nil)
            let text = CFAttributedStringCreate(nil, line as CFString, [kCTFontAttributeName: font] as CFDictionary)!
            context.textPosition = CGPoint(x: 72, y: 720)
            CTLineDraw(CTLineCreateWithAttributedString(text), context)
            context.endPDFPage()
        }
        context.closePDF()
        try (data as Data).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000_000)], ofItemAtPath: url.path)
    }

    enum LibraryNames {
        static let document = "Notes.md"
        /// The file the closed rows move to the Trash and bring back with ⌘Z.
        static let trashed = "picture.png"
        /// The word the find rows look for, three times in the document's text and once in a list.
        static let word = "relay"
        /// A PDF, and the word its find row looks for, twice in its text (Task 118).
        static let pdf = "chart.pdf"
        static let pdfWord = "harbour"
    }

    @discardableResult
    static func runTool(_ path: String, _ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw CocoaError(.executableLoad, userInfo: [NSLocalizedDescriptionKey:
                "\(URL(fileURLWithPath: path).lastPathComponent) exited with \(process.terminationStatus)"])
        }
        return process.terminationStatus
    }
}
