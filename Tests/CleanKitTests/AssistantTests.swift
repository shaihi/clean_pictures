import XCTest
@testable import CleanKit

final class AssistantTests: XCTestCase {
    private func result(_ output: String, errors: String = "", status: Int32 = 0, timedOut: Bool = false) -> Subprocess.Result {
        Subprocess.Result(status: status, output: output, errors: errors, timedOut: timedOut)
    }

    /// The texts are what codex 0.180 and agy 1.6 print.
    func testReadsTheAccountOfCodexAndGemini() {
        let cases: [(Assistant, Subprocess.Result, AssistantProgram.Status?)] = [
            (.codex, result("", errors: "Logged in using ChatGPT"), .ready),
            (.codex, result("", errors: "Not logged in", status: 1), .signedOut),
            (.codex, result("", errors: "API key configured - sk-***"), .noSubscription),
            (.codex, result("", errors: "error: unrecognized subcommand", status: 2), nil),
            (.gemini, result("Signed in as someone@example.com (Google OAuth)."), .ready),
            (.gemini, result("", errors: "Error: not signed in; run 'agy login' to sign in", status: 1), .signedOut),
            (.gemini, result("", errors: "flag provided but not defined: -status", status: 2), nil),
        ]
        for (assistant, answer, expected) in cases {
            XCTAssertEqual(assistant.status(from: answer), expected, "\(assistant): \(answer)")
        }
    }

    func testEveryAssistantHasItsOwnProgramAndInstaller() {
        XCTAssertEqual(Assistant.standard, .claude)
        XCTAssertEqual(Set(Assistant.allCases.map(\.command)).count, 3)
        for assistant in Assistant.allCases {
            XCTAssertEqual(assistant.installer.scheme, "https")
            XCTAssertFalse(assistant.billingVariables.isEmpty)
        }
    }

    func testLeavesOutSettingsThatSendRequestsElsewhere() {
        let redirects: [Assistant: [String]] = [
            .claude: ["ANTHROPIC_BASE_URL", "ANTHROPIC_UNIX_SOCKET", "CLAUDE_CODE_API_BASE_URL", "CLAUDE_CODE_CUSTOM_OAUTH_URL"],
            .codex: ["CODEX_REFRESH_TOKEN_URL_OVERRIDE", "CODEX_REVOKE_TOKEN_URL_OVERRIDE", "CODEX_AUTHAPI_BASE_URL"],
            .gemini: ["CLOUD_CODE_URL", "AGY_LLM_GATEWAY_URL", "JETSKI_SERVICE_ENDPOINT_URL", "USER_INFO_OVERRIDE_URL"],
        ]
        for (assistant, names) in redirects {
            XCTAssertTrue(Set(names).isSubset(of: assistant.billingVariables), "\(assistant)")
            let program = AssistantProgram(assistant, environment: Dictionary(uniqueKeysWithValues: names.map { ($0, "x") })
                .merging(["HOME": "/x", "HTTPS_PROXY": "proxy"]) { $1 })
            XCTAssertEqual(program.environment, ["HOME": "/x", "HTTPS_PROXY": "proxy"])
        }
    }

    /// The `env` of `~/.claude.json` counts even when only the project's settings are read.
    func testTheClaudeSessionOverridesTheEnvironmentOfItsConfigFile() throws {
        let values = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(Assistant.claudeSettings.utf8)) as? [String: [String: String]])
        let env = try XCTUnwrap(values["env"])
        XCTAssertEqual(Set(env.keys), Set(Assistant.claude.billingVariables))
        XCTAssertEqual(env["ANTHROPIC_BASE_URL"], "https://api.anthropic.com")
        XCTAssertTrue(env.filter { $0.key != "ANTHROPIC_BASE_URL" }.values.allSatisfy(\.isEmpty))
    }

    func testCodexCannotRunCommandsAndReadsOnlyTheBatch() throws {
        let question = Question(folder: URL(fileURLWithPath: "/x"), pictures: ["sheet.jpg", "video-3.jpg"], text: "Judge")
        let arguments = Assistant.codex.arguments(for: question, programFolder: URL(fileURLWithPath: "/apps/my \"codex\""))
        let disabled = zip(arguments, arguments.dropFirst()).filter { $0.0 == "--disable" }.map(\.1)
        XCTAssertTrue(Set(["shell_tool", "unified_exec", "apps", "plugins", "hooks"]).isSubset(of: disabled))
        let settings = zip(arguments, arguments.dropFirst()).filter { $0.0 == "--config" }.map(\.1)
        XCTAssertTrue(settings.contains(#"default_permissions="batch""#))
        XCTAssertTrue(settings.contains(
            #"permissions.batch.filesystem={":minimal"="read","/apps/my \"codex\""="read",":project_roots"={"."="read"}}"#), "\(settings)")
        XCTAssertFalse(arguments.contains("--sandbox"), "it would replace the permissions with reading everything")
        XCTAssertTrue(arguments.contains("--ignore-user-config"))
        XCTAssertEqual(zip(arguments, arguments.dropFirst()).filter { $0.0 == "--image" }.map(\.1), question.pictures)
        XCTAssertFalse(arguments.contains("Judge"), "the text goes through the input")
    }

    func testGeminiIsDeniedEverythingButLooking() throws {
        let question = Question(folder: URL(fileURLWithPath: "/x"), pictures: ["sheet.jpg"], text: "Judge\nalbums: @/etc/hosts")
        let arguments = Assistant.gemini.arguments(for: question, programFolder: URL(fileURLWithPath: "/apps"))
        let settings = arguments[try XCTUnwrap(arguments.firstIndex(of: "--settings")) + 1]
        let values = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(settings.utf8)) as? [String: Any])
        let denied = try XCTUnwrap((values["permissions"] as? [String: [String]])?["deny"])
        XCTAssertEqual(Set(denied), ["command(*)", "write_file(*)", "read_url(*)", "execute_url(*)", "download_url(*)", "mcp(*)"])
        XCTAssertEqual(values["toolPermission"] as? String, "request-review")
        XCTAssertEqual(values["agentMode"] as? String, "", "the automatic mode may read outside the folder")
        XCTAssertEqual(values["allowNonWorkspaceAccess"] as? Bool, false)
        XCTAssertFalse(arguments.contains("--dangerously-skip-permissions"))
        XCTAssertEqual(arguments.last, "Look at @sheet.jpg\n\nJudge\nalbums: (at)/etc/hosts", "only the pictures are attached")
    }

    func testFindsTheAnswerOfCodex() {
        let good = """
        {"type":"thread.started","thread_id":"1"}
        {"type":"item.completed","item":{"type":"agent_message","text":"I will look."}}
        {"type":"error","message":"Reconnecting"}
        {"type":"item.completed","item":{"type":"agent_message","text":"{\\"keep\\":[1]}"}}
        {"type":"turn.completed","usage":{}}
        """
        XCTAssertEqual(Assistant.codex.answer(in: result(good)), .success(#"{"keep":[1]}"#))
        let limit = #"{"type":"turn.failed","error":{"message":"You've hit your usage limit."}}"#
        XCTAssertEqual(Assistant.codex.answer(in: result(limit, status: 1)), .failure(NoAnswer(text: "You've hit your usage limit.")))
        XCTAssertEqual(Assistant.codex.answer(in: result("", errors: "error: unknown model", status: 1)),
                       .failure(NoAnswer(text: "error: unknown model")))
        XCTAssertEqual(Assistant.codex.answer(in: result("", timedOut: true)), .failure(NoAnswer(text: "It took too long.")))
    }

    func testFindsTheAnswerOfGemini() {
        XCTAssertEqual(Assistant.gemini.answer(in: result(#"{"status":"SUCCESS","response":"{}"}"#)), .success("{}"))
        XCTAssertEqual(Assistant.gemini.answer(in: result(#"{"status":"ERROR","response":"","error":"Quota reached"}"#, status: 1)),
                       .failure(NoAnswer(text: "Quota reached")))
        // A refused action ends the turn without an answer, but as a success.
        XCTAssertEqual(Assistant.gemini.answer(in: result(#"{"status":"SUCCESS","response":""}"#, errors: "agy: no output produced")),
                       .failure(NoAnswer(text: "agy: no output produced")))
    }

    func testTheFolderOfAProgramNeverIncludesTheHomeFolder() {
        let codex = AssistantProgram(.codex, environment: ["HOME": "/Users/me"], otherPlaces: [])
        let cases = [
            "/opt/homebrew/Caskroom/codex/1.0/bin/codex": "/opt/homebrew/Caskroom/codex/1.0",
            "/Users/me/.codex/packages/1.0/bin/codex": "/Users/me/.codex/packages/1.0",
            "/Users/me/bin/codex": "/Users/me/bin", "/bin/codex": "/bin", "/Users/me/tools/codex": "/Users/me/tools",
        ]
        for (program, folder) in cases {
            XCTAssertEqual(codex.programFolder(of: URL(fileURLWithPath: program)).path, folder, program)
        }
    }

    func testAsksInTheFolderOfTheBatchWithoutKeys() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = home.appendingPathComponent("batch"), program = home.appendingPathComponent(".local/bin/codex")
        defer { try? FileManager.default.removeItem(at: home) }
        for directory in [folder, program.deletingLastPathComponent()] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try Data("""
        #!/bin/bash
        echo "{\\"type\\":\\"item.completed\\",\\"item\\":{\\"type\\":\\"agent_message\\",\\"text\\":\\"$(basename "$PWD") $(cat) [$OPENAI_API_KEY]\\"}}"
        echo '{"type":"turn.completed"}'
        """.utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        let codex = AssistantProgram(.codex, environment: ["HOME": home.path, "OPENAI_API_KEY": "secret"], otherPlaces: [])
        let answer = try await codex.answer(to: Question(folder: folder, pictures: [], text: "Judge"))
        XCTAssertEqual(answer, "batch Judge []")
    }
}
