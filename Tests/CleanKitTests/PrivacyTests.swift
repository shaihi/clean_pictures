import XCTest
@testable import CleanKit

/// Hidden photos never reach an assistant, and nothing does before the user has continued.
final class PrivacyTests: XCTestCase {
    private var directory: URL!
    private var store: YearStore!
    private var check: PrivacyCheck { PrivacyCheck(store: store) }
    private var filter: FilterCommands { FilterCommands(store: store, lessons: LessonStore(dataDirectory: directory)) }

    /// Items 1 to 6, five minutes apart. 1 and 2 are similar, 5 is a favorite, 6 a video.
    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = YearStore(dataDirectory: directory, period: Period(year: 2019))
        try store.prepare()
        try save(1...6)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private func save(_ ids: ClosedRange<Int>) throws {
        let start = Calendar.current.date(from: DateComponents(year: 2019, month: 5, day: 5, hour: 12))!
        try store.save(scan: YearScan(year: 2019, scannedAt: Date(), items: ids.map { id in
            Item(id: id, localId: "L\(id)", date: start.addingTimeInterval(Double(id) * 300), kind: id == 6 ? .video : .photo,
                 isFavorite: id == 5, group: id < 3 ? 1 : nil)
        }))
        for id in ids { try ImageFile.save(smallPicture(), to: store.preview(id), quality: 0.5) }
        try ImageFile.save(smallPicture(), to: store.framesSheet(6), quality: 0.5)
    }

    private func find(_ findings: [Int: PrivacyRecord.Finding] = [:]) async throws {
        try await PrivatePhotoFinder(check: check) { pictures in
            findings[Int(pictures[0].deletingPathExtension().lastPathComponent)!] ?? .ordinary
        }.run { _, _ in }
    }

    private var hidden: Set<Int> { get throws { Set(try check.model().pictures.filter(\.hidden).map(\.id)) } }

    // MARK: - What is hidden

    func testHidesOnlyWhatItFoundAndTheUserHasTheLastWord() async throws {
        try await find([2: .item, 3: .item])
        XCTAssertEqual(try hidden, [2, 3], "not what was taken around it")
        try check.choose([2], hide: false)
        try check.choose([6], hide: true)
        XCTAssertEqual(try hidden, [3, 6])
    }

    func testAnotherRuleLooksAgainAndKeepsWhatTheUserDecided() async throws {
        let old = #"{"found":{"1":"moment","2":"moment","3":"item","4":"ordinary"},"basic":[4],"choices":{"1":false,"6":true},"passed":[2],"hidden":[3]}"#
        try Data(old.utf8).write(to: store.root.appendingPathComponent("private.json"))
        XCTAssertEqual(try check.unseen().map(\.id), [4], "1 and 6 were chosen, 2 and 3 were decided")
        try await find()
        XCTAssertEqual(try hidden, [3, 6])
        XCTAssertFalse(try check.model().isBasic)
        XCTAssertTrue(try check.unseen().isEmpty, "the new rule is saved")
    }

    func testTellsWhenOnlyTheLabelsWereUsed() async throws {
        try await PrivatePhotoFinder(check: check, isBasic: true) { _ in .ordinary }.run { _, _ in }
        XCTAssertTrue(try check.model().isBasic)
        try check.pass(seen: [1, 2, 3, 4, 6])
        XCTAssertFalse(try check.model().isBasic, "the user has looked through them")
    }

    func testRemovesTheBatchesOfStoppedFilters() throws {
        let stopped = YearStore(dataDirectory: directory, period: try XCTUnwrap(Period("2019-05")))
        try stopped.prepare()
        let lock = try XCTUnwrap(try store.filterLock())
        try YearStore.removeOldSheets(in: directory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: stopped.sheets.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.sheets.path), "this filter is running")
        try lock.close()
    }

    func testWhatWasNotLookedAtIsHidden() {
        XCTAssertEqual(PrivacyRecord().hiding([makeItem(1)]), [1])
    }

    // MARK: - What is sent

    func testNothingIsSentBeforeTheUserContinues() async throws {
        XCTAssertThrowsError(try filter.next())
        XCTAssertThrowsError(try check.pass(seen: [1, 2, 3, 4, 6]), "not looked at yet")
        try await find()
        XCTAssertThrowsError(try filter.next()) { XCTAssertEqual($0 as? FilterError, .notChecked(self.store.period)) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.sheets.path))
        try check.pass(seen: [1, 2, 3, 4, 6])
        XCTAssertTrue(try filter.next().contains("0 of 5 marked"))
    }

    func testHiddenItemsAreInNoBatchAndNoFolder() async throws {
        try await find([2: .item, 6: .item])
        try check.pass(seen: [1, 3, 4])
        let text = try filter.next()
        XCTAssertEqual(try store.pendingBatch(), [1, 3, 4])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.sheets.path).sorted(),
                       ["1.jpg", "3.jpg", "4.jpg", "sheet-1-3.jpg"])
        XCTAssertFalse(text.contains(store.previews.path) || text.contains(store.frames.path))
        XCTAssertThrowsError(try filter.mark(Data(#"{"keep":[1,2,3,4]}"#.utf8)))
        _ = try filter.mark(Data(#"{"keep":[1,3,4]}"#.utf8))
        XCTAssertTrue(try filter.next().hasPrefix("DONE. All 3 items"))
    }

    func testHidingWorksAtOnceAndShowingAgainWaits() async throws {
        try await find([3: .item])
        try check.pass(seen: [1, 2, 4, 6])
        try check.choose([4], hide: true)
        try check.choose([3], hide: false)
        XCTAssertTrue(try check.isDone(), "a running filter goes on")
        _ = try filter.next()
        XCTAssertEqual(try store.pendingBatch(), [1, 2, 6])
        try check.pass(seen: [1, 2, 3, 6])
        _ = try filter.next()
        XCTAssertEqual(try store.pendingBatch(), [1, 2, 3, 6])
    }

    func testNewPhotosAreCheckedAndEarlierChoicesStay() async throws {
        try save(1...4)
        try await find([4: .item])
        try check.pass(seen: [1, 2, 3])
        try save(1...6)
        XCTAssertFalse(try check.isDone())
        XCTAssertEqual(try check.unseen().map(\.id), [6], "a single favorite is never sent")
        try await find([6: .item])
        XCTAssertEqual(try hidden, [4, 6], "what the user has let through stays so")
    }

    func testLettingAHiddenPhotoThroughForgetsItsReview() async throws {
        try await find([3: .item])
        try check.pass(seen: [1, 2, 4, 6])
        let review = ReviewCommands(store: store, lessons: LessonStore(dataDirectory: directory))
        try review.decide([Decision(id: 3, delete: true)])
        try check.choose([3], hide: false)
        XCTAssertEqual(try store.decisions().count, 1)
        try check.pass(seen: [1, 2, 3, 4, 6])
        XCTAssertTrue(try store.decisions().isEmpty, "it has no card, so approving would never match the page")
        _ = try review.approve(seen: [])
    }

    func testLeavesOutWhatIsDeletedOrHasNoPicture() throws {
        try store.append(deletions: [DeletionRecord(id: 3, localId: "L3", date: Date(), deletedAt: Date(), reason: nil)])
        try save(1...6)
        XCTAssertEqual(try check.candidates().map(\.id), [1, 2, 4, 6])
        try store.save(scan: YearScan(year: 2019, scannedAt: Date(), items: [7, 8].map {
            Item(id: $0, localId: "L\($0)", date: Date(), kind: .photo, isFavorite: true, group: 1)
        }))
        try ImageFile.save(smallPicture(), to: store.preview(8), quality: 0.5)
        XCTAssertEqual(try check.candidates().map(\.id), [8], "the month of 7 is finished")
    }

    // MARK: - Looking

    func testKeepsWhatWasLookedAtWhenItStops() async throws {
        struct Broken: Error {}
        let finder = PrivatePhotoFinder(check: check) { pictures in
            guard pictures[0].lastPathComponent == "4.jpg" else { return .ordinary }
            try await Task.sleep(for: .milliseconds(200))
            throw Broken()
        }
        do {
            try await finder.run { _, _ in }
            XCTFail("must fail")
        } catch is Broken {}
        XCTAssertEqual(try check.unseen().map(\.id), [4])
        XCTAssertThrowsError(try check.model())
    }

    func testAStoppedLookSaysNothing() async throws {
        // The answer of a picture that is cut off must not be saved as ordinary.
        let finder = PrivatePhotoFinder(check: check) { _ in
            try? await Task.sleep(for: .seconds(60))
            return .ordinary
        }
        let task = Task { try await finder.run { _, _ in } }
        try await Task.sleep(for: .milliseconds(200))
        task.cancel()
        do {
            try await task.value
            XCTFail("must stop")
        } catch is CancellationError {}
        XCTAssertEqual(try check.unseen().count, 5)
    }

    func testLooksAtTheFramesOfAVideoToo() async throws {
        let store = self.store!
        try await PrivatePhotoFinder(check: check) { pictures in
            XCTAssertEqual(pictures.count, pictures[0] == store.preview(6) ? 2 : 1)
            return .ordinary
        }.run { _, _ in }
        XCTAssertTrue(try check.unseen().isEmpty)
    }

    func testWaitsUntilTheUserContinues() async throws {
        try await find()
        let check = self.check
        let waiting = Task { try await check.waitForUser(using: PrivatePhotoFinder(check: check) { _ in .ordinary }, pause: 0.01) }
        try await Task.sleep(for: .milliseconds(50))
        try check.pass(seen: [1, 2, 3, 4, 6])
        try await waiting.value
    }

    func testCombinesTheModelAndTheLabels() async throws {
        let picture = [URL(fileURLWithPath: "/a.jpg"), URL(fileURLWithPath: "/b.jpg")]
        func finding(model: Bool?, label: Bool) async throws -> PrivacyRecord.Finding {
            try await PrivatePicture.look(at: picture, usesModel: model != nil, asksModel: { _ in model! }, hasLabel: { _ in label })
        }
        let results = try await [finding(model: true, label: false), finding(model: false, label: true),
                                 finding(model: false, label: false), finding(model: nil, label: true), finding(model: nil, label: false)]
        XCTAssertEqual(results, [.item, .item, .ordinary, .item, .ordinary])
        XCTAssertTrue(PrivatePicture.hasPrivateLabel(picture[0]), "a picture that cannot be read counts as private")
    }

    func testReadsTheAnswerOfTheModel() {
        for answer in ["NAKED", "toilet, shirtless", "NONE, NAKED", "NAKED, SWIMWEAR", "", "I cannot help with that."] {
            XCTAssertTrue(SystemModel.isPrivate(answer: answer), answer)
        }
        for answer in ["NONE", "None.", "SWIMWEAR, NONE", "shirtless"] { XCTAssertFalse(SystemModel.isPrivate(answer: answer), answer) }
    }

    // MARK: - Afterwards

    func testTheUserDecidesAboutHiddenItemsInReview() async throws {
        var status = try XCTUnwrap(try PeriodStatus.all(store).first)
        XCTAssertEqual([status.sendable, status.toCheck], [5, 5])
        XCTAssertEqual(status.stage, .check)
        XCTAssertEqual(status.progress, [1, 0, 0, 0, 0])
        try await find([3: .item, 6: .item])
        try check.pass(seen: [1, 2, 4])
        status = try XCTUnwrap(try PeriodStatus.all(store).first)
        XCTAssertEqual(status.toCheck, 0)
        XCTAssertEqual(status.progress, [1, 1, 0, 0, 0])
        XCTAssertEqual([status.toMark, status.hidden], [3, 2])
        XCTAssertEqual(status.stage, .filter)
        XCTAssertTrue(status.line.contains("2 private"))
        _ = try filter.next()
        _ = try filter.mark(Data(#"{"keep":[1,2,4]}"#.utf8))
        status = try XCTUnwrap(try PeriodStatus.all(store).first)
        XCTAssertEqual([status.suggested, status.leftToReview], [2, 2])
        XCTAssertEqual(status.stage, .review)

        let review = ReviewCommands(store: store, lessons: LessonStore(dataDirectory: directory))
        let group = try XCTUnwrap(try review.model().groups.first)
        XCTAssertEqual(group.section, ReviewModel.hiddenTitle)
        XCTAssertEqual(group.cards.map(\.id), [3, 6])
        XCTAssertTrue(group.cards.allSatisfy(\.hidden))
        try review.decide([Decision(id: 3, delete: true), Decision(id: 6, delete: false)])
        _ = try review.approve(seen: [3])
        let library = FakeLibrary()
        _ = try await Deleter(library: library, store: store).run()
        let deleted = await library.deleted
        XCTAssertEqual(deleted, ["L3"])
        XCTAssertEqual(try PeriodStatus.all(store).first?.stage, .done)
    }
}
