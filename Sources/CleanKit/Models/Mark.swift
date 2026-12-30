import Foundation

public enum Verdict: String, Codable, Sendable { case keep, delete, maybe }

public enum Reason: String, Codable, Sendable, CaseIterable {
    case similar, blurry, accidental, screenshot, document
    case pointlessVideo = "pointless_video"
    case lowValue = "low_value"

    public var title: String {
        switch self {
        case .similar: "Similar shots"
        case .blurry: "Blurry or badly exposed"
        case .accidental: "Accidental shots"
        case .screenshot: "Screenshots"
        case .document: "Receipts, notes and other paperwork"
        case .pointlessVideo: "Pointless videos"
        case .lowValue: "Low value"
        }
    }
}

/// What Opus thinks of one item.
public struct Mark: Codable, Sendable, Equatable {
    public let id: Int
    public let verdict: Verdict
    public let reason: Reason?
    /// For `similar`: the item that stays in its place.
    public let keeper: Int?
    public let confidence: Double?
    public let note: String?

    public init(id: Int, verdict: Verdict, reason: Reason? = nil, keeper: Int? = nil,
                confidence: Double? = nil, note: String? = nil) {
        self.id = id; self.verdict = verdict; self.reason = reason
        self.keeper = keeper; self.confidence = confidence; self.note = note
    }
}

/// What the user decided about one item on the review page.
public struct Decision: Codable, Sendable, Equatable {
    public let id: Int
    public let delete: Bool
    /// The similar shot the user keeps instead, when it differs from the one Opus chose.
    public let keeper: Int?
    /// The user confirmed deleting a whole group of similar shots, so no keeper is required.
    public let withoutKeeper: Bool

    public init(id: Int, delete: Bool, keeper: Int? = nil, withoutKeeper: Bool = false) {
        self.id = id; self.delete = delete; self.keeper = keeper; self.withoutKeeper = withoutKeeper
    }
}

/// The exact list the user approved.
public struct Approval: Codable, Sendable, Equatable {
    public let approvedAt: Date
    public let decisions: [Decision]
    public init(approvedAt: Date, decisions: [Decision]) {
        self.approvedAt = approvedAt; self.decisions = decisions
    }
}

public struct DeletionRecord: Codable, Sendable, Equatable {
    public let id: Int
    public let localId: String
    public let date: Date
    public let deletedAt: Date
    public let reason: Reason?
    /// Missing in records of version 1.1.0 and earlier.
    public let kind: ItemKind?
    /// What the original took in the library. Nil when Photos did not say.
    public let bytes: Int64?
    /// True when `bytes` was worked out afterwards from similar items.
    public let isEstimate: Bool?

    public init(id: Int, localId: String, date: Date, deletedAt: Date, reason: Reason?,
                kind: ItemKind? = nil, bytes: Int64? = nil, isEstimate: Bool? = nil) {
        self.id = id; self.localId = localId; self.date = date; self.deletedAt = deletedAt
        self.reason = reason; self.kind = kind; self.bytes = bytes; self.isEstimate = isEstimate
    }
}
