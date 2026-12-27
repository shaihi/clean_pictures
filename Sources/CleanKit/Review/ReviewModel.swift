import Foundation

/// What the review page shows: marked items in small groups, most certain first.
public struct ReviewModel: Encodable, Sendable {
    public struct Card: Encodable, Sendable {
        public let id: Int
        public let date: Date
        public let video: Bool
        public let duration: Double
        public let locked: Bool
        public let burst: Int?
        public let albums: [String]
        public let verdict: Verdict
        public let note: String?
        public let confidence: Double?
        /// The user's saved choice, or nil when not reviewed yet.
        public let decided: Bool?
    }

    public struct Group: Encodable, Sendable {
        public let id: String
        public let section: String
        public let similar: Bool
        public let cards: [Card]
    }

    public let period: Period
    public let title: String
    public let groups: [Group]
    public let approvedAt: Date?

    public static let pageSize = 12
    static let maybeTitle = "Maybe: Opus was not sure"

    /// - Parameter marks: only those of the period; the items may be those of the whole year.
    public init(period: Period, items scanned: [Item], marks: [Mark], decisions: [Decision], deleted: Set<Int>,
                approvedAt: Date?) {
        self.period = period
        title = period.title
        self.approvedAt = approvedAt
        let items = Dictionary(uniqueKeysWithValues: scanned.map { ($0.id, $0) })
        let marksById = Dictionary(marks.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let decided = Dictionary(uniqueKeysWithValues: decisions.map { ($0.id, $0.delete) })
        func card(_ id: Int) -> Card? {
            guard let item = items[id], !deleted.contains(id) else { return nil }
            let mark = marksById[id]
            return Card(id: id, date: item.date, video: item.kind == .video, duration: item.duration,
                        locked: item.isLocked, burst: item.burstCount, albums: item.albums, verdict: mark?.verdict ?? .keep,
                        note: mark?.note, confidence: mark?.confidence, decided: decided[id])
        }

        let marked = marks.filter { $0.verdict != .keep && !deleted.contains($0.id) }
        // A group stays visible as long as anything in it can still be deleted, even only its keeper.
        // Written in steps, because older compilers give up on one long expression.
        let marksByKeeper: [Int: [Mark]] = Dictionary(
            grouping: marks.filter { $0.verdict != .keep && $0.keeper != nil }, by: { $0.keeper! })
        let visible = marksByKeeper.filter { keeper, marks in
            marks.contains { !deleted.contains($0.id) } || (decided[keeper] == true && !deleted.contains(keeper))
        }
        let certainty: [Int: Double] = visible.mapValues { marks in marks.compactMap(\.confidence).min() ?? 0 }
        let keepers: [Int] = visible.keys.sorted { first, second in
            let (one, other) = (certainty[first]!, certainty[second]!)
            return one == other ? first < second : one > other
        }
        let similar: [Group] = keepers.map { keeper in
            let ids: [Int] = [keeper] + visible[keeper]!.map(\.id).sorted()
            return Group(id: "similar-\(keeper)", section: Reason.similar.title, similar: true, cards: ids.compactMap(card))
        }

        let singles = marked.filter { $0.keeper == nil }
        let byReason = Reason.allCases.filter { $0 != .similar }.flatMap { reason in
            Self.pages(singles.filter { $0.verdict == .delete && $0.reason == reason },
                       key: reason.rawValue, title: reason.title, card: card)
        }
        let maybes = Self.pages(singles.filter { $0.verdict == .maybe }, key: "maybe", title: Self.maybeTitle, card: card)
        groups = similar + byReason + maybes
    }

    private static func pages(_ marks: [Mark], key: String, title: String, card: (Int) -> Card?) -> [Group] {
        let sorted = marks.sorted { ($1.confidence ?? 0, $0.id) < ($0.confidence ?? 0, $1.id) }
        return stride(from: 0, to: sorted.count, by: pageSize).map { start in
            Group(id: "\(key)-\(sorted[start].id)", section: title, similar: false,
                  cards: sorted[start..<min(start + pageSize, sorted.count)].compactMap { card($0.id) })
        }
    }
}

public enum ReviewError: LocalizedError {
    case outdated
    public var errorDescription: String? {
        "This page no longer matches the saved choices. Reload it, check, and approve again."
    }
}

/// Saves review choices and the final approval.
public struct ReviewCommands: Sendable {
    private let store: YearStore
    private let lessons: LessonStore

    public init(store: YearStore, lessons: LessonStore) { self.store = store; self.lessons = lessons }

    public func model() throws -> ReviewModel {
        guard let scan = try store.scan() else { throw FilterError.notScanned(store.period) }
        let members = try store.members()
        return ReviewModel(period: store.period, items: scan.items, marks: try store.marks().filter { members.contains($0.id) },
                           decisions: try store.decisions(),
                           deleted: Set(try store.deletions().map(\.id)), approvedAt: try store.approval()?.approvedAt)
    }

    public func decide(_ new: [Decision]) throws {
        try revokeApproval(of: Set(new.map(\.id)))
        let locked = Set(try store.scan()?.items.filter(\.isLocked).map(\.id) ?? [])
        let allowed = new.filter { !($0.delete && locked.contains($0.id)) }
        let ids = Set(allowed.map(\.id))
        try store.save(decisions: try store.decisions().filter { !ids.contains($0.id) } + allowed)
    }

    public func undecide(_ ids: Set<Int>) throws {
        try revokeApproval(of: ids)
        try store.save(decisions: try store.decisions().filter { !ids.contains($0.id) })
    }

    /// Changing one choice cancels the approval of the whole period it was changed in, and of nothing else.
    private func revokeApproval(of changed: Set<Int>) throws {
        guard let approval = try store.approval() else { return }
        let revoked = try store.members().union(changed)
        let rest = approval.decisions.filter { !revoked.contains($0.id) }
        if store.period.month == nil || rest.isEmpty { return try store.removeApproval() }
        try store.save(approval: Approval(approvedAt: approval.approvedAt, decisions: rest))
    }

    /// Freezes the current choices as the list to delete. Deletes nothing.
    /// - Parameter seen: the items the page shows as deleted; anything else is refused.
    public func approve(seen: Set<Int>, now: Date = Date()) throws -> Approval {
        let members = try store.members()
        let all = try store.decisions()
        let decisions = all.filter { members.contains($0.id) }
        let gone = Set(try store.deletions().map(\.id))
        guard Set(decisions.filter(\.delete).map(\.id)).subtracting(gone) == seen else { throw ReviewError.outdated }
        let approval = Approval(approvedAt: now, decisions: decisions)
        // Approvals of other months stay.
        let others = try store.approval()?.decisions.filter { !members.contains($0.id) } ?? []
        try store.save(approval: Approval(approvedAt: now, decisions: others + decisions))
        let marks = try store.marks()
        try lessons.replace(year: store.year,
                            with: LessonStore.lessons(year: store.year, marks: marks, decisions: all))
        return approval
    }
}
