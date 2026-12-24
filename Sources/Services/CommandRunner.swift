import Foundation

/// Captured result of a finished subprocess (stdout and stderr merged in arrival order).
struct CommandResult: Sendable, Equatable {
    let status: Int32
    let output: String

    var succeeded: Bool {
        status == 0
    }
}

/// Abstraction over subprocess execution so filesystem-mutating tools can be faked in tests.
protocol CommandRunning: Sendable {
    func run(_ executable: String, _ arguments: [String]) throws -> CommandResult
}

/// Runs a subprocess synchronously and captures its output. Call only from background contexts.
struct ProcessCommandRunner: CommandRunning {
    func run(_ executable: String, _ arguments: [String]) throws -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        // `codesign` reports on stderr; a single shared pipe keeps both streams drained so the
        // child can never block on a full buffer while we wait on the other stream.
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return CommandResult(
            status: process.terminationStatus,
            output: String(data: data, encoding: .utf8) ?? ""
        )
    }
}
