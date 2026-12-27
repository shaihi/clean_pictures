import Foundation

public enum ClaudeError: LocalizedError, Equatable {
    case download
    case install(String)
    case signIn(String)
    case missing
    case installing
    case notSignedIn

    public var errorDescription: String? {
        switch self {
        case .download: "Claude Code could not be downloaded. Check your internet connection and try again."
        case .install(let reason): "Claude Code could not be installed. \(reason)"
        case .signIn(let reason): "The sign-in was not completed. \(reason)"
        case .missing: "Claude Code is not installed yet. Open Clean Pictures and choose Install."
        case .notSignedIn: "Sign in to Claude first with an account that has a paid plan: press Filter in Clean Pictures."
        case .installing: "Claude Code is still being installed. Try again when it is done."
        }
    }
}

/// Claude Code on this Mac: finds it, installs it and signs in.
public struct ClaudeCode: Sendable {
    public enum Status: Sendable, Equatable { case missing, signedOut, noSubscription, ready }

    /// Settings that would send the bill somewhere other than the subscription.
    public static let billingVariables = ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN",
                                          "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX", "CLAUDE_CODE_USE_FOUNDRY",
                                          "CLAUDE_CODE_USE_ANTHROPIC_AWS", "CLAUDE_CODE_USE_ANTHROPIC_GOOGLE_CLOUD",
                                          "CLAUDE_CODE_USE_MANTLE", "CLAUDE_CODE_USE_GATEWAY"]

    let home: URL
    let environment: [String: String]
    /// Where other ways of installing put it.
    let otherPlaces: [String]
    let installer: URL
    /// Seconds between two looks at whether the sign-in went through.
    let pause: TimeInterval

    public init(environment: [String: String] = ProcessInfo.processInfo.environment,
                otherPlaces: [String] = ["/opt/homebrew/bin/claude", "/usr/local/bin/claude"],
                installer: URL = URL(string: "https://claude.ai/install.sh")!, pause: TimeInterval = 2) {
        home = URL(fileURLWithPath: environment["HOME"] ?? NSHomeDirectory())
        self.environment = environment.filter { !Self.billingVariables.contains($0.key) }
        self.otherPlaces = otherPlaces
        self.installer = installer
        self.pause = pause
    }

    // MARK: - Status

    public func find() async -> URL? {
        let places = [home.appendingPathComponent(".local/bin/claude").path] + otherPlaces
        if let path = places.first(where: FileManager.default.isExecutableFile) { return URL(fileURLWithPath: path) }
        return await findInShell()
    }

    /// Someone who installed it in an unusual place has told their shell about it, not this app.
    private func findInShell() async -> URL? {
        let shell = environment["SHELL"] ?? "/bin/zsh"
        let answer = try? await run(URL(fileURLWithPath: shell), ["-ilc", "command -v claude"], limit: 10, keepsInputOpen: false)
        // A shell may greet first, and an alias is not a path.
        let path = answer?.output.split(separator: "\n").last.map(String.init) ?? ""
        return path.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: path) ? URL(fileURLWithPath: path) : nil
    }

    public func status() async -> Status {
        guard let claude = await find() else { return .missing }
        // A version that cannot tell counts as ready: the session in Terminal asks when something is missing.
        return await status(of: claude) ?? .ready
    }

    private struct Account: Decodable {
        let loggedIn: Bool
        let authMethod: String?
        let subscriptionType: String?
    }

    /// Nil when the program gives no clear answer.
    private func status(of claude: URL) async -> Status? {
        guard let answer = try? await run(claude, ["auth", "status"], limit: 30),
              let account = try? JSONDecoder().decode(Account.self, from: Data(answer.output.utf8))
        else { return nil }
        guard account.loggedIn else { return .signedOut }
        let usesSubscription = ["claude.ai", "oauth_token"].contains(account.authMethod ?? "claude.ai")
        return usesSubscription && account.subscriptionType != "free" ? .ready : .noSubscription
    }

    // MARK: - Setup

    /// Runs Anthropic's own installer. It puts everything in the home folder and needs no password.
    public func install() async throws {
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("install-\(UUID().uuidString).sh")
        defer { try? FileManager.default.removeItem(at: script) }
        try await downloadInstaller().write(to: script)
        let result = try await run(URL(fileURLWithPath: "/bin/bash"), [script.path], limit: 3600)
        guard result.status == 0 else { throw ClaudeError.install(Self.reason(result)) }
        guard await find() != nil else { throw ClaudeError.install("The installer finished, but Claude Code is not there.") }
    }

    private func downloadInstaller() async throws -> Data {
        do {
            let (data, response) = try await URLSession.shared.data(from: installer)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 200
            // Some networks answer every address with a page of their own.
            guard code == 200, data.starts(with: Data("#!".utf8)) else { throw ClaudeError.download }
            return data
        } catch {
            try Task.checkCancellation()
            throw ClaudeError.download
        }
    }

    /// Opens the sign-in page in the browser and waits until the user has finished there.
    public func signIn() async throws {
        guard let claude = await find() else { throw ClaudeError.missing }
        // After signing out, an account without a paid plan is an outcome too.
        let ends: [Status] = await status(of: claude) == .signedOut ? [.ready, .noSubscription] : [.ready]
        try await withThrowingTaskGroup(of: Subprocess.Result?.self) { group in
            group.addTask { try await run(claude, ["auth", "login", "--claudeai"], limit: 900) }
            group.addTask {
                // The program may wait for a key press after it has succeeded, so its end is not the only sign.
                while true {
                    try await Task.sleep(for: .seconds(pause))
                    if let now = await status(of: claude), ends.contains(now) { return nil }
                }
            }
            defer { group.cancelAll() }
            let first = try await group.next()
            try Task.checkCancellation()
            guard let result = first ?? nil else { return }
            if await status(of: claude) == .signedOut { throw ClaudeError.signIn(Self.reason(result)) }
        }
    }

    // MARK: - Helpers

    private func run(_ program: URL, _ arguments: [String], limit: TimeInterval,
                     keepsInputOpen: Bool = true) async throws -> Subprocess.Result {
        // An app started from Finder knows few folders. A program may need others from its own folder.
        let folders = [program.deletingLastPathComponent().path, environment["PATH"], "/usr/bin:/bin:/usr/sbin:/sbin"]
        let known = environment.merging(["HOME": home.path, "PATH": folders.compactMap { $0 }.joined(separator: ":")]) { $1 }
        return try await Subprocess(executable: program, arguments: arguments, environment: known, limit: limit,
                                    keepsInputOpen: keepsInputOpen).run()
    }

    /// The last thing the program said, which is usually what went wrong.
    private static func reason(_ result: Subprocess.Result) -> String {
        if result.timedOut { return "It took too long." }
        let lines = (result.output + "\n" + result.errors).split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.last { !$0.isEmpty } ?? "Please try again."
    }
}
