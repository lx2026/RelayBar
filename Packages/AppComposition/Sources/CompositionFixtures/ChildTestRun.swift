import Foundation

/// Runs one test of the running test bundle in a child process, started the way this process was, and gives what the
/// child's run ended with. A self-test uses it to show that a whole run fails, which the run itself cannot show. The
/// child is the same test bundle with the same environment, so it stays off the screen as the run does.
public enum ChildTestRun {
    /// Set in the child's environment; a test meant to run only in a child run is enabled by it.
    public static let variable = "APP_COMPOSITION_CHILD_TEST_RUN"

    /// Whether this process is a child run.
    public static var isChild: Bool { ProcessInfo.processInfo.environment[variable] == "1" }

    /// What a child run ended with: its exit status and everything it wrote, standard output and error together.
    public struct Result: Sendable {
        public let status: Int32
        public let output: String
    }

    /// Runs `test` alone: an XCTest name in the form `Module.Class/testName` when this process is `xctest`, otherwise a
    /// Swift Testing filter, given to the testing helper that started this process.
    public static func run(_ test: String) throws -> Result {
        let arguments = ProcessInfo.processInfo.arguments
        guard let executable = arguments.first, let bundle = arguments.last else {
            throw ChildRunError(message: "this process gives no arguments to start a child run with")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        if URL(fileURLWithPath: executable).lastPathComponent == "xctest" {
            process.arguments = ["-XCTest", test, bundle]
        } else {
            var kept: [String] = []
            var index = 1
            while index < arguments.count {
                if arguments[index] == "--filter" || arguments[index] == "--skip" {
                    index += 2
                    continue
                }
                kept.append(arguments[index])
                index += 1
            }
            process.arguments = kept + ["--filter", test]
        }
        var environment = ProcessInfo.processInfo.environment
        environment[variable] = "1"
        process.environment = environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return Result(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
    }

    struct ChildRunError: Error, CustomStringConvertible {
        let message: String
        var description: String { message }
    }
}
