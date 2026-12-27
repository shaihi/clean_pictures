import XCTest
@testable import CleanKit

/// Runs a stand-in for the Antigravity CLI that keeps the same files as the real one.
final class GeminiHistoryTests: XCTestCase {
    private static let id = "03e632de-736a-48f3-b963-00ac95aa88a6"
    private static let other = "452a54f1-489b-444c-8cd3-86823c057107"

    private var home: URL!
    private var batch: URL!
    private var history: URL { home.appendingPathComponent(".gemini/antigravity-cli") }
    private var gemini: AssistantProgram { AssistantProgram(.gemini, environment: ["HOME": home.path], otherPlaces: []) }

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        batch = home.appendingPathComponent("clean-batch-1")
        try write("", to: batch.appendingPathComponent("sheet.jpg"))
        try write("{}", to: history.appendingPathComponent("brain/\(Self.other)/photo.jpg"))
        try write("{}", to: home.appendingPathComponent(".gemini/config/projects/theirs.json"))
    }

    override func tearDown() { try? FileManager.default.removeItem(at: home) }

    private func write(_ text: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private func installProgram(ending: String) throws {
        let program = home.appendingPathComponent(".local/bin/agy")
        try write("""
        #!/bin/bash
        cd "$HOME/.gemini" || exit 1
        if [ "$1" = conversations ]; then echo "$*" >> "$HOME/cleaned"; exit 0; fi
        mkdir -p antigravity-cli/{brain/\(Self.id)/.tempmediaStorage,conversations,cache}
        touch antigravity-cli/brain/\(Self.id)/.tempmediaStorage/photo.jpg antigravity-cli/conversations/\(Self.id).db{,-wal}
        echo '{"folderUri":"file://\(batch.path)"}' > config/projects/ours.json
        echo '{"/elsewhere":"\(Self.other)","/private\(batch.path)":"\(Self.id)"}' > antigravity-cli/cache/last_conversations.json
        \(ending)
        """, to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
    }

    private func assertOnlyOursIsGone(line: UInt = #line) throws {
        let left = try FileManager.default.subpathsOfDirectory(atPath: home.appendingPathComponent(".gemini").path)
        XCTAssertEqual(left.filter { $0.contains(Self.id) || $0.hasSuffix("ours.json") }, [], line: line)
        XCTAssertTrue(left.contains { $0.hasSuffix("\(Self.other)/photo.jpg") }, line: line)
        XCTAssertTrue(left.contains { $0.hasSuffix("theirs.json") }, line: line)
        XCTAssertEqual(try String(contentsOf: home.appendingPathComponent("cleaned"), encoding: .utf8),
                       "conversations clean --yes \(Self.id)\n", line: line)
    }

    func testNothingOfABatchIsLeftAfterTheAnswer() async throws {
        try installProgram(ending: #"echo '{"status":"SUCCESS","response":"{}"}'"#)
        let answer = try await gemini.answer(to: Question(folder: batch, pictures: ["sheet.jpg"], text: "Judge"))
        XCTAssertEqual(answer, "{}")
        try assertOnlyOursIsGone()
    }

    func testNothingIsLeftWhenTheFilterIsStopped() async throws {
        try installProgram(ending: #"echo $$ > "$HOME/started"; exec sleep 60"#)
        let program = gemini, folder = batch!, started = home.appendingPathComponent("started")
        let task = Task { try await program.answer(to: Question(folder: folder, pictures: ["sheet.jpg"], text: "Judge")) }
        var process: Int32?
        for _ in 0..<100 where process == nil {
            try await Task.sleep(for: .milliseconds(50))
            process = (try? String(contentsOf: started, encoding: .utf8)).flatMap { Int32($0.trimmingCharacters(in: .newlines)) }
        }
        task.cancel()
        do { _ = try await task.value; XCTFail("it was stopped") } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        XCTAssertEqual(kill(try XCTUnwrap(process), 0), -1, "the program must not go on")
        try assertOnlyOursIsGone()
    }

    func testDeletesNothingForAnIdThatIsNotOne() throws {
        try write(#"{"/x/clean-batch-1":"../../../.."}"#, to: history.appendingPathComponent("cache/last_conversations.json"))
        XCTAssertNil(GeminiHistory(home: home).conversation(in: batch))
        XCTAssertNil(GeminiHistory(home: home).conversation(in: home.appendingPathComponent("clean-batch-2")))
    }
}
