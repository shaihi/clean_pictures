import Foundation

/// What Photos says about an item right before deletion.
public struct LiveState: Sendable, Equatable {
    public let isFavorite: Bool
    public let isEdited: Bool
    /// When anything about it last changed.
    public let modified: Date?
    public init(isFavorite: Bool = false, isEdited: Bool = false, modified: Date? = nil) {
        self.isFavorite = isFavorite; self.isEdited = isEdited; self.modified = modified
    }
}

public struct DeletionPlan: Sendable, Equatable {
    public struct Skip: Sendable, Equatable {
        public let id: Int
        public let why: String
    }

    public let delete: [Item]
    public let skipped: [Skip]
}

/// Decides which approved items may really be deleted, using the library's current state.
public enum DeletionPlanner {
    /// - Parameter live: current state by Photos identifier; items missing from it no longer exist.
    /// - Parameter inAlbum: those that are in an album now, when albums keep an item.
    /// - Parameter seen: when the preview that the user approved was made, by number.
    public static func plan(
        approval: Approval, items: [Item], marks: [Mark], live: [String: LiveState], inAlbum: Set<String> = [],
        seen: [Int: Date] = [:]
    ) -> DeletionPlan {
        let itemsById = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let marksById = Dictionary(marks.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let approved = approval.decisions.filter(\.delete)

        let checked = approved.map { decision in
            (decision, basicProblem(itemsById[decision.id], live: live, inAlbum: inAlbum,
                                   seen: seen[decision.id] ?? approval.approvedAt))
        }
        let going = Set(checked.filter { $0.1 == nil }.map { $0.0.id })

        let results = checked.map { decision, problem -> (Int, String?) in
            if let problem { return (decision.id, problem) }
            guard let keeper = decision.keeper ?? marksById[decision.id]?.keeper, !decision.withoutKeeper else {
                return (decision.id, nil)
            }
            let keeperStays = !going.contains(keeper)
                && itemsById[keeper].map { live[$0.localId] != nil } ?? false
            return (decision.id, keeperStays ? nil : "the shot kept in its place is gone")
        }
        return DeletionPlan(
            delete: results.filter { $0.1 == nil }.compactMap { itemsById[$0.0] },
            skipped: results.compactMap { id, why in why.map { .init(id: id, why: $0) } }
        )
    }

    private static func basicProblem(_ item: Item?, live: [String: LiveState], inAlbum: Set<String>, seen: Date) -> String? {
        guard let item, let state = live[item.localId] else { return "no longer in the library" }
        // Also when favorites or edited items may go: the user approved it before this change.
        if state.isFavorite, !item.isFavorite || !item.candidates.favorites { return "now a favorite" }
        if state.isEdited, !item.isEdited || !item.candidates.edited { return "edited" }
        // Photos does not tell whether an edited item was edited once more, only that something changed.
        if state.isEdited || item.isEdited, let modified = state.modified, modified > seen {
            return "changed since it was scanned; scan again to review it"
        }
        if inAlbum.contains(item.localId) { return "in an album" }
        if item.isLocked { return "always stays, as chosen in Settings" }
        return nil
    }
}
