import Foundation

/// What the check page shows.
public struct PrivacyModel: Encodable, Sendable {
    public struct Picture: Encodable, Sendable {
        public let id: Int
        public let date: Date
        public let video: Bool
        public let hidden: Bool
        /// May be sent already, because the user continued before.
        public let passed: Bool
    }
    public let period: Period
    public let title: String
    /// Nothing new since the user last continued.
    public let isDone: Bool
    /// Only the labels were used, which find less.
    public let isBasic: Bool
    public let pictures: [Picture]
}

public enum PrivacyError: LocalizedError {
    case outdated, notLookedAt
    public var errorDescription: String? {
        switch self {
        case .outdated: "This page no longer matches the saved choices. Close this window, open it again from Clean Pictures, check, and send again."
        case .notLookedAt: "Clean Pictures has not looked for private photos here yet. Press Review hidden there: it does that first, and sends nothing before you continue on this page."
        }
    }
}

/// Decides, together with the user, which photos of a period may be sent to an assistant.
public struct PrivacyCheck: Sendable {
    let store: YearStore

    public init(store: YearStore) { self.store = store }

    /// What a filter could still send: everything to judge, and favorites or edited shots shown next to similar ones.
    func candidates() throws -> [Item] {
        let members = try store.members()
        let settled = Set(try store.marks().map(\.id)).union(try store.deletions().map(\.id))
        return try store.scan()?.items.filter {
            members.contains($0.id) && !settled.contains($0.id) && Self.canBeSent($0)
                // The pictures of a finished month are gone, also those of its favorites.
                && (BatchPlanner.needsJudging($0) || FileManager.default.fileExists(atPath: store.preview($0.id).path))
        } ?? []
    }

    static func canBeSent(_ item: Item) -> Bool { item.hasPreview && (BatchPlanner.needsJudging(item) || item.group != nil) }

    /// Whether the user has decided about everything that could be sent.
    public func isDone() throws -> Bool {
        let record = try store.privacy()
        return try candidates().allSatisfy { record.isChecked($0.id) }
    }

    /// What this Mac still has to look at, because the user has not decided about it.
    func unseen() throws -> [Item] {
        let record = try store.privacy()
        return try candidates().filter { !record.isChecked($0.id) && record.choices[$0.id] == nil && record.found[$0.id] == nil }
    }

    func save(_ findings: [Int: PrivacyRecord.Finding], isBasic: Bool = false) throws {
        try store.updatePrivacy { record in
            record.found.merge(findings) { $1 }
            record.basic = isBasic ? record.basic.union(findings.keys) : record.basic.subtracting(findings.keys)
        }
    }

    public func model() throws -> PrivacyModel {
        guard try unseen().isEmpty else { throw PrivacyError.notLookedAt }
        let items = try candidates()
        let record = try store.privacy()
        let hidden = record.hiding(items)
        return PrivacyModel(
            period: store.period, title: store.period.title, isDone: items.allSatisfy { record.isChecked($0.id) },
            isBasic: items.contains { record.basic.contains($0.id) && !record.isChecked($0.id) },
            pictures: items.sorted { ($0.date, $0.id) < ($1.date, $1.id) }.map {
                .init(id: $0.id, date: $0.date, video: $0.kind == .video, hidden: hidden.contains($0.id),
                      passed: record.passed.contains($0.id))
            })
    }

    /// Hiding works at once, also during a filter. Showing something again waits until the user continues.
    public func choose(_ ids: [Int], hide: Bool) throws {
        try store.updatePrivacy { record in
            for id in ids {
                record.choices[id] = hide
                if hide, record.passed.remove(id) != nil { record.hidden.insert(id) }
            }
        }
    }

    /// Waits for the user to continue on the check page, and looks at whatever a scan adds in the meantime.
    public func waitForUser(using finder: PrivatePhotoFinder, pause: TimeInterval = 1.5) async throws {
        while try !isDone() {
            try await finder.run { _, _ in }
            try await Task.sleep(for: .seconds(pause))
        }
    }

    /// Lets a filter send exactly these items.
    /// - Parameter seen: the items the page shows as not hidden; anything else is refused.
    public func pass(seen: Set<Int>) throws {
        guard try unseen().isEmpty else { throw PrivacyError.notLookedAt }
        let items = try candidates()
        let all = Set(items.map(\.id))
        // A choice made while it was hidden would have no card in the review anymore.
        let shownAgain = try store.privacy().hidden.intersection(seen)
        if try store.decisions().contains(where: { shownAgain.contains($0.id) }) { try store.undecide(shownAgain) }
        try store.updatePrivacy { record in
            let hidden = record.hiding(items)
            guard all.subtracting(hidden) == seen else { throw PrivacyError.outdated }
            record.passed = record.passed.subtracting(all).union(seen)
            record.hidden = record.hidden.subtracting(all).union(hidden)
        }
    }
}
