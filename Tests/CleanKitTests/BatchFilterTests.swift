import XCTest
@testable import CleanKit

/// Marks a small period with an assistant that is only a function.
final class BatchFilterTests: XCTestCase {
    private static let good = #"{"keep":[1],"delete":[{"id":2,"reason":"similar","keeper":1,"confidence":0.9}],"maybe":[{"id":3,"reason":"pointless_video","confidence":0.5}]}"#

    private var directory: URL!
    private var store: YearStore!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = YearStore(dataDirectory: directory, period: Period(year: 2019))
        try store.prepare()
        try store.save(scan: YearScan(year: 2019, scannedAt: Date(), items: [
            makeItem(1, group: 1), makeItem(2, group: 1), makeItem(3, kind: .video),
        ]))
        for file in [store.preview(1), store.preview(2), store.preview(3), store.framesSheet(3)] {
            try ImageFile.save(smallPicture(), to: file, quality: 0.5)
        }
        try store.passEverything()
    }

    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    /// What was asked and reported, from any thread.
    private actor Record {
        var questions: [Question] = []
        var files: [[String]] = []
        func add(_ question: Question) -> Int {
            questions.append(question)
            files.append((try? FileManager.default.contentsOfDirectory(atPath: question.folder.path).sorted()) ?? [])
            return questions.count
        }
    }

    private func run(_ record: Record = Record(), _ answer: @escaping @Sendable (Int) throws -> String) async -> (text: String, isFinished: Bool) {
        let commands = FilterCommands(store: store, lessons: LessonStore(dataDirectory: directory))
        return await BatchFilter(commands: commands, pause: 0, report: { _ in }) { try answer(await record.add($0)) }.run()
    }

    func testMarksEverythingAndShowsOnlyTheBatch() async throws {
        let record = Record()
        let end = await run(record) { _ in "Here it is:\n```json\n\(Self.good)\n```" }
        XCTAssertTrue(end.isFinished)
        XCTAssertTrue(end.text.contains("press Review"))
        XCTAssertEqual(try store.marks().map(\.verdict), [.keep, .delete, .maybe])
        let files = await record.files, questions = await record.questions
        XCTAssertEqual(files, [["1.jpg", "2.jpg", "sheet.jpg", "video-3.jpg"]])
        XCTAssertEqual(questions[0].pictures, ["sheet.jpg", "video-3.jpg"])
        XCTAssertTrue(questions[0].text.contains("video 3: video-3.jpg"))
        XCTAssertFalse(questions[0].text.contains(directory.path), "no path outside the folder")
        XCTAssertFalse(questions[0].text.contains("./clean"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: questions[0].folder.path), "the copies are removed")
    }

    func testAsksAgainWithTheProblem() async throws {
        let record = Record()
        let end = await run(record) { [#"{"keep":[1]}"#, "Sorry, I cannot.", Self.good][$0 - 1] }
        XCTAssertTrue(end.isFinished)
        let texts = await record.questions.map(\.text)
        XCTAssertTrue(texts[1].contains("Missing items: [2, 3]"))
        XCTAssertTrue(texts[2].contains("There is no JSON in it.") && texts[2].contains("Sorry, I cannot."))
        XCTAssertFalse(texts[2].contains("Missing items"))
    }

    func testGivesUpOnABatchWithoutSavingAnyOfIt() async throws {
        let record = Record()
        let end = await run(record) { _ in #"{"keep":[1,2,99]}"# }
        XCTAssertFalse(end.isFinished)
        XCTAssertTrue(end.text.contains("Not in this batch: [99]") && end.text.contains("press Resume"), end.text)
        let count = await record.questions.count
        XCTAssertEqual(count, 3)
        XCTAssertTrue(try store.marks().isEmpty)
    }

    func testShowsWhatAnAssistantSaidInsteadOfMarks() async throws {
        let end = await run { _ in "I cannot help\n\u{1B}[2Jwith these. " + String(repeating: "x", count: 900) }
        XCTAssertTrue(end.text.contains("It said: I cannot help [2Jwith these. xxx"), end.text)
        XCTAssertTrue(end.text.contains("choose another assistant") && end.text.count < 700, end.text)
        XCTAssertFalse(end.text.contains("\u{1B}"))
    }

    func testDoesNotAskAgainWithAPhotoThatIsHiddenMeanwhile() async throws {
        let record = Record(), store = self.store!
        let end = await run(record) { count in
            guard count == 1 else { return #"{"keep":[1,2]}"# }
            try PrivacyCheck(store: store).choose([3], hide: true)
            return "Sorry."
        }
        XCTAssertTrue(end.isFinished, end.text)
        let files = await record.files
        XCTAssertEqual(files, [["1.jpg", "2.jpg", "sheet.jpg", "video-3.jpg"], ["1.jpg", "2.jpg", "sheet.jpg"]])
        XCTAssertEqual(try store.marks().map(\.id), [1, 2])
    }

    func testOnlyOneFilterPerPeriod() async throws {
        let lock = try XCTUnwrap(try store.filterLock())
        XCTAssertTrue(try store.isBeingFiltered())
        let record = Record()
        let second = await run(record) { _ in Self.good }
        XCTAssertTrue(second.text.contains("2019 is already being filtered") && !second.isFinished, second.text)
        let count = await record.questions.count
        XCTAssertEqual(count, 0)
        XCTAssertNotNil(try YearStore(dataDirectory: directory, period: XCTUnwrap(Period("2019-03"))).filterLock())
        try lock.close()
        let third = await run { _ in Self.good }
        XCTAssertTrue(third.isFinished, "the lock ends with the filter that had it")
        XCTAssertFalse(try store.isBeingFiltered())
    }

    /// A Claude session on the same period uses the pending batch and the sheets. This one leaves them alone.
    func testDoesNotDisturbAClaudeSession() async throws {
        let claude = FilterCommands(store: store, lessons: LessonStore(dataDirectory: directory))
        _ = try claude.next()
        let sheets = try FileManager.default.contentsOfDirectory(atPath: store.sheets.path)
        let store = self.store!
        let end = await run { _ in
            XCTAssertEqual(try store.pendingBatch(), [1, 2, 3])
            store.clearPendingBatch()
            return Self.good
        }
        XCTAssertTrue(end.isFinished, end.text)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.sheets.path), sheets)
        XCTAssertEqual(try store.marks().count, 3)
    }

    func testTriesAgainAfterAFailureAndThenTellsWhy() async throws {
        let recovered = await run { if $0 == 1 { throw AssistantError.noAnswer(.gemini, "Busy") } else { return Self.good } }
        XCTAssertTrue(recovered.isFinished)
        try store.save(marks: [])
        let record = Record()
        let failed = await run(record) { _ in throw AssistantError.noAnswer(.gemini, "Quota reached.") }
        XCTAssertFalse(failed.isFinished)
        XCTAssertTrue(failed.text.contains("Antigravity CLI gave no answer. Quota reached."), failed.text)
        let missing = await run { _ in throw AssistantError.missing(.gemini) }
        XCTAssertTrue(missing.text.contains("not installed"))
    }

    func testStopsWhenCancelled() async throws {
        let commands = FilterCommands(store: store, lessons: LessonStore(dataDirectory: directory))
        let task = Task {
            await BatchFilter(commands: commands, report: { _ in }) { _ in try await Task.sleep(for: .seconds(60)); return "" }.run()
        }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        let end = await task.value
        XCTAssertTrue(end.text.contains("Stopped.") && !end.isFinished)
        XCTAssertTrue(try store.marks().isEmpty)
    }
}
