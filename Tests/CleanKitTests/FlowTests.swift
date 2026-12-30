import XCTest
@testable import CleanKit

/// Runs filter, review and delete against files in a temporary folder.
final class FlowTests: XCTestCase {
    private var directory: URL!
    private var store: YearStore!
    private var lessons: LessonStore!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = YearStore(dataDirectory: directory, period: Period(year: 2019))
        lessons = LessonStore(dataDirectory: directory)
        try store.prepare()
        try store.save(scan: YearScan(year: 2019, scannedAt: Date(), items: [
            makeItem(1, group: 1), makeItem(2, group: 1, albums: ["Trip"]), makeItem(3), makeItem(4, favorite: true),
        ]))
        for id in 1...4 { try savePreview(id) }
        try store.passEverything()
    }

    private func savePreview(_ id: Int) throws {
        try ImageFile.save(smallPicture(), to: store.preview(id), quality: 0.5)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private func markAll() throws {
        let filter = FilterCommands(store: store, lessons: lessons)
        _ = try filter.next()
        _ = try filter.mark(Data(#"{"keep":[1],"delete":[{"id":2,"reason":"similar","keeper":1,"confidence":0.9}],"maybe":[{"id":3,"reason":"low_value","confidence":0.5,"note":"empty road"}]}"#.utf8))
    }

    func testFilterFinishesAndResumes() throws {
        let filter = FilterCommands(store: store, lessons: lessons)
        let first = try filter.next()
        XCTAssertTrue(first.contains("albums: Trip"))
        XCTAssertTrue(first.contains("0 of 3 marked"))
        XCTAssertThrowsError(try filter.mark(Data(#"{"keep":[1]}"#.utf8)))
        XCTAssertTrue(try store.marks().isEmpty)
        try markAll()
        XCTAssertTrue(try filter.next().hasPrefix("DONE"))
        XCTAssertThrowsError(try filter.mark(Data("{}".utf8)))
    }

    func testListsTheFramesOfEveryVideoToJudge() throws {
        try store.save(scan: YearScan(year: 2019, scannedAt: Date(), items: [
            makeItem(1), makeItem(2, kind: .video), makeItem(3, group: 1, kind: .video),
            makeItem(4, group: 1, favorite: true, kind: .video),
        ]))
        for id in [2, 4] { try ImageFile.save(smallPicture(), to: store.framesSheet(id), quality: 0.5) }
        let text = try FilterCommands(store: store, lessons: lessons).next()
        let listed = text.components(separatedBy: "\n").filter { $0.hasPrefix("video ") }
        XCTAssertEqual(listed, [
            "video 2: \(store.sheets.path)/video-2.jpg",
            "video 3: \(store.sheets.path)/video-3.jpg",
        ], "a video without frames falls back to its preview, and a locked one needs no judging")
        XCTAssertTrue(text.contains("VIDEO RULES"))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.sheets.path).sorted(),
                       ["1.jpg", "sheet-1-4.jpg", "video-2.jpg", "video-3.jpg"])
    }

    func testABatchWithoutVideosHasNoVideoRules() throws {
        XCTAssertFalse(try FilterCommands(store: store, lessons: lessons).next().contains("VIDEO"))
    }

    func testReviewGroupsMarksWithKeeperFirst() throws {
        try markAll()
        let model = try ReviewCommands(store: store, lessons: lessons).model()
        XCTAssertEqual(model.groups.map(\.section), [Reason.similar.title, ReviewModel.maybeTitle])
        XCTAssertEqual(model.groups[0].cards.map(\.id), [1, 2])
    }

    func testTheReviewKnowsTheOrderOfTheChoices() throws {
        try markAll()
        let review = ReviewCommands(store: store, lessons: lessons)
        func order(_ id: Int) throws -> Int? {
            try review.model().groups.flatMap(\.cards).first { $0.id == id }?.order
        }
        XCTAssertNil(try order(2))
        try review.decide([Decision(id: 2, delete: true)])
        try review.decide([Decision(id: 3, delete: false)])
        XCTAssertLessThan(try XCTUnwrap(order(2)), try XCTUnwrap(order(3)))
        try review.decide([Decision(id: 2, delete: false)])
        XCTAssertGreaterThan(try XCTUnwrap(order(2)), try XCTUnwrap(order(3)), "a changed choice is the latest one")
    }

    func testNothingIsDeletedWithoutApproval() async throws {
        try markAll()
        try ReviewCommands(store: store, lessons: lessons).decide([Decision(id: 2, delete: true)])
        let library = FakeLibrary()
        do {
            _ = try await Deleter(library: library, store: store).run()
            XCTFail("must require approval")
        } catch {}
        let deleted = await library.deleted
        XCTAssertTrue(deleted.isEmpty)
    }

    func testDeletesApprovedOnceAndLearns() async throws {
        try markAll()
        let review = ReviewCommands(store: store, lessons: lessons)
        try review.decide([Decision(id: 2, delete: true), Decision(id: 3, delete: false), Decision(id: 4, delete: true)])
        _ = try review.approve(seen: [2])
        let library = FakeLibrary()
        let report = try await Deleter(library: library, store: store).run()
        XCTAssertEqual(report.deleted, 1)
        _ = try await Deleter(library: library, store: store).run()
        let deleted = await library.deleted
        XCTAssertEqual(deleted, ["L2"])
        XCTAssertEqual(try lessons.all().map(\.reason), [.similar])
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.previews.path))
    }

    func testCancelledDeletionIsReportedAndNotRecorded() async throws {
        try markAll()
        let review = ReviewCommands(store: store, lessons: lessons)
        try review.decide([Decision(id: 2, delete: true)])
        _ = try review.approve(seen: [2])
        let report = try await Deleter(library: FakeLibrary(cancels: true), store: store).run()
        XCTAssertEqual(report.deleted, 0)
        XCTAssertNotNil(report.stopped)
        XCTAssertTrue(try store.deletions().isEmpty)
    }

    func testChangingAnythingAfterApprovalRevokesIt() async throws {
        try markAll()
        let review = ReviewCommands(store: store, lessons: lessons)
        let library = FakeLibrary()
        for change in [{ try review.undecide([2]) }, { try review.decide([Decision(id: 2, delete: false)]) }] {
            try review.decide([Decision(id: 2, delete: true)])
            _ = try review.approve(seen: [2])
            try change()
            do {
                _ = try await Deleter(library: library, store: store).run()
                XCTFail("the approval must be gone")
            } catch {}
        }
        let deleted = await library.deleted
        XCTAssertTrue(deleted.isEmpty)
    }

    func testApprovesOnlyWhatThePageShows() throws {
        try markAll()
        let review = ReviewCommands(store: store, lessons: lessons)
        try review.decide([Decision(id: 2, delete: true)])
        XCTAssertThrowsError(try review.approve(seen: []))
        XCTAssertThrowsError(try review.approve(seen: [2, 3]))
        XCTAssertNil(try store.approval())
    }

    func testPlansAgainBeforeEveryBatch() async throws {
        let items = (1...600).map { makeItem($0) }
        try store.save(scan: YearScan(year: 2019, scannedAt: Date(), items: items))
        try store.save(marks: items.map { Mark(id: $0.id, verdict: .delete, reason: .blurry, confidence: 1) })
        let review = ReviewCommands(store: store, lessons: lessons)
        try review.decide(items.map { Decision(id: $0.id, delete: true) })
        _ = try review.approve(seen: Set(1...600))
        // Item 600 becomes a favorite while the first batch waits for confirmation.
        let library = FakeLibrary(favoriteAfterFirstDelete: "L600")
        let report = try await Deleter(library: library, store: store).run()
        XCTAssertEqual(report.deleted, 599)
        XCTAssertEqual(report.skipped, ["Item 600: now a favorite"])
    }

    func testKeepsPreviewsWhileFilteringIsUnfinished() async throws {
        try store.save(marks: [Mark(id: 1, verdict: .keep),
                               Mark(id: 2, verdict: .delete, reason: .similar, keeper: 1, confidence: 0.9)])
        let review = ReviewCommands(store: store, lessons: lessons)
        try review.decide([Decision(id: 2, delete: true)])
        _ = try review.approve(seen: [2])
        _ = try await Deleter(library: FakeLibrary(), store: store).run()
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.preview(3).path))
        try FileManager.default.removeItem(at: store.preview(3))
        XCTAssertThrowsError(try FilterCommands(store: store, lessons: lessons).next(), "no judging of unseen pictures")
    }

    func testApprovedKeeperStaysVisibleAfterItsSiblingsAreGone() throws {
        try markAll()
        let review = ReviewCommands(store: store, lessons: lessons)
        try review.decide([1, 2].map { Decision(id: $0, delete: true, withoutKeeper: true) })
        try store.append(deletions: [DeletionRecord(id: 2, localId: "L2", date: Date(), deletedAt: Date(), reason: .similar)])
        XCTAssertEqual(try review.model().groups.first?.cards.map(\.id), [1])
        _ = try review.approve(seen: [1])
    }

    func testRescanKeepsNumbers() {
        let asset = { (id: String) in
            SourceAsset(localId: id, date: Date(), kind: .photo, width: 1, height: 1, duration: 0, isFavorite: false,
                        isEdited: false, isScreenshot: false, isLive: false, burstId: nil, albums: [])
        }
        let numbers = Scanner.numbers(for: ["new", "L3", "L1"].map(asset), known: ["L1": 1, "L3": 3, "gone": 7])
        XCTAssertEqual(numbers, ["L1": 1, "L3": 3, "gone": 7, "new": 8])
    }
}

actor FakeLibrary: PhotoLibrary {
    private(set) var deleted: [String] = []
    private let cancels: Bool
    private let laterFavorite: String?
    init(cancels: Bool = false, favoriteAfterFirstDelete: String? = nil) {
        self.cancels = cancels; laterFavorite = favoriteAfterFirstDelete
    }

    func authorize() {}
    func countsByMonth() -> [Period: ItemCount] { [:] }
    func assets(in period: Period) -> [SourceAsset] { [] }
    func preview(_ localId: String, maxPixels: Int) throws -> CGImage { throw LibraryError.unavailable("x") }
    func videoFrames(_ localId: String, count: Int, maxPixels: Int) -> [CGImage] { [] }
    private(set) var exports = 0
    func exportVideo(_ localId: String, to destination: URL) async throws {
        exports += 1
        try await Task.sleep(for: .milliseconds(100))
        try Data("movie".utf8).write(to: destination)
    }
    func filenames(_ ids: [String]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: ids.map { ($0, "IMG_\($0).HEIC") })
    }
    func sizes(_ ids: [String]) -> [String: Int64] {
        Dictionary(uniqueKeysWithValues: ids.filter { !deleted.contains($0) }.map { ($0, 1_000_000) })
    }
    func inAlbums(_ ids: [String]) -> Set<String> { Set(ids).intersection(["L2"]) }
    func liveState(_ ids: [String]) -> [String: LiveState] {
        Dictionary(uniqueKeysWithValues: ids.filter { !deleted.contains($0) }.map {
            ($0, LiveState(isFavorite: $0 == laterFavorite && !deleted.isEmpty))
        })
    }
    func delete(_ ids: [String]) throws {
        if cancels { throw LibraryError.cancelled }
        deleted += ids
    }
}
