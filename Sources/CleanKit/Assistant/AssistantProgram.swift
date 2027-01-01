import Foundation

public enum AssistantError: LocalizedError, Equatable {
    case download(Assistant)
    case install(Assistant, String)
    case signIn(String)
    case missing(Assistant)
    case installing(Assistant)
    case notSignedIn(Assistant)
    /// The program ended without an answer.
    case noAnswer(Assistant, String)

    public var errorDescription: String? {
        switch self {
        case .download(let assistant):
            "\(assistant.program) could not be downloaded. Check your internet connection and try again."
        case .install(let assistant, let reason): "\(assistant.program) could not be installed. \(reason)"
        case .signIn(let reason): "The sign-in was not completed. \(reason)"
        case .missing(let assistant): "\(assistant.program) is not installed yet. Open Clean Pictures and choose Install."
        case .installing(let assistant): "\(assistant.program) is still being installed. Try again when it is done."
        case .notSignedIn(let assistant):
            "Sign in to \(assistant.account) first: press Filter in Clean Pictures. \(assistant.planAdvice)"
        case .noAnswer(let assistant, let reason): "\(assistant.program) gave no answer. \(reason)"
        }
    }
}

/// The program of an assistant on this Mac: finds it, installs it and signs in.
public struct AssistantProgram: Sendable {
    public enum Status: Sendable, Equatable { case missing, signedOut, noSubscription, ready }

    public let assistant: Assistant
    let home: URL
    let environment: [String: String]
    /// Where other ways of installing put it.
    let otherPlaces: [String]
    let installer: URL
    /// Seconds between two looks at whether the sign-in went through.
    let pause: TimeInterval

    public init(_ assistant: Assistant, environment: [String: String] = ProcessInfo.processInfo.environment,
                otherPlaces: [String]? = nil, installer: URL? = nil, pause: TimeInterval = 2) {
        self.assistant = assistant
        home = URL(fileURLWithPath: environment["HOME"] ?? NSHomeDirectory())
        self.environment = environment.filter { !assistant.billingVariables.contains($0.key) }
        self.otherPlaces = otherPlaces ?? ["/opt/homebrew/bin", "/usr/local/bin"].map { "\($0)/\(assistant.command)" }
        self.installer = installer ?? assistant.installer
        self.pause = pause
    }

    // MARK: - Status

    public func find() async -> URL? {
        let places = [home.appendingPathComponent(".local/bin/\(assistant.command)").path] + otherPlaces
        if let path = places.first(where: FileManager.default.isExecutableFile) { return URL(fileURLWithPath: path) }
        return await findInShell()
    }

    /// Someone who installed it in an unusual place has told their shell about it, not this app.
    private func findInShell() async -> URL? {
        let shell = environment["SHELL"] ?? "/bin/zsh"
        let answer = try? await run(URL(fileURLWithPath: shell), ["-ilc", "command -v \(assistant.command)"], limit: 10, keepsInputOpen: false)
        // A shell may greet first, and an alias is not a path.
        let path = answer?.output.split(separator: "\n").last.map(String.init) ?? ""
        return path.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: path) ? URL(fileURLWithPath: path) : nil
    }

    public func status() async -> Status {
        guard let program = await find() else { return .missing }
        // A version that cannot tell counts as ready: the session in Terminal asks when something is missing.
        return await status(of: program) ?? .ready
    }

    /// Nil when the program gives no clear answer.
    private func status(of program: URL) async -> Status? {
        guard let answer = try? await run(program, assistant.statusArguments, limit: 30) else { return nil }
        return assistant.status(from: answer)
    }

    // MARK: - Setup

    /// Runs the company's own installer. It puts everything in the home folder and needs no password.
    public func install() async throws {
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("install-\(UUID().uuidString).sh")
        defer { try? FileManager.default.removeItem(at: script) }
        try await downloadInstaller().write(to: script)
        let result = try await run(URL(fileURLWithPath: "/bin/bash"), [script.path], limit: 3600,
                                   extra: ["CODEX_NON_INTERACTIVE": "1"])
        guard result.status == 0 else { throw AssistantError.install(assistant, Self.reason(result)) }
        guard await find() != nil else { throw AssistantError.install(assistant, "The installer finished, but \(assistant.program) is not there.") }
    }

    private func downloadInstaller() async throws -> Data {
        do {
            let (data, response) = try await URLSession.shared.data(from: installer)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 200
            // Some networks answer every address with a page of their own.
            guard code == 200, data.starts(with: Data("#!".utf8)) else { throw AssistantError.download(assistant) }
            return data
        } catch {
            try Task.checkCancellation()
            throw AssistantError.download(assistant)
        }
    }

    /// Opens the sign-in page in the browser and waits until the user has finished there.
    public func signIn() async throws {
        guard let program = await find() else { throw AssistantError.missing(assistant) }
        // After signing out, an account without a paid plan is an outcome too.
        let ends: [Status] = await status(of: program) == .signedOut ? [.ready, .noSubscription] : [.ready]
        try await withThrowingTaskGroup(of: Subprocess.Result?.self) { group in
            group.addTask { try await run(program, assistant.signInArguments, limit: 900) }
            group.addTask {
                // The program may wait for a key press after it has succeeded, so its end is not the only sign.
                while true {
                    try await Task.sleep(for: .seconds(pause))
                    if let now = await status(of: program), ends.contains(now) { return nil }
                }
            }
            defer { group.cancelAll() }
            let first = try await group.next()
            try Task.checkCancellation()
            guard let result = first ?? nil else { return }
            if await status(of: program) == .signedOut { throw AssistantError.signIn(Self.reason(result)) }
        }
    }

    // MARK: - Helpers

    func run(_ program: URL, _ arguments: [String], limit: TimeInterval, keepsInputOpen: Bool = true,
             input: String? = nil, directory: URL? = nil, neighbors: URL? = nil, extra: [String: String] = [:]) async throws -> Subprocess.Result {
        // An app started from Finder knows few folders. A program may need others from its own folder.
        let folders = [neighbors?.path, program.deletingLastPathComponent().path, environment["PATH"], "/usr/bin:/bin:/usr/sbin:/sbin"]
        let known = environment.merging(["HOME": home.path, "PATH": folders.compactMap { $0 }.joined(separator: ":")]) { $1 }
            .merging(extra) { $1 }
        return try await Subprocess(executable: program, arguments: arguments, environment: known, limit: limit,
                                    keepsInputOpen: keepsInputOpen, input: input, directory: directory).run()
    }

    /// The last thing the program said, which is usually what went wrong.
    static func reason(_ result: Subprocess.Result) -> String {
        if result.timedOut { return "It took too long." }
        let lines = (result.output + "\n" + result.errors).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.last { !$0.isEmpty }?.oneLine(upTo: 300) ?? "Please try again."
    }
}
