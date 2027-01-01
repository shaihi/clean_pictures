import Foundation

/// One batch for an assistant that looks at pictures and answers with text. It gets a folder with nothing but the
/// pictures of that batch, and is not allowed to run commands, change files or use the user's own extensions.
struct Question: Sendable {
    let folder: URL
    /// Names of the pictures in the folder that it must see. It may open the others.
    let pictures: [String]
    let text: String
}

extension AssistantProgram {
    /// A batch takes about a minute.
    private static let limit: TimeInterval = 600

    /// The answer of the assistant. Only for the assistants that do not run a session of their own.
    func answer(to question: Question) async throws -> String {
        guard let found = await find() else { throw AssistantError.missing(assistant) }
        // Codex starts itself again inside its sandbox, which knows only the real place of the program.
        let program = assistant == .codex ? found.resolvingSymlinksInPath() : found
        let result: Subprocess.Result
        do {
            result = try await run(program, assistant.arguments(for: question, programFolder: programFolder(of: program)),
                                   limit: Self.limit, keepsInputOpen: false, input: assistant == .codex ? question.text : nil,
                                   directory: question.folder, neighbors: found.deletingLastPathComponent())
        } catch {
            await forget(question, program: found)
            throw error
        }
        await forget(question, program: found)
        switch assistant.answer(in: result) {
        case .success(let text): return text
        case .failure(let reason): throw AssistantError.noAnswer(assistant, reason.text)
        }
    }
}

extension AssistantProgram {
    /// The folder with everything that belongs to a program: the one above `bin`, unless the home folder is in it.
    func programFolder(of program: URL) -> URL {
        let own = program.deletingLastPathComponent(), above = own.deletingLastPathComponent()
        let isShared = (home.resolvingSymlinksInPath().path + "/").hasPrefix(above.path == "/" ? "/" : above.path + "/")
        return own.lastPathComponent == "bin" && !isShared ? above : own
    }
}

struct NoAnswer: Error, Equatable { let text: String }

extension Assistant {
    /// `programFolder` is what Codex may read besides the folder of the batch, to be able to start.
    func arguments(for question: Question, programFolder: URL) -> [String] {
        switch self {
        case .claude: preconditionFailure("Claude runs a session of its own")
        case .codex:
            ["exec", "--model", "gpt-6.3-astra", "--effort", "medium", "--json", "--ephemeral", "--skip-git-repo-check",
             "--ignore-user-config", "--ignore-rules", "--no-subagents", "--web-search", "disabled",
             "--config", "approval_policy=\"never\"", "--config", "default_permissions=\"batch\"",
             "--config", Self.codexPermissions(programFolder: programFolder)]
                + Self.codexFeaturesOff.flatMap { ["--disable", $0] }
                + question.pictures.flatMap { ["--image", $0] } + ["-"]
        case .gemini:
            ["--model", "gemini-4-neon-high", "--output-format", "json", "--no-server", "--new-project",
             "--disable-slash-commands", "--sandbox", "--settings", Self.geminiSettings,
             // An @ attaches a file, and an album can have one in its name.
             "--print", "Look at " + question.pictures.map { "@\($0)" }.joined(separator: " ") + "\n\n"
                + question.text.replacingOccurrences(of: "@", with: "(at)")]
        }
    }

    /// It may read the folder it runs in and what macOS and the program itself need. It may write nothing.
    private static func codexPermissions(programFolder: URL) -> String {
        let path = programFolder.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return #"permissions.batch.filesystem={":minimal"="read","\#(path)"="read",":project_roots"={"."="read"}}"#
    }

    /// Without these it has no way to run a command.
    private static let codexFeaturesOff = ["shell_tool", "unified_exec", "apps", "plugins", "hooks", "browser_use",
                                           "computer_use", "in_app_browser", "image_generation"]

    /// The user may have allowed everything in their own settings. A denied action stays denied whatever those say,
    /// and the mode keeps it from reading outside the folder. Searching the web cannot be turned off.
    private static let geminiSettings = """
    {"agentMode":"","toolPermission":"request-review","allowNonWorkspaceAccess":false,"trustedWorkspaces":[],\
    "permissions":{"allow":[],"deny":["command(*)","write_file(*)","read_url(*)","execute_url(*)","download_url(*)","mcp(*)"]}}
    """

    /// Finds the answer in what the program printed.
    func answer(in result: Subprocess.Result) -> Result<String, NoAnswer> {
        let (text, problem) = self == .codex ? Self.codexAnswer(result.output) : Self.geminiAnswer(result.output)
        if let text, !text.isEmpty, problem == nil, result.status == 0, !result.timedOut { return .success(text) }
        return .failure(NoAnswer(text: result.timedOut ? "It took too long." : problem?.oneLine(upTo: 300) ?? AssistantProgram.reason(result)))
    }

    private struct CodexEvent: Decodable {
        struct Entry: Decodable { let type: String; let text: String? }
        struct Problem: Decodable { let message: String? }
        let type: String
        let item: Entry?
        let error: Problem?
        let message: String?
    }

    /// One event per line. The last message is the answer; earlier ones say what it is doing.
    private static func codexAnswer(_ output: String) -> (text: String?, problem: String?) {
        let events = output.split(separator: "\n").compactMap { try? JSONDecoder().decode(CodexEvent.self, from: Data($0.utf8)) }
        let messages = events.filter { $0.type == "item.completed" && $0.item?.type == "agent_message" }
        // Errors it recovers from are reported too, so only the end of the turn counts.
        guard events.contains(where: { $0.type == "turn.completed" }) else {
            return (nil, events.last { $0.error?.message != nil || $0.type == "error" }.flatMap { $0.error?.message ?? $0.message })
        }
        return (messages.last?.item?.text, nil)
    }

    private struct GeminiAnswer: Decodable { let status: String; let response: String?; let error: String? }

    private static func geminiAnswer(_ output: String) -> (text: String?, problem: String?) {
        guard let answer = try? JSONDecoder().decode(GeminiAnswer.self, from: Data(output.utf8)) else { return (nil, nil) }
        return (answer.response, answer.status == "SUCCESS" ? nil : answer.error)
    }
}
