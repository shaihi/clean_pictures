import XCTest
@testable import CleanKit

/// Uses small shell scripts in place of the real programs and their installers.
final class AssistantProgramTests: XCTestCase {
    private var home: URL!
    private var place: URL { home.appendingPathComponent(".local/bin/claude") }

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("it's home \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: home) }

    private func claude(_ extra: [String: String] = [:], others: [String] = [], installer: URL? = nil) -> AssistantProgram {
        AssistantProgram(.claude, environment: ["HOME": home.path, "SHELL": "/bin/bash"].merging(extra) { $1 }, otherPlaces: others,
                   installer: installer ?? home.appendingPathComponent("install.sh"), pause: 0.1)
    }

    private func write(_ script: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/bash\n\(script)\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    }

    private func answer(_ json: String) throws { try write("echo '\(json)'", to: place) }

    func testTellsWhatIsMissing() async throws {
        let cases: [(String, AssistantProgram.Status)] = [
            (#"{"loggedIn": false, "authMethod": "none"}"#, .signedOut),
            (#"{"loggedIn": true, "authMethod": "claude.ai", "subscriptionType": "max"}"#, .ready),
            (#"{"loggedIn": true, "authMethod": "claude.ai", "subscriptionType": "free"}"#, .noSubscription),
            (#"{"loggedIn": true, "authMethod": "api_key"}"#, .noSubscription),
            ("error: unknown command", .ready),
        ]
        let before = await claude().status()
        XCTAssertEqual(before, .missing)
        for (json, expected) in cases {
            try answer(json)
            let status = await claude().status()
            XCTAssertEqual(status, expected, json)
        }
    }

    func testFindsCopiesInstalledInOtherWays() async throws {
        let other = home.appendingPathComponent("brew/claude")
        try write("true", to: other)
        let known = await claude(others: [other.path]).find()
        XCTAssertEqual(known?.path, other.path)
        // Only the shell knows this one, and it greets first.
        try Data("echo Welcome\nexport PATH='\(home.path.replacingOccurrences(of: "'", with: "'\\''"))/brew':$PATH\n".utf8)
            .write(to: home.appendingPathComponent(".bash_profile"))
        let hidden = await claude().find()
        XCTAssertEqual(hidden?.path, other.path)
    }

    func testAKeyInTheEnvironmentDoesNotCount() async throws {
        try write(#"[ -z "$ANTHROPIC_API_KEY" ] && echo '{"loggedIn": false}' || echo '{"loggedIn": true}'"#, to: place)
        let status = await claude(["ANTHROPIC_API_KEY": "x"]).status()
        XCTAssertEqual(status, .signedOut)
    }

    func testInstallsWithTheOfficialScript() async throws {
        let installer = home.appendingPathComponent("install.sh")
        try write("mkdir -p \"$HOME/.local/bin\" && printf '#!/bin/bash\\n' > \"$HOME/.local/bin/claude\" && chmod +x \"$HOME/.local/bin/claude\"",
                  to: installer)
        try await claude().install()
        let found = await claude().find()
        XCTAssertEqual(found?.path, place.path)
    }

    func testReportsWhyAnInstallationFailed() async throws {
        let installer = home.appendingPathComponent("install.sh")
        await assertThrows(.download(.claude)) { try await self.claude().install() }
        try Data("<html>Log in to this Wi-Fi</html>".utf8).write(to: installer)
        await assertThrows(.download(.claude)) { try await self.claude().install() }
        try write("echo Starting; echo 'Disk is full' >&2; exit 1", to: installer)
        await assertThrows(.install(.claude, "Disk is full")) { try await self.claude().install() }
    }

    /// The real program is not certain to end by itself after the browser has finished.
    func testSignInEndsWhenTheAccountIsReady() async throws {
        try write("""
        if [ "$2" = login ]; then sleep 0.3; touch "$HOME/in"; exec sleep 60; fi
        [ -e "$HOME/in" ] && echo '{"loggedIn": true, "subscriptionType": "pro"}' || echo '{"loggedIn": false}'
        """, to: place)
        let start = Date()
        try await claude().signIn()
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    func testSignInGoesOnWhenOneAnswerIsUnclear() async throws {
        try write("""
        if [ "$2" = login ]; then touch "$HOME/started"; sleep 1; touch "$HOME/in"; exec sleep 60; fi
        [ -e "$HOME/in" ] && { echo '{"loggedIn": true, "subscriptionType": "pro"}'; exit; }
        [ -e "$HOME/started" ] && echo 'busy' || echo '{"loggedIn": false}'
        """, to: place)
        try await claude().signIn()
        XCTAssert(FileManager.default.fileExists(atPath: home.appendingPathComponent("in").path))
    }

    func testSignInEndsWithAFreeAccount() async throws {
        try write("""
        if [ "$2" = login ]; then touch "$HOME/in"; exec sleep 60; fi
        [ -e "$HOME/in" ] && echo '{"loggedIn": true, "subscriptionType": "free"}' || echo '{"loggedIn": false}'
        """, to: place)
        let start = Date()
        try await claude().signIn()
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    func testStopsAProgramThatRefusesToEnd() async throws {
        let program = home.appendingPathComponent("stubborn")
        try write("trap '' TERM; printf 'caf\\xe9'; while true; do sleep 0.1; done", to: program)
        let start = Date()
        // Long enough for the program to start and set its trap, also on a busy machine.
        let result = try await Subprocess(executable: program, environment: [:], limit: 2).run()
        XCTAssert(result.timedOut)
        XCTAssert(result.output.hasPrefix("caf")) // Not valid text, but no reason to fail.
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    func testReportsASignInThatFailed() async throws {
        try write("[ \"$2\" = login ] && { echo 'Login was denied'; exit 1; }; echo '{\"loggedIn\": false}'", to: place)
        await assertThrows(.signIn("Login was denied")) { try await self.claude().signIn() }
    }

    func testCancellingEndsEverythingThatWasStarted() async throws {
        let installer = home.appendingPathComponent("install.sh")
        try write("sleep 60 & echo $! > \"$HOME/child\"; wait", to: installer)
        let task = Task { try await claude().install() }
        let file = home.appendingPathComponent("child")
        var child: pid_t?
        for _ in 0..<50 where child == nil {
            try await Task.sleep(for: .milliseconds(100))
            child = (try? String(contentsOf: file, encoding: .utf8)).flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        task.cancel()
        do { try await task.value; XCTFail("not cancelled") } catch { XCTAssert(error is CancellationError, "\(error)") }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(kill(try XCTUnwrap(child), 0), -1)
    }

    private func assertThrows(_ expected: AssistantError, _ work: () async throws -> Void) async {
        do { try await work(); XCTFail("no error") } catch { XCTAssertEqual(error as? AssistantError, expected) }
    }
}
