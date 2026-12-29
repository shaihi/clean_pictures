import XCTest
@testable import CleanKit

func makeItem(_ id: Int, group: Int? = nil, favorite: Bool = false, edited: Bool = false,
              preview: Bool = true, albums: [String] = [], kind: ItemKind = .photo) -> Item {
    Item(id: id, localId: "L\(id)", date: Date(timeIntervalSince1970: Double(id) * 1000), kind: kind,
         isFavorite: favorite, isEdited: edited, albums: albums, hasPreview: preview, group: group)
}

extension YearStore {
    /// As if the user had continued on the check page with nothing hidden.
    func passEverything() throws {
        let ids = Set(try scan()?.items.map(\.id) ?? [])
        try updatePrivacy { $0.passed.formUnion(ids) }
    }
}

func byId(_ items: [Item]) -> [Int: Item] { Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) }) }

final class BatchPlannerTests: XCTestCase {
    func testKeepsGroupsTogetherAndRespectsSize() {
        let items = (1...3).map { makeItem($0) } + (4...6).map { makeItem($0, group: 1) } + [makeItem(7)]
        XCTAssertEqual(BatchPlanner.batches(items: items, judged: [], size: 5), [[1, 2, 3], [4, 5, 6, 7]])
    }

    func testLockedItemsAppearOnlyInsideGroupsWithSomethingToJudge() {
        let items = [makeItem(1, favorite: true), makeItem(2, group: 1, favorite: true), makeItem(3, group: 1),
                     makeItem(4, group: 2, edited: true), makeItem(5, group: 2, favorite: true)]
        XCTAssertEqual(BatchPlanner.batches(items: items, judged: []), [[2, 3]])
    }

    func testSkipsJudgedAndUnreadableItems() {
        let items = [makeItem(1), makeItem(2, preview: false), makeItem(3)]
        XCTAssertEqual(BatchPlanner.batches(items: items, judged: [1]), [[3]])
    }

    func testSplitsOversizedGroups() {
        let items = (1...7).map { makeItem($0, group: 1) }
        XCTAssertEqual(BatchPlanner.batches(items: items, judged: [], size: 3), [[1, 2, 3], [4, 5, 6], [7]])
    }
}

final class MarkValidatorTests: XCTestCase {
    private let items = byId([makeItem(1), makeItem(2, group: 1), makeItem(3, group: 1), makeItem(4, favorite: true)])

    private func validate(_ json: String) throws -> [Mark] {
        let submission = try JSON.decoder.decode(MarkSubmission.self, from: Data(json.utf8))
        return try MarkValidator.marks(from: submission, batch: [1, 2, 3, 4], items: items, existing: [])
    }

    func testAcceptsCompleteBatch() throws {
        let marks = try validate(#"{"keep":[1,2],"delete":[{"id":3,"reason":"similar","keeper":2,"confidence":0.9}]}"#)
        XCTAssertEqual(marks.count, 3)
        XCTAssertEqual(marks.last?.keeper, 2)
    }

    func testLockedItemCanBeKeeper() throws {
        XCTAssertNoThrow(try validate(#"{"keep":[1,2],"delete":[{"id":3,"reason":"similar","keeper":4,"confidence":0.9}]}"#))
    }

    func testRejectsIncompleteOrUnsafeBatches() {
        let bad = [
            #"{"keep":[1,2]}"#,
            #"{"keep":[1,2,3,9]}"#,
            #"{"keep":[1,2,3,3]}"#,
            #"{"keep":[1,2],"delete":[{"id":3,"reason":"similar","confidence":0.9}]}"#,
            #"{"keep":[1],"delete":[{"id":2,"reason":"blurry","confidence":0.9},{"id":3,"reason":"similar","keeper":2,"confidence":0.9}]}"#,
            #"{"keep":[1,2],"delete":[{"id":3,"reason":"blurry","confidence":7}]}"#,
            #"{"keep":[1,2,3],"delete":[{"id":4,"reason":"blurry","confidence":0.9}]}"#,
            #"{"keep":[1,2],"delete":[{"id":3,"reason":"because","confidence":0.9}]}"#,
        ]
        for json in bad { XCTAssertThrowsError(try validate(json), json) }
    }
}

final class DeletionPlannerTests: XCTestCase {
    private let items = (1...4).map { makeItem($0) }
    private let marks = [Mark(id: 1, verdict: .keep),
                         Mark(id: 2, verdict: .delete, reason: .similar, keeper: 1, confidence: 0.9),
                         Mark(id: 3, verdict: .delete, reason: .blurry, confidence: 0.9)]

    private func plan(_ decisions: [Decision], live: [String: LiveState]) -> DeletionPlan {
        DeletionPlanner.plan(approval: Approval(approvedAt: Date(), decisions: decisions),
                             items: items, marks: marks, live: live)
    }

    private let allLive = ["L1": LiveState(), "L2": LiveState(), "L3": LiveState(), "L4": LiveState()]

    func testDeletesOnlyApprovedItems() {
        let plan = plan([Decision(id: 2, delete: true), Decision(id: 3, delete: false)], live: allLive)
        XCTAssertEqual(plan.delete.map(\.id), [2])
        XCTAssertTrue(plan.skipped.isEmpty)
    }

    func testSkipsNewFavoritesEditedAndMissing() {
        let live = ["L2": LiveState(isFavorite: true), "L3": LiveState(isEdited: true)]
        let plan = plan([2, 3, 4].map { Decision(id: $0, delete: true) }, live: live)
        XCTAssertTrue(plan.delete.isEmpty)
        XCTAssertEqual(plan.skipped.count, 3)
    }

    func testSkipsSimilarShotWhenKeeperIsGoneOrGoing() {
        let missing = allLive.filter { $0.key != "L1" }
        XCTAssertTrue(plan([Decision(id: 2, delete: true)], live: missing).delete.isEmpty)
        let both = [Decision(id: 1, delete: true), Decision(id: 2, delete: true)]
        XCTAssertEqual(plan(both, live: allLive).delete.map(\.id), [1])
    }

    func testUserMaySwapTheKeeper() {
        let swapped = [Decision(id: 1, delete: true, keeper: 2), Decision(id: 4, delete: true, keeper: 2)]
        XCTAssertEqual(plan(swapped, live: allLive).delete.map(\.id), [1, 4])
        let gone = allLive.filter { $0.key != "L2" }
        XCTAssertTrue(plan(swapped, live: gone).delete.isEmpty)
    }

    func testUserMayDeleteWholeGroupExplicitly() {
        let both = [1, 2].map { Decision(id: $0, delete: true, withoutKeeper: true) }
        XCTAssertEqual(plan(both, live: allLive).delete.map(\.id), [1, 2])
    }
}
