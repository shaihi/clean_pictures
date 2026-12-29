import Foundation

/// Runs a program for as long as it takes and passes on every line it prints, also its errors.
public struct LiveProcess: Sendable {
    let executable: URL
    let arguments: [String]
    /// Seconds that it gets to clean up when it is stopped.
    let grace: TimeInterval

    public init(executable: URL, arguments: [String], grace: TimeInterval) {
        self.executable = executable
        self.arguments = arguments
        self.grace = grace
    }

    /// Cancelling the task ends the program and everything it started.
    public func run(onLine: @escaping @Sendable (String) async -> Void) async throws {
        let process = Process(), pipe = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        let running = Subprocess.Running(process, grace: grace)
        // Something it leaves behind would keep the lines from ever ending.
        process.terminationHandler = { _ in
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { running.stop() }
        }
        try await withTaskCancellationHandler {
            try running.start()
            // The app's own copy of the end that is written to would keep the lines from ever ending.
            try pipe.fileHandleForWriting.close()
            // Reads in a task of its own, which goes on after a stop until the program has really ended.
            try await Task { for try await line in pipe.fileHandleForReading.bytes.lines { await onLine(line) } }.value
        } onCancel: { running.stop() }
        try Task.checkCancellation()
    }
}
