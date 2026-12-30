import XCTest
@testable import CleanKit

final class SavedSpaceTests: XCTestCase {
    private func record(_ id: Int, _ kind: ItemKind?, _ bytes: Int64?) -> DeletionRecord {
        DeletionRecord(id: id, localId: "L\(id)", date: .now, deletedAt: .now, reason: nil, kind: kind, bytes: bytes)
    }

    func testPhotosAndVideosAreCountedApart() throws {
        let saved = SavedSpace([record(1, .photo, 2_000_000), record(2, .photo, 1_000_000), record(3, .video, 7_000_000)])
        XCTAssertEqual(saved, SavedSpace(photos: 3_000_000, videos: 7_000_000))
        let text = try XCTUnwrap(saved.text)
        XCTAssertTrue(text.hasPrefix("10 MB saved (photos 3 MB, videos 7 MB"), text)
    }

    func testAKindWithNothingDeletedIsLeftOut() {
        XCTAssertEqual(SavedSpace(photos: 3_000_000).text, "3 MB saved (photos 3 MB)")
    }

    func testUnknownSizesAreNotHidden() {
        XCTAssertNil(SavedSpace([record(1, nil, nil)]).text)
        let some = SavedSpace([record(1, .photo, 3_000_000), record(2, .photo, nil)])
        XCTAssertEqual(some.unmeasured, 1)
        XCTAssertEqual((some + SavedSpace(videos: 2_000_000)).text, "at least 5 MB saved (photos 3 MB, videos 2 MB)")
    }

    func testEstimatesAreCalledThat() {
        let old = DeletionRecord(id: 1, localId: "L1", date: .now, deletedAt: .now, reason: nil, kind: .photo, bytes: 3_000_000, isEstimate: true)
        XCTAssertEqual((SavedSpace([old]) + SavedSpace(videos: 2_000_000)).text, "about 5 MB saved (photos 3 MB, videos 2 MB)")
    }

    func testRecordsOfEarlierVersionsCanBeRead() throws {
        let old = #"[{"date":"2023-02-02T09:02:27Z","deletedAt":"2026-12-30T16:10:28Z","id":1,"localId":"L1","reason":"similar"}]"#
        XCTAssertNil(try JSON.decoder.decode([DeletionRecord].self, from: Data(old.utf8))[0].bytes)
    }
}
