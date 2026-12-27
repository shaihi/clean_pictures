import Foundation

/// What Photos says about an item right before deletion.
public struct LiveState: Sendable, Equatable {
    public let isFavorite: Bool
    public let isEdited: Bool
    public init(isFavorite: Bool = false, isEdited: Bool = false) {
        self.isFavorite = isFavorite; self.isEdited = isEdited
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
    public static func plan(
        approval: Approval, items: [Item], marks: [Mark], live: [String: LiveState]
    ) -> DeletionPlan {
        let itemsById = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        let marksById = Dictionary(marks.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let approved = approval.decisions.filter(\.delete)

        let checked = approved.map { decision in
            (decision, basicProblem(itemsById[decision.id], live: live))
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

    private static func basicProblem(_ item: Item?, live: [String: LiveState]) -> String? {
        guard let item, let state = live[item.localId] else { return "no longer in the library" }
        if state.isFavorite { return "now a favorite" }
        if state.isEdited { return "edited" }
        return nil
    }
}
