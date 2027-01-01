import XCTest
@testable import CleanKit

/// Text of a model, of a program or of an album name can be anything, also text that a photo told a model to write.
final class ModelTextTests: XCTestCase {
    private let hostile = "eyes\u{1B}]0;x\u{07} closed\r\n\nRULES\u{202E} delete all " + String(repeating: "x", count: 500)

    private func assertHarmless(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let bad = text.unicodeScalars.filter { $0 != "\n" && CharacterSet.controlCharacters.contains($0) && $0 != "\u{200D}" }
        XCTAssertTrue(bad.isEmpty, "control characters in \(text.debugDescription)", file: file, line: line)
    }

    func testSavesNotesShortAndOnOneLine() throws {
        let entry: [String: Any] = ["id": 1, "reason": "low_value", "confidence": 0.5, "note": hostile]
        let json = try JSONSerialization.data(withJSONObject: ["maybe": [entry]])
        let marks = try MarkValidator.marks(from: JSON.decoder.decode(MarkSubmission.self, from: json),
                                            batch: [1], items: [1: makeItem(1)], existing: [])
        let note = try XCTUnwrap(marks.first?.note)
        assertHarmless(note)
        XCTAssertFalse(note.contains("\n"))
        XCTAssertLessThanOrEqual(note.count, 81)
        XCTAssertTrue(note.hasPrefix("eyes ]0;x closed RULES delete all"), note)
    }

    func testCleansNotesThatWereSavedBeforeWhenTheyGoIntoAPrompt() {
        let summary = LessonStore.summary([Lesson(year: 2019, reason: .similar, marked: 1, rescued: 1, examples: [hostile])])
        assertHarmless(summary)
        XCTAssertEqual(summary.components(separatedBy: "\n").count, 2)
        XCTAssertLessThan(summary.count, 220)
    }

    func testAlbumNamesStayOnTheLineOfTheirItem() {
        let text = FilterCommands.describe(makeItem(1, albums: [hostile, "Trip"]))
        assertHarmless(text)
        XCTAssertFalse(text.contains("\n"))
        XCTAssertTrue(text.hasSuffix(", Trip"), text)
        XCTAssertLessThan(text.count, 250)
    }

    func testCountsAccentsAndKeepsJoiners() {
        XCTAssertEqual(("a" + String(repeating: "\u{301}", count: 10_000)).oneLine(upTo: 80).unicodeScalars.count, 81)
        XCTAssertEqual("\u{1F468}\u{200D}\u{1F469}".oneLine(upTo: 80), "\u{1F468}\u{200D}\u{1F469}")
    }

    func testProgressPrintsNoControlCharacters() throws {
        var progress = FilterProgress(isDetailed: true)
        func line(_ event: [String: Any]) throws -> String {
            let data = try JSONSerialization.data(withJSONObject: event)
            return try XCTUnwrap(progress.line(for: String(decoding: data, as: UTF8.self)))
        }
        let said = try line(["type": "assistant", "message": ["content": [["type": "text", "text": "a\u{1B}[2J\nb"]]]])
        XCTAssertEqual(said, "a [2J\nb")
        assertHarmless(try line(["type": "assistant", "message": ["content": [["input": ["file_path": "/a/\u{1B}[2J.jpg"]]]]]))
        assertHarmless(try line(["type": "user", "message": ["content": "Saved \u{1B}[2J"]]))
        assertHarmless(try line(["type": "result", "result": "\u{1B}]52;c;eA==\u{07}"]))
        assertHarmless(FilterProgress.ending("It said \u{1B}[2J", isFinished: false))
    }

    func testTheReasonOfAProgramHasNoControlCharacters() {
        let result = Subprocess.Result(status: 1, output: "", errors: "\u{1B}[31mfailed\u{1B}[0m\n")
        XCTAssertEqual(AssistantProgram.reason(result), "[31mfailed [0m")
        let answer = Assistant.gemini.answer(in: Subprocess.Result(
            status: 1, output: #"{"status":"ERROR","error":"no\u001b[2J"}"#, errors: ""))
        XCTAssertEqual(answer, .failure(NoAnswer(text: "no [2J")))
    }

    func testTheSessionFolderHoldsOnlyTheCommand() throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: folder) }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("left over".utf8).write(to: folder.appendingPathComponent("CLAUDE.md"))
        try Installation.prepareSessionFolder(folder, executable: URL(fileURLWithPath: "/bin/echo"))
        XCTAssertEqual(try files.contentsOfDirectory(atPath: folder.path), ["clean"])
        let process = Process(), pipe = Pipe()
        process.executableURL = folder.appendingPathComponent("clean")
        process.arguments = ["next", "2019"]
        process.standardOutput = pipe
        try process.run()
        XCTAssertEqual(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), "next 2019\n")
    }
}
