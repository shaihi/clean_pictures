import Foundation

public struct DeletionReport: Codable, Sendable {
    public let deleted: Int
    public let skipped: [String]
    /// Set when it stopped early, for example because the user cancelled.
    public let stopped: String?
}

public enum DeletionError: LocalizedError {
    case notApproved(Int)
    public var errorDescription: String? {
        switch self {
        case .notApproved(let year): "Nothing is approved for \(year). Review it and press Approve first."
        }
    }
}

/// Deletes exactly the approved list. macOS asks for confirmation once per batch.
public struct Deleter: Sendable {
    static let batchSize = 500

    private let library: any PhotoLibrary
    private let store: YearStore

    public init(library: any PhotoLibrary, store: YearStore) { self.library = library; self.store = store }

    public func plan() async throws -> DeletionPlan {
        guard let approval = try store.approval(), let scan = try store.scan() else {
            throw DeletionError.notApproved(store.year)
        }
        let done = Set(try store.deletions().map(\.id))
        let pending = Approval(approvedAt: approval.approvedAt,
                               decisions: approval.decisions.filter { $0.delete && !done.contains($0.id) })
        let marks = try store.marks()
        let byId = Dictionary(uniqueKeysWithValues: scan.items.map { ($0.id, $0) })
        let involved = Set(pending.decisions.map(\.id)).union(marks.compactMap(\.keeper))
            .union(pending.decisions.compactMap(\.keeper))
        let live = try await library.liveState(involved.compactMap { byId[$0]?.localId })
        return DeletionPlanner.plan(approval: pending, items: scan.items, marks: marks, live: live)
    }

    /// Plans again before every batch, because the user may change things while macOS waits for an answer.
    public func run() async throws -> DeletionReport {
        let reasons = Dictionary(try store.marks().map { ($0.id, $0.reason) }, uniquingKeysWith: { $1 })
        var plan = try await plan()
        var skipped: [Int: String] = [:]
        var deleted = 0
        while true {
            for skip in plan.skipped { skipped[skip.id] = skip.why }
            let batch = Array(plan.delete.prefix(Self.batchSize))
            if batch.isEmpty { break }
            do {
                try await library.delete(batch.map(\.localId))
                // Recorded after every batch, so a later run never repeats finished work.
                try store.append(deletions: batch.map {
                    DeletionRecord(id: $0.id, localId: $0.localId, date: $0.date, deletedAt: Date(),
                                   reason: reasons[$0.id] ?? nil)
                })
                deleted += batch.count
                plan = try await self.plan()
            } catch {
                return report(deleted, skipped, stopped: error.localizedDescription)
            }
        }
        try removeImagesIfFinished()
        return report(deleted, skipped, stopped: nil)
    }

    private func report(_ deleted: Int, _ skipped: [Int: String], stopped: String?) -> DeletionReport {
        DeletionReport(deleted: deleted, skipped: skipped.sorted { $0.key < $1.key }.map { "Item \($0.key): \($0.value)" },
                       stopped: stopped)
    }

    /// Previews go once every item is marked and every mark has been reviewed.
    private func removeImagesIfFinished() throws {
        guard try YearStatus(store: store).isFiltered else { return }
        let decided = Set(try store.decisions().map(\.id))
        let open = try store.marks().filter { $0.verdict != .keep && !decided.contains($0.id) }
        if open.isEmpty { try store.removeImages() }
    }
}
