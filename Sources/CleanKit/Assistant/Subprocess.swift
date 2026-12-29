import Foundation

/// Runs another program and collects what it prints.
struct Subprocess: Sendable {
    struct Result: Sendable {
        let status: Int32
        let output: String
        let errors: String
        var timedOut = false
    }

    let executable: URL
    var arguments: [String] = []
    var environment: [String: String]
    /// Ends the program after this many seconds.
    var limit: TimeInterval
    /// Whether reading input waits, instead of finding that there is none. Some programs stop at once without any.
    var keepsInputOpen = true
    /// Text to read, after which the input ends.
    var input: String?
    /// Where the program runs. A new empty folder when nothing is given.
    var directory: URL?

    /// Cancelling the task ends the program and everything it started.
    func run() async throws -> Result {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("clean-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // Files instead of pipes: a pipe fills up, or stays open when the program leaves something running.
        let output = folder.appendingPathComponent("output"), errors = folder.appendingPathComponent("errors")
        for file in [output, errors] { try Data().write(to: file) }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = directory ?? folder
        if let input {
            let file = folder.appendingPathComponent("input")
            try Data(input.utf8).write(to: file)
            process.standardInput = try FileHandle(forReadingFrom: file)
        } else {
            process.standardInput = keepsInputOpen ? Pipe() : FileHandle.nullDevice
        }
        process.standardOutput = try FileHandle(forWritingTo: output)
        process.standardError = try FileHandle(forWritingTo: errors)
        let running = Running(process)

        let status: Int32 = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { done in
                process.terminationHandler = { done.resume(returning: $0.terminationStatus) }
                do { try running.start() } catch { done.resume(throwing: error) }
                DispatchQueue.global().asyncAfter(deadline: .now() + limit) { [weak running] in running?.stop(timedOut: true) }
            }
        } onCancel: { running.stop() }
        try Task.checkCancellation()
        return Result(status: status, output: String(decoding: try Data(contentsOf: output), as: UTF8.self),
                      errors: String(decoding: try Data(contentsOf: errors), as: UTF8.self), timedOut: running.timedOut)
    }

    /// Starting and stopping can happen on different threads at the same moment.
    final class Running: @unchecked Sendable {
        private let process: Process
        /// Seconds between the polite request and the end.
        private let grace: TimeInterval
        private let lock = NSLock()
        private var stopped = false
        private var late = false

        var timedOut: Bool { lock.withLock { late } }

        init(_ process: Process, grace: TimeInterval = 2) {
            self.process = process
            self.grace = grace
        }

        func start() throws {
            try lock.withLock {
                guard !stopped else { throw CancellationError() }
                try process.run()
            }
        }

        func stop(timedOut: Bool = false) {
            lock.withLock {
                stopped = true
                guard isAlive else { return }
                late = timedOut
                send(SIGTERM)
            }
            // An interactive shell ignores the polite request.
            DispatchQueue.global().asyncAfter(deadline: .now() + grace) { [self] in
                lock.withLock { if isAlive { send(SIGKILL) } }
            }
        }

        /// Also when only something it started is left, which can outlive it by ignoring the polite request.
        private var isAlive: Bool {
            let id = process.processIdentifier
            return process.isRunning || (id > 0 && kill(-id, 0) == 0)
        }

        /// To the whole group, so that a download started by a script ends too.
        private func send(_ signal: Int32) {
            let id = process.processIdentifier
            if kill(-id, signal) != 0 { kill(id, signal) }
        }
    }
}
