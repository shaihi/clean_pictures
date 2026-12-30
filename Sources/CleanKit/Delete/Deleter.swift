import Foundation

public struct DeletionReport: Codable, Sendable {
    public let deleted: Int
    public let skipped: [String]
    /// Set when it stopped early, for example because the user cancelled.
    public let stopped: String?
}

public enum DeletionError: LocalizedError {
    case notApproved(Period)
    public var errorDescription: String? {
        switch self {
        case .notApproved(let period): "Nothing is approved for \(period.title). Review it and press Approve first."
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
        let members = try store.members()
        guard let approval = try store.approval(), let scan = try store.scan(),
              approval.decisions.contains(where: { members.contains($0.id) })
        else { throw DeletionError.notApproved(store.period) }
        let done = Set(try store.deletions().map(\.id))
        // Changing a choice cancels its approval; comparing them again makes sure of it.
        let current = Dictionary(try store.decisions().map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let pending = Approval(approvedAt: approval.approvedAt, decisions: approval.decisions.filter {
            $0.delete && members.contains($0.id) && !done.contains($0.id) && current[$0.id] == $0
        })
        let marks = try store.marks()
        let byId = Dictionary(uniqueKeysWithValues: scan.items.map { ($0.id, $0) })
        let involved = Set(pending.decisions.map(\.id)).union(marks.compactMap(\.keeper))
            .union(pending.decisions.compactMap(\.keeper))
        let live = try await library.liveState(involved.compactMap { byId[$0]?.localId })
        let inAlbum = try Candidates.saved(in: store.root.deletingLastPathComponent()).albums ? []
            : try await library.inAlbums(pending.decisions.compactMap { byId[$0.id]?.localId })
        let seen = Dictionary(uniqueKeysWithValues: Set(pending.decisions.map(\.id)).compactMap { id in
            store.previewDate(id).map { (id, $0) }
        })
        return DeletionPlanner.plan(approval: pending, items: scan.items, marks: marks, live: live, inAlbum: inAlbum, seen: seen)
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
            // Photos no longer tells once they are deleted. Not knowing a size is no reason to stop.
            let sizes = (try? await library.sizes(batch.map(\.localId))) ?? [:]
            do {
                try await library.delete(batch.map(\.localId))
                // Recorded after every batch, so a later run never repeats finished work.
                try store.append(deletions: batch.map {
                    DeletionRecord(id: $0.id, localId: $0.localId, date: $0.date, deletedAt: Date(),
                                   reason: reasons[$0.id] ?? nil, kind: $0.kind, bytes: sizes[$0.localId])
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

    /// Previews go once everything is marked and reviewed, and no choice still waits for approval or deletion.
    /// An approved item that was skipped needs its preview to be reviewed again.
    private func removeImagesIfFinished() throws {
        guard let status = try PeriodStatus.all(store).first(where: { $0.period == store.period }) else { return }
        if status.isFiltered && status.leftToReview == 0 && status.chosen == 0 && status.approved == 0 { try store.removeImages() }
    }
}
