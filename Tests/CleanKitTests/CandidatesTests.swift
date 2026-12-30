import XCTest
@testable import CleanKit

/// Item 1 is ordinary, 2 is in an album, 3 is a favorite, 4 is edited.
final class CandidatesTests: XCTestCase {
    private var directory: URL!
    private var store: YearStore!
    private var lessons: LessonStore { LessonStore(dataDirectory: directory) }
    private var review: ReviewCommands { ReviewCommands(store: store, lessons: lessons) }
    private let everything = Candidates(favorites: true, edited: true, albums: true)

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = YearStore(dataDirectory: directory, period: Period(year: 2019))
        try store.prepare()
        try store.save(scan: YearScan(year: 2019, scannedAt: Date(), items: [
            makeItem(1), makeItem(2, albums: ["Trip"]), makeItem(3, favorite: true), makeItem(4, edited: true),
        ]))
        for id in 1...4 { try ImageFile.save(smallPicture(), to: store.preview(id), quality: 0.5) }
    }

    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private var locked: [Int] { get throws { try store.scan()!.items.filter(\.isLocked).map(\.id) } }
    private func status() throws -> PeriodStatus { try PeriodStatus.all(store)[0] }

    private func markAndApprove(_ ids: [Int]) throws {
        try store.save(marks: (1...4).map { ids.contains($0) ? Mark(id: $0, verdict: .delete, reason: .blurry, confidence: 1) : Mark(id: $0, verdict: .keep) })
        try review.decide(ids.map { Decision(id: $0, delete: true) })
        _ = try review.approve(seen: Set(ids))
    }

    func testEachKindHasItsOwnSwitch() throws {
        XCTAssertEqual(try locked, [3, 4], "as before the setting existed")
        for (candidates, expected) in [(Candidates(favorites: true), [4]), (Candidates(edited: true), [3]),
                                       (Candidates(albums: false), [2, 3, 4]), (everything, [])] {
            try candidates.save(in: directory)
            XCTAssertEqual(try locked, expected)
        }
    }

    func testTheSettingIsNotSavedWithTheItems() throws {
        try everything.save(in: directory)
        try store.save(scan: try XCTUnwrap(store.scan()))
        try Candidates.standard.save(in: directory)
        XCTAssertEqual(try locked, [3, 4])
    }

    func testAllowedItemsAreCheckedForPrivacyAndThenJudged() throws {
        try store.passEverything()
        try store.updatePrivacy { $0.passed = [1, 2] }
        XCTAssertTrue(try PrivacyCheck(store: store).isDone())
        XCTAssertFalse(try FilterCommands(store: store, lessons: lessons).next().contains("FAVORITE OR EDITED"))
        try everything.save(in: directory)
        XCTAssertEqual(try PrivacyCheck(store: store).unseen().map(\.id), [3, 4], "nothing is sent without the check")
        try store.updatePrivacy { $0.passed = [1, 2, 3, 4] }
        let text = try FilterCommands(store: store, lessons: lessons).next()
        XCTAssertTrue(text.contains("0 of 4 marked"))
        XCTAssertTrue(text.contains("FAVORITE OR EDITED") && text.contains("| favorite") && !text.contains("LOCKED"), text)
    }

    func testAFinishedPeriodStaysFinishedUntilItIsScannedAgain() throws {
        try store.save(marks: [Mark(id: 1, verdict: .keep), Mark(id: 2, verdict: .keep)])
        XCTAssertEqual(try status().stage, .done)
        try store.removeImages()
        try everything.save(in: directory)
        XCTAssertEqual(try status().stage, .done)
        XCTAssertEqual(try locked, [3, 4], "the marked one in an album is as it was")
        try store.prepare()
        for id in 3...4 { try ImageFile.save(smallPicture(), to: store.preview(id), quality: 0.5) }
        XCTAssertEqual(try status().stage, .check)
    }

    func testDeletesAnAllowedFavorite() async throws {
        try everything.save(in: directory)
        try markAndApprove([3])
        XCTAssertEqual(try review.model().groups[0].cards[0].distinction, "favorite")
        let library = FavoriteLibrary(favorites: ["L3"])
        let report = try await Deleter(library: library, store: store).run()
        XCTAssertEqual(report.deleted, 1)
        XCTAssertEqual(try status().stage, .done)
    }

    func testNeverDeletesWhatBecameAFavoriteAfterwards() async throws {
        try everything.save(in: directory)
        try markAndApprove([1])
        let report = try await Deleter(library: FavoriteLibrary(favorites: ["L1"]), store: store).run()
        XCTAssertEqual(report.skipped, ["Item 1: now a favorite"])
    }

    func testScanningAgainAsksAnewAboutNewFavoritesAndEdits() async throws {
        try everything.save(in: directory)
        try markAndApprove([1, 2, 3])
        try store.updatePrivacy { $0.passed = [1, 2, 3, 4] }
        let old = try Data(contentsOf: store.preview(2))
        try await Scanner(library: FavoriteLibrary(favorites: ["L1", "L3"], edited: ["L2", "L4"]), store: store).run { _ in }
        XCTAssertNil(try store.approval())
        XCTAssertEqual(try store.decisions().map(\.id), [3], "1 is a new favorite, 2 was edited, 3 was a favorite already")
        XCTAssertEqual(try store.marks().map(\.id), [1, 3, 4], "2 looks different now")
        XCTAssertFalse(try store.privacy().passed.contains(2))
        XCTAssertNotEqual(try Data(contentsOf: store.preview(2)), old)
    }

    func testAnotherEditAfterApprovalKeepsTheItem() async throws {
        try everything.save(in: directory)
        try markAndApprove([4])
        let changed = try await Deleter(library: FavoriteLibrary(edited: ["L4"], modified: .now + 60), store: store).run()
        XCTAssertEqual(changed.skipped, ["Item 4: changed since it was scanned; scan again to review it"])
        let report = try await Deleter(library: FavoriteLibrary(edited: ["L4"], modified: .now - 60), store: store).run()
        XCTAssertEqual(report.deleted, 1)
    }

    func testAnotherEditBeforeApprovalKeepsTheItemUntilItIsScannedAgain() async throws {
        try everything.save(in: directory)
        try setPreviewDate(4, .now - 600)
        try markAndApprove([4])
        let library = FavoriteLibrary(favorites: ["L3"], edited: ["L4"], modified: .now - 300)
        let report = try await Deleter(library: library, store: store).run()
        XCTAssertEqual(report.deleted, 0)
        try await Scanner(library: library, store: store).run { _ in }
        XCTAssertEqual(try store.marks().map(\.id), [1, 2, 3])
        try markAndApprove([4])
        try await Scanner(library: library, store: store).run { _ in }
        XCTAssertEqual(try status().approved, 1, "the new preview shows the last edit")
        let second = try await Deleter(library: library, store: store).run()
        XCTAssertEqual(second.deleted, 1)
    }

    func testContinuingAStoppedScanKeepsWhatWasDoneInBetween() async throws {
        try everything.save(in: directory)
        let library = FavoriteLibrary(favorites: ["L3"], edited: ["L2", "L4"])
        let stopping = FavoriteLibrary(favorites: ["L3"], edited: ["L2", "L4"], stops: true)
        do {
            try await Scanner(library: stopping, store: store).run { _ in }
            XCTFail("the scan was not stopped")
        } catch is CancellationError {}
        XCTAssertEqual(try store.scan()?.items.first { $0.id == 2 }?.isEdited, true)
        try ImageFile.save(smallPicture(), to: store.preview(2), quality: 0.5)
        try markAndApprove([2])
        try await Scanner(library: library, store: store).run { _ in }
        XCTAssertEqual(try status().approved, 1)
    }

    func testAnEditOfAnotherItemKeepsTheApproval() async throws {
        try markAndApprove([1])
        try await Scanner(library: FavoriteLibrary(favorites: ["L3"], edited: ["L2", "L4"]), store: store).run { _ in }
        XCTAssertEqual(try status().approved, 1)
    }

    private func setPreviewDate(_ id: Int, _ date: Date) throws {
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: store.preview(id).path)
    }

    func testProtectingAndAllowingAgainDoesNotOpenAFinishedPeriod() throws {
        try store.save(marks: [Mark(id: 1, verdict: .keep), Mark(id: 2, verdict: .delete, reason: .blurry, confidence: 1)])
        try Candidates(albums: false).save(in: directory)
        XCTAssertEqual(try status().stage, .done)
        try store.removeImages()
        try Candidates.standard.save(in: directory)
        XCTAssertEqual(try status().stage, .done, "nobody can review 2 without its picture")
    }

    func testProtectingAfterApprovalKeepsTheItem() async throws {
        try markAndApprove([1, 2])
        XCTAssertEqual(try status().approved, 2)
        try Candidates(albums: false).save(in: directory)
        XCTAssertEqual(try status().approved, 1)
        let shown = try review.model().groups.flatMap(\.cards).filter { $0.decided == true }.map(\.id)
        XCTAssertEqual(shown, [1], "the page sends these, and the approval must accept them")
        XCTAssertNoThrow(try review.approve(seen: Set(shown)))
        let library = FavoriteLibrary()
        _ = try await Deleter(library: library, store: store).run()
        let deleted = await library.deleted
        XCTAssertEqual(deleted, ["L1"])
    }

    func testProtectedAlbumsCountAsTheyAreNow() async throws {
        try markAndApprove([1])
        try Candidates(albums: false).save(in: directory)
        let report = try await Deleter(library: FavoriteLibrary(inAlbums: ["L1"]), store: store).run()
        XCTAssertEqual(report.skipped, ["Item 1: in an album"])
    }
}

private actor FavoriteLibrary: PhotoLibrary {
    private(set) var deleted: [String] = []
    private let favorites: Set<String>
    private let edited: Set<String>
    private let albums: Set<String>
    private let modified: Date?
    /// Whether the user stops the scan while it saves previews.
    private let stops: Bool
    init(favorites: Set<String> = [], edited: Set<String> = [], inAlbums: Set<String> = [], modified: Date? = nil, stops: Bool = false) {
        self.stops = stops
        self.favorites = favorites; self.edited = edited; albums = inAlbums; self.modified = modified
    }

    func authorize() {}
    func countsByMonth() -> [Period: ItemCount] { [:] }
    func assets(in period: Period) -> [SourceAsset] {
        (1...4).map { "L\($0)" }.map {
            SourceAsset(localId: $0, date: Date(), kind: .photo, width: 8, height: 8, duration: 0, isFavorite: favorites.contains($0),
                        isEdited: edited.contains($0), isScreenshot: false, isLive: false, burstId: nil, albums: [], modified: modified)
        }
    }
    func preview(_ localId: String, maxPixels: Int) throws -> CGImage {
        if stops { withUnsafeCurrentTask { $0?.cancel() }; throw CancellationError() }
        let context = CGContext(data: nil, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        guard let image = context?.makeImage() else { throw LibraryError.unavailable("x") }
        return image
    }
    func videoFrames(_ localId: String, count: Int, maxPixels: Int) -> [CGImage] { [] }
    func exportVideo(_ localId: String, to destination: URL) {}
    func filenames(_ ids: [String]) -> [String: String] { [:] }
    func sizes(_ ids: [String]) -> [String: Int64] { [:] }
    func inAlbums(_ ids: [String]) -> Set<String> { albums.intersection(ids) }
    func liveState(_ ids: [String]) -> [String: LiveState] {
        Dictionary(uniqueKeysWithValues: ids.filter { !deleted.contains($0) }.map { ($0, LiveState(isFavorite: favorites.contains($0), isEdited: edited.contains($0), modified: modified)) })
    }
    func delete(_ ids: [String]) { deleted += ids }
}
