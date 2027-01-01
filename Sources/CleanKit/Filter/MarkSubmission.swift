import Foundation

/// The JSON the assistant sends for one batch.
public struct MarkSubmission: Decodable, Sendable {
    public struct Entry: Decodable, Sendable {
        public let id: Int
        public let reason: Reason
        public let keeper: Int?
        public let confidence: Double
        public let note: String?
    }

    public let keep: [Int]
    public let delete: [Entry]
    public let maybe: [Entry]

    private enum Keys: String, CodingKey { case keep, delete, maybe }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        keep = try container.decodeIfPresent([Int].self, forKey: .keep) ?? []
        delete = try container.decodeIfPresent([Entry].self, forKey: .delete) ?? []
        maybe = try container.decodeIfPresent([Entry].self, forKey: .maybe) ?? []
    }
}

public struct SubmissionError: Error, CustomStringConvertible, Equatable {
    public let problems: [String]
    public var description: String { problems.joined(separator: "\n") }
}

public enum MarkValidator {
    /// Notes can come back in later prompts. Eight words, which the rules ask for, fit.
    static let noteLength = 80

    /// Turns a submission into marks, or lists everything wrong with it. Nothing is accepted partially.
    public static func marks(
        from submission: MarkSubmission, batch: [Int], items: [Int: Item], existing: [Mark]
    ) throws -> [Mark] {
        let judged = submission.keep + submission.delete.map(\.id) + submission.maybe.map(\.id)
        let expected = Set(batch.filter { items[$0].map(BatchPlanner.needsJudging) ?? false })
        let locked = Set(batch).subtracting(expected)
        let entries = submission.delete + submission.maybe

        var problems = coverageProblems(judged: judged, expected: expected, locked: locked)
        problems += entries.filter { locked.contains($0.id) }
            .map { "Item \($0.id) is locked and can only be kept." }
        problems += entries
            .filter { !(0...1).contains($0.confidence) }
            .map { "Item \($0.id): confidence must be between 0 and 1." }

        let staying = Set(submission.keep).union(locked)
            .union(existing.filter { $0.verdict == .keep }.map(\.id))
        problems += entries.filter { $0.reason == .similar }.compactMap { entry in
            guard let keeper = entry.keeper else {
                return "Item \(entry.id): reason \"similar\" needs a \"keeper\" id."
            }
            return staying.contains(keeper)
                ? nil : "Item \(entry.id): keeper \(keeper) is not in the keep list."
        }
        guard problems.isEmpty else { throw SubmissionError(problems: problems) }

        return submission.keep.filter { expected.contains($0) }.map { Mark(id: $0, verdict: .keep) }
            + submission.delete.map { mark($0, .delete) }
            + submission.maybe.map { mark($0, .maybe) }
    }

    private static func coverageProblems(judged: [Int], expected: Set<Int>, locked: Set<Int>) -> [String] {
        let counts = Dictionary(judged.map { ($0, 1) }, uniquingKeysWith: +)
        let missing = expected.subtracting(judged).sorted()
        let unknown = Set(judged).subtracting(expected).subtracting(locked).sorted()
        let repeated = counts.filter { $0.value > 1 }.keys.sorted()
        var problems: [String] = []
        if !missing.isEmpty { problems.append("Missing items: \(missing).") }
        if !unknown.isEmpty { problems.append("Not in this batch: \(unknown).") }
        if !repeated.isEmpty { problems.append("Listed more than once: \(repeated).") }
        return problems
    }

    private static func mark(_ entry: MarkSubmission.Entry, _ verdict: Verdict) -> Mark {
        Mark(id: entry.id, verdict: verdict, reason: entry.reason,
             keeper: entry.reason == .similar ? entry.keeper : nil,
             confidence: entry.confidence, note: entry.note?.oneLine(upTo: noteLength))
    }
}
