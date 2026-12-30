import XCTest
@testable import CleanKit

final class PeriodTests: XCTestCase {
    func testReviewPercentReachesAHundredOnlyWhenNothingIsLeft() {
        var status = PeriodStatus(period: Period(year: 2019))
        XCTAssertEqual(status.reviewPercent, 100, "nothing was suggested")
        status.markedDelete = 1_000
        XCTAssertEqual(status.reviewPercent, 0)
        status.reviewed = 999
        XCTAssertEqual(status.reviewPercent, 99)
        status.reviewed = 1_000
        XCTAssertEqual(status.reviewPercent, 100)
        XCTAssertEqual(status.reviewShare, 1)
    }

    func testReadsYearsAndMonths() {
        XCTAssertEqual(Period("2021"), Period(year: 2021))
        XCTAssertEqual(Period("2021-03"), Period(year: 2021, month: 3))
        for text in ["", "21", "2021-3", "2021-13", "2021-00", "2021-03-01", "../2021", "2021-", "+021", "1700"] {
            XCTAssertNil(Period(text), text)
        }
        XCTAssertEqual(Period(year: 2021, month: 3).description, "2021-03")
        XCTAssertEqual(Period("2021")?.description, "2021")
    }

    func testDecodesNumbersAndText() throws {
        let periods = try JSONDecoder().decode([Period].self, from: Data(#"[2021,"2021","2021-03"]"#.utf8))
        XCTAssertEqual(periods, [Period(year: 2021), Period(year: 2021), Period(year: 2021, month: 3)])
        XCTAssertThrowsError(try JSONDecoder().decode([Period].self, from: Data(#"["2021-99"]"#.utf8)))
        XCTAssertEqual(String(decoding: try JSONEncoder().encode([Period(year: 2021, month: 3)]), as: UTF8.self), #"["2021-03"]"#)
    }

    func testIntervalsOfMonthsFillTheYear() throws {
        let year = try XCTUnwrap(Period(year: 2024).interval)
        let months = (1...12).compactMap { Period(year: 2024, month: $0).interval }
        XCTAssertEqual(months.first?.start, year.start)
        XCTAssertEqual(months.last?.end, year.end)
        for (one, next) in zip(months, months.dropFirst()) { XCTAssertEqual(one.end, next.start) }
    }
}

/// Months of one year share its records, so work done by month counts for the year and the other way round.
final class MonthTests: XCTestCase {
    private var directory: URL!
    private var lessons: LessonStore!
    private let march = Period(year: 2021, month: 3)
    private let april = Period(year: 2021, month: 4)
    private var year: YearStore { store(Period(year: 2021)) }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        lessons = LessonStore(dataDirectory: directory)
        // 3 and 4 are similar shots taken around midnight at the end of March.
        try year.save(scan: YearScan(year: 2021, scannedAt: Date(), items: [
            item(1, 3, 1), item(2, 3, 2), item(3, 3, 31, 23, group: 1), item(4, 4, 1, 0, group: 1), item(5, 4, 9), item(6, 4, 10),
        ]))
        try year.prepare()
        for id in 1...6 { try Data("x".utf8).write(to: year.preview(id)) }
        try year.passEverything()
    }

    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private func store(_ period: Period) -> YearStore { YearStore(dataDirectory: directory, period: period) }
    private func review(_ period: Period) -> ReviewCommands { ReviewCommands(store: store(period), lessons: lessons) }
    private func status(_ period: Period, counts: [Period: ItemCount]? = nil) throws -> PeriodStatus {
        try XCTUnwrap(try PeriodStatus.all(year, counts: counts).first { $0.period == period })
    }

    private func item(_ id: Int, _ month: Int, _ day: Int, _ hour: Int = 12, group: Int? = nil) -> Item {
        let date = Calendar.current.date(from: DateComponents(year: 2021, month: month, day: day, hour: hour))!
        return Item(id: id, localId: "L\(id)", date: date, group: group)
    }

    private func markAll() throws {
        try year.save(marks: [
            Mark(id: 1, verdict: .keep), Mark(id: 2, verdict: .delete, reason: .blurry, confidence: 1),
            Mark(id: 3, verdict: .keep), Mark(id: 4, verdict: .delete, reason: .similar, keeper: 3, confidence: 1),
            Mark(id: 5, verdict: .delete, reason: .blurry, confidence: 1), Mark(id: 6, verdict: .maybe, reason: .lowValue, confidence: 0.5),
        ])
    }

    func testSimilarShotsStayTogetherAcrossMidnight() throws {
        XCTAssertEqual(try store(march).members(), [1, 2, 3, 4])
        XCTAssertEqual(try store(april).members(), [5, 6])
        XCTAssertEqual(try year.members(), [1, 2, 3, 4, 5, 6])
        try markAll()
        let shown = try review(march).model().groups.map { $0.cards.map(\.id) }
        XCTAssertEqual(shown, [[3, 4], [2]])
        XCTAssertEqual(try review(april).model().groups.flatMap { $0.cards.map(\.id) }, [5, 6])
    }

    func testAMarkFollowsItsKeeperIntoAnotherMonth() throws {
        try markAll()
        try year.save(marks: try year.marks().filter { $0.id != 5 }
            + [Mark(id: 5, verdict: .delete, reason: .similar, keeper: 1, confidence: 1)])
        XCTAssertEqual(try store(march).members(), [1, 2, 3, 4, 5])
        XCTAssertEqual(try review(march).model().groups.first { $0.id == "similar-1" }?.cards.map(\.id), [1, 5])
    }

    func testMonthsAreMarkedSeparatelyAndCountForTheYear() throws {
        let filter = FilterCommands(store: store(april), lessons: lessons)
        for id in 1...6 { try savePicture(id) }
        let text = try filter.next()
        XCTAssertTrue(text.contains("April 2021: 0 of 2 marked"), text)
        XCTAssertTrue(text.contains("./clean mark 2021-04"), text)
        // A session on March may run at the same time.
        let other = FilterCommands(store: store(march), lessons: lessons)
        XCTAssertTrue(try other.next().contains("0 of 4 marked"))
        XCTAssertEqual(try store(april).pendingBatch(), [5, 6])
        let sheets = try FileManager.default.subpathsOfDirectory(atPath: directory.path).filter { $0.contains("sheet-") }
        XCTAssertEqual(sheets.count, 2, "one session must not remove the sheet of the other")
        _ = try filter.mark(Data(#"{"keep":[5,6]}"#.utf8))
        XCTAssertTrue(try filter.next().hasPrefix("DONE. All 2 items of April 2021"))
        XCTAssertEqual(try status(Period(year: 2021)).marked, 2)
        XCTAssertEqual(try status(march).marked, 0)
        XCTAssertEqual(try store(march).pendingBatch(), [1, 2, 3, 4])
    }

    func testParallelSessionsLoseNoMarks() async throws {
        let store = self.year
        await withThrowingTaskGroup(of: Void.self) { group in
            for id in 100..<200 {
                group.addTask { try store.updateMarks { $0 + [Mark(id: id, verdict: .keep)] } }
            }
        }
        XCTAssertEqual(try store.marks().count, 100)
    }

    func testApprovingAndDeletingOneMonthLeavesTheOthersAlone() async throws {
        try markAll()
        try review(march).decide([Decision(id: 2, delete: true), Decision(id: 4, delete: true, keeper: 3)])
        try review(april).decide([Decision(id: 5, delete: true)])
        XCTAssertThrowsError(try review(march).approve(seen: [2, 4, 5]))
        _ = try review(march).approve(seen: [2, 4])
        XCTAssertEqual(try status(march).stage, .delete)
        XCTAssertEqual(try status(april).approved, 0)
        _ = try review(april).approve(seen: [5])
        XCTAssertEqual(try status(Period(year: 2021)).approved, 3)

        // Changing April cancels April only.
        try review(april).undecide([5])
        XCTAssertEqual(try status(march).approved, 2)
        XCTAssertEqual(try status(april).approved, 0)

        let library = FakeLibrary()
        let report = try await Deleter(library: library, store: store(march)).run()
        XCTAssertEqual(report.deleted, 2)
        let deleted = await library.deleted
        XCTAssertEqual(Set(deleted), ["L2", "L4"])
        XCTAssertEqual(try status(march).stage, .done)
        XCTAssertEqual(try status(march).saved, SavedSpace(photos: 2_000_000), "the size is read before the photo is gone")
        XCTAssertEqual(try status(april).saved, SavedSpace())
        XCTAssertEqual(try status(april).stage, .review)
        XCTAssertEqual(try existing(1...6), [5, 6], "only the previews of the finished month go")
        do {
            _ = try await Deleter(library: library, store: store(april)).run()
            XCTFail("April is not approved")
        } catch {}
    }

    func testChangingTheYearCancelsEveryMonth() throws {
        try markAll()
        try review(march).decide([Decision(id: 2, delete: true)])
        _ = try review(march).approve(seen: [2])
        try review(Period(year: 2021)).decide([Decision(id: 5, delete: true)])
        XCTAssertEqual(try status(march).approved, 0)
        XCTAssertNil(try year.approval())
    }

    func testAnApprovalThatNoLongerMatchesTheChoicesDeletesNothing() async throws {
        try markAll()
        try review(march).decide([Decision(id: 2, delete: true)])
        _ = try review(march).approve(seen: [2])
        try year.save(decisions: [Decision(id: 2, delete: false)])
        let library = FakeLibrary()
        _ = try? await Deleter(library: library, store: year).run()
        let deleted = await library.deleted
        XCTAssertTrue(deleted.isEmpty)
    }

    func testStagesAndNewItems() throws {
        let counts = [march: ItemCount(photos: 3), april: ItemCount(photos: 3), Period(year: 2021, month: 5): ItemCount(photos: 40)]
        let all = try PeriodStatus.all(year, counts: counts)
        XCTAssertEqual(all.map(\.period), [Period(year: 2021), march, april, Period(year: 2021, month: 5)])
        XCTAssertEqual(all.map(\.new), [40, 0, 0, 40])
        XCTAssertEqual(all.map(\.stage), [.filter, .filter, .filter, .scan])
        try markAll()
        XCTAssertEqual(try status(march, counts: counts).stage, .review)
        try review(march).decide([Decision(id: 2, delete: true), Decision(id: 4, delete: false)])
        XCTAssertEqual(try status(march, counts: counts).stage, .approve)
        try review(march).decide([Decision(id: 2, delete: false)])
        XCTAssertEqual(try status(march, counts: counts).stage, .done)
        XCTAssertEqual(try status(Period(year: 2021), counts: counts).stage, .review)
    }

    func testTheFirstOfTwoOverlappingSessionsWins() throws {
        for id in 1...6 { try savePicture(id) }
        let whole = FilterCommands(store: year, lessons: lessons)
        let month = FilterCommands(store: store(april), lessons: lessons)
        _ = try whole.next()
        _ = try month.next()
        _ = try month.mark(Data(#"{"keep":[6],"delete":[{"id":5,"reason":"blurry","confidence":1}]}"#.utf8))
        let batch = try XCTUnwrap(try year.pendingBatch())
        XCTAssertTrue(batch.contains(5))
        _ = try whole.mark(Data(#"{"keep":\#(batch)}"#.utf8))
        XCTAssertEqual(try year.marks().filter { $0.id == 5 }.map(\.verdict), [.delete])
        XCTAssertEqual(try year.marks().count, Set(try year.marks().map(\.id)).count)
    }

    func testDeletingAYearKeepsThePreviewsOfAnUnapprovedMonth() async throws {
        try markAll()
        try review(march).decide([Decision(id: 2, delete: true), Decision(id: 4, delete: true, keeper: 3)])
        try review(april).decide([Decision(id: 5, delete: true), Decision(id: 6, delete: false)])
        _ = try review(april).approve(seen: [5])
        _ = try await Deleter(library: FakeLibrary(), store: year).run()
        XCTAssertEqual(Set(try year.deletions().map(\.id)), [5])
        XCTAssertTrue(FileManager.default.fileExists(atPath: year.preview(2).path))
    }

    func testAFavoriteAddedAfterMarkingIsNotWaitingForReview() throws {
        try markAll()
        let before = try XCTUnwrap(try year.scan()).items
        let favorite = Item(id: 6, localId: "L6", date: before[5].date, isFavorite: true)
        try year.save(scan: YearScan(year: 2021, scannedAt: Date(), items: Array(before.prefix(5)) + [favorite]))
        try review(april).decide([Decision(id: 5, delete: false)])
        XCTAssertEqual(try status(april).leftToReview, 0)
        XCTAssertEqual(try status(april).stage, .done)
    }

    func testAnUnscannedYearListsItsMonths() throws {
        let empty = YearStore(dataDirectory: directory, period: Period(year: 1999))
        let all = try PeriodStatus.all(empty, counts: [Period(year: 1999, month: 7): ItemCount(photos: 3, videos: 2)])
        XCTAssertEqual(all.map(\.inLibrary), [5, 5])
        XCTAssertEqual(all.map(\.videosInLibrary), [2, 2])
        XCTAssertEqual(all.map(\.stage), [.scan, .scan])
        XCTAssertFalse(FileManager.default.fileExists(atPath: empty.root.path))
    }

    func testScanningAMonthKeepsTheRestOfTheYear() async throws {
        let photos = directory.appendingPathComponent("photos")
        try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        let library = FixedLibrary(assets: [
            asset("L5", 4, 9), asset("new", 4, 20), asset("L1", 3, 1),
        ])
        let scanned = try await Scanner(library: library, store: store(april)).run { _ in }
        XCTAssertEqual(scanned.map(\.localId), ["L5", "new"])
        let items = try XCTUnwrap(try year.scan()).items
        // 6 is gone from Photos; March stays as it was, and 4 was taken in April but is no longer there either.
        XCTAssertEqual(items.map(\.localId), ["L1", "L2", "L3", "L5", "new"])
        XCTAssertEqual(Set(items.map(\.id)).count, items.count)
    }

    func testShowsAScanThatStopped() async throws {
        let whole = Period(year: 2022), may = Period(year: 2022, month: 5), june = Period(year: 2022, month: 6)
        let assets = [(5, 1), (5, 2), (5, 3), (6, 1)].map { (month: Int, day: Int) in
            SourceAsset(localId: "\(month)-\(day)", date: Calendar.current.date(from: DateComponents(year: 2022, month: month, day: day))!,
                        kind: .photo, width: 8, height: 8, duration: 0, isFavorite: false, isEdited: false, isScreenshot: false,
                        isLive: false, burstId: nil, albums: [])
        }
        let counts = [may: ItemCount(photos: 3), june: ItemCount(photos: 1)]
        func all() throws -> [PeriodStatus] { try PeriodStatus.all(store(whole), counts: counts) }
        XCTAssertEqual(try all().map(\.headline), ["Not scanned", "Not scanned", "Not scanned"])

        // The scan of May stops after two photos.
        let library = FixedLibrary(assets: assets, stopsAfter: 2)
        do {
            _ = try await Scanner(library: library, store: store(may)).run { progress in
                if progress.step == "Comparing shots" { XCTFail("must stop earlier") }
            }
            XCTFail("must stop")
        } catch is CancellationError {}
        XCTAssertEqual(try all().map(\.unfinished), [2, 2, 0])
        XCTAssertEqual(try all().map(\.headline), ["Scan not finished", "Scan not finished", "Not scanned"])
        XCTAssertEqual(try all().map(\.detail), ["2 of 4 read", "2 of 3 read", "1 item"])
        XCTAssertEqual(try all()[0].progress, [0.5, 0, 0, 0, 0])

        // Another month finishes, and May still waits.
        _ = try await Scanner(library: FixedLibrary(assets: assets), store: store(june)).run { _ in }
        XCTAssertEqual(try all().map(\.unfinished), [2, 2, 0])
        _ = try await Scanner(library: FixedLibrary(assets: assets), store: store(may)).run { _ in }
        XCTAssertEqual(try all().map(\.unfinished), [0, 0, 0])
        XCTAssertEqual(try all().map(\.stage), [.check, .check, .check])
        XCTAssertTrue(try store(whole).startedScan().isEmpty)
    }

    func testShowsAStoppedScanOfAnEarlierVersion() throws {
        let old = store(Period(year: 2018))
        try old.prepare()
        for id in 1...3 { try Data("x".utf8).write(to: old.preview(id)) }
        let status = try XCTUnwrap(try PeriodStatus.all(old, counts: [Period(year: 2018, month: 2): ItemCount(photos: 9)]).first)
        XCTAssertEqual([status.headline, status.detail], ["Scan not finished", "3 of 9 read"])
    }

    func testAPreviewOfAPhotoThatIsGoneIsNoUnfinishedScan() throws {
        try Data("x".utf8).write(to: year.preview(99))
        XCTAssertEqual(try status(Period(year: 2021)).unfinished, 0)
    }

    private func asset(_ id: String, _ month: Int, _ day: Int) -> SourceAsset {
        SourceAsset(localId: id, date: item(0, month, day).date, kind: .photo, width: 8, height: 8, duration: 0,
                    isFavorite: false, isEdited: false, isScreenshot: false, isLive: false, burstId: nil, albums: [])
    }

    private func savePicture(_ id: Int) throws {
        try ImageFile.save(smallPicture(), to: year.preview(id), quality: 0.5)
    }

    private func existing(_ ids: ClosedRange<Int>) throws -> [Int] {
        ids.filter { FileManager.default.fileExists(atPath: year.preview($0).path) }
    }
}

func smallPicture() -> CGImage {
    CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
}

/// Numbers the scan gives known items come from `numbers.json`; here they start empty.
private actor FixedLibrary: PhotoLibrary {
    private let all: [SourceAsset]
    private var left: Int
    init(assets: [SourceAsset], stopsAfter: Int = .max) { all = assets; left = stopsAfter }
    func authorize() {}
    func countsByMonth() -> [Period: ItemCount] { [:] }
    func assets(in period: Period) -> [SourceAsset] { all.filter { period.interval!.start <= $0.date && $0.date < period.interval!.end } }
    func preview(_ localId: String, maxPixels: Int) async throws -> CGImage {
        guard left > 0 else {
            withUnsafeCurrentTask { $0?.cancel() }
            throw CancellationError()
        }
        left -= 1
        return smallPicture()
    }
    func videoFrames(_ localId: String, count: Int, maxPixels: Int) -> [CGImage] { [] }
    func exportVideo(_ localId: String, to destination: URL) {}
    func filenames(_ ids: [String]) -> [String: String] { [:] }
    func sizes(_ ids: [String]) -> [String: Int64] { [:] }
    func inAlbums(_ ids: [String]) -> Set<String> { [] }
    func liveState(_ ids: [String]) -> [String: LiveState] { [:] }
    func delete(_ ids: [String]) {}
}
