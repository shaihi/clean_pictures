import Foundation

/// Who suggests what to delete. Each one is a program of its company that runs on the user's own plan.
public enum Assistant: String, CaseIterable, Identifiable, Sendable {
    case claude, codex, gemini

    /// It found the most in the comparison in the README.
    public static let standard = Assistant.claude

    public var id: Self { self }

    /// The name in the menu.
    public var title: String {
        switch self {
        case .claude: "Claude Opus"
        case .codex: "GPT (Codex)"
        case .gemini: "Gemini"
        }
    }

    /// The short name on buttons, as in "Filter with Opus".
    public var model: String {
        switch self {
        case .claude: "Opus"
        case .codex: "GPT"
        case .gemini: "Gemini"
        }
    }

    public var company: String {
        switch self {
        case .claude: "Anthropic"
        case .codex: "OpenAI"
        case .gemini: "Google"
        }
    }

    /// What the user signs in to.
    public var account: String {
        switch self {
        case .claude: "Claude"
        case .codex: "ChatGPT"
        case .gemini: "Google"
        }
    }

    public var program: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Antigravity CLI"
        }
    }

    public var megabytes: Int {
        switch self {
        case .claude: 340
        case .codex: 440
        case .gemini: 300
        }
    }

    public var plans: URL {
        switch self {
        case .claude: URL(string: "https://claude.com/pricing")!
        case .codex: URL(string: "https://learn.chatgpt.com/docs/pricing")!
        case .gemini: URL(string: "https://antigravity.google/docs/plans/")!
        }
    }

    public var planAdvice: String {
        switch self {
        case .claude: "You need a paid Claude plan, such as Pro or Max."
        case .codex: "You need a paid ChatGPT plan, such as Plus or Pro."
        case .gemini: "A free Google account works but has a low limit. Google AI Pro and Ultra have higher ones."
        }
    }

    /// Why an account that is signed in cannot be used.
    public var unsuitableAccount: String {
        switch self {
        case .claude: "The account you are signed in with has no paid plan. Use one that has, such as Pro or Max."
        case .codex: "Codex is signed in with an API key, which is billed separately. Sign in with ChatGPT instead."
        case .gemini: "This account cannot be used. Sign in with another Google account."
        }
    }

    // MARK: - The program

    var command: String {
        switch self {
        case .claude: "claude"
        case .codex: "codex"
        case .gemini: "agy"
        }
    }

    var installer: URL {
        switch self {
        case .claude: URL(string: "https://claude.ai/install.sh")!
        case .codex: URL(string: "https://chatgpt.com/codex/install.sh")!
        case .gemini: URL(string: "https://antigravity.google/cli/install.sh")!
        }
    }

    var statusArguments: [String] {
        switch self {
        case .claude: ["--settings", Self.claudeSettings, "auth", "status"]
        case .codex: ["login", "status"]
        case .gemini: ["login", "--status"]
        }
    }

    var signInArguments: [String] {
        self == .claude ? ["--settings", Self.claudeSettings, "auth", "login", "--claudeai"] : ["login"]
    }

    /// Settings that would send the bill, or the photos, somewhere other than the user's plan.
    public var billingVariables: [String] {
        switch self {
        case .claude: ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN",
                       "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX", "CLAUDE_CODE_USE_FOUNDRY",
                       "CLAUDE_CODE_USE_ANTHROPIC_AWS", "CLAUDE_CODE_USE_ANTHROPIC_GOOGLE_CLOUD",
                       "CLAUDE_CODE_USE_MANTLE", "CLAUDE_CODE_USE_GATEWAY",
                       // The base URLs of Bedrock, Vertex and Foundry only count with the switches above.
                       "ANTHROPIC_BASE_URL", "ANTHROPIC_UNIX_SOCKET", "CLAUDE_CODE_API_BASE_URL", "CLAUDE_CODE_CUSTOM_OAUTH_URL"]
        case .codex: ["OPENAI_API_KEY", "CODEX_API_KEY", "CODEX_ACCESS_TOKEN", "OPENAI_BASE_URL",
                      "CODEX_REFRESH_TOKEN_URL_OVERRIDE", "CODEX_REVOKE_TOKEN_URL_OVERRIDE", "CODEX_AUTHAPI_BASE_URL",
                      "CODEX_AGENT_IDENTITY_AUTHAPI_BASE_URL", "CODEX_APP_SERVER_CHATGPT_BASE_URL", "CODEX_APP_SERVER_LOGIN_ISSUER"]
        case .gemini: ["GEMINI_API_KEY", "GOOGLE_API_KEY", "GOOGLE_GEMINI_BASE_URL", "AGY_ADC_AUTH",
                       "GOOGLE_CLOUD_PROJECT", "GOOGLE_CLOUD_QUOTA_PROJECT",
                       "CLOUD_CODE_URL", "AGY_LLM_GATEWAY_URL", "AGY_LLM_GATEWAY_PROXY_URL", "JETSKI_SERVICE_ENDPOINT_URL",
                       "USER_INFO_OVERRIDE_URL", "ANTIGRAVITY_LS_ADDR"]
        }
    }

    /// For every run of Claude. The `env` of `~/.claude.json` applies whatever `--setting-sources` says, and only
    /// settings given on the command line override it.
    public static var claudeSettings: String {
        let env = Assistant.claude.billingVariables
            .map { "\"\($0)\":\"\($0 == "ANTHROPIC_BASE_URL" ? "https://api.anthropic.com" : "")\"" }
        return "{\"env\":{\(env.joined(separator: ","))}}"
    }

    private struct ClaudeAccount: Decodable {
        let loggedIn: Bool
        let authMethod: String?
        let subscriptionType: String?
    }

    /// Reads what the program says about the account. Nil when that is not clear.
    func status(from answer: Subprocess.Result) -> AssistantProgram.Status? {
        // Codex answers where errors go.
        let text = answer.output + "\n" + answer.errors
        switch self {
        case .claude:
            guard let account = try? JSONDecoder().decode(ClaudeAccount.self, from: Data(answer.output.utf8)) else { return nil }
            guard account.loggedIn else { return .signedOut }
            let usesSubscription = ["claude.ai", "oauth_token"].contains(account.authMethod ?? "claude.ai")
            return usesSubscription && account.subscriptionType != "free" ? .ready : .noSubscription
        case .codex:
            if text.contains("Not logged in") { return .signedOut }
            if text.contains("API key") { return .noSubscription }
            return text.contains("ChatGPT") ? .ready : nil
        case .gemini:
            if text.localizedCaseInsensitiveContains("not signed in") { return .signedOut }
            return answer.status == 0 && text.contains("Signed in") ? .ready : nil
        }
    }
}
