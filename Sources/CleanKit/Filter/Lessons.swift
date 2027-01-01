import Foundation

/// How often the user disagreed with each reason, so later batches can adapt.
public struct Lesson: Codable, Sendable, Equatable {
    public let year: Int
    public let reason: Reason
    public let marked: Int
    public let rescued: Int
    /// Notes of a few items the user kept although they were marked.
    public let examples: [String]
}

public struct LessonStore: Sendable {
    private let file: URL
    public init(dataDirectory: URL) { file = dataDirectory.appendingPathComponent("lessons.json") }

    public func all() throws -> [Lesson] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        return try JSON.decoder.decode([Lesson].self, from: Data(contentsOf: file))
    }

    public func replace(year: Int, with lessons: [Lesson]) throws {
        let others = try all().filter { $0.year != year }
        try JSON.encoder.encode(others + lessons).write(to: file, options: .atomic)
    }

    public static func lessons(year: Int, marks: [Mark], decisions: [Decision]) -> [Lesson] {
        let decided = Dictionary(uniqueKeysWithValues: decisions.map { ($0.id, $0.delete) })
        let reviewed = marks.filter { $0.verdict == .delete && decided[$0.id] != nil }
        return Dictionary(grouping: reviewed.filter { $0.reason != nil }, by: { $0.reason! })
            .map { reason, marks in
                let rescued = marks.filter { decided[$0.id] == false }
                return Lesson(year: year, reason: reason, marked: marks.count, rescued: rescued.count,
                              examples: Array(rescued.compactMap(\.note).prefix(5)))
            }
            .sorted { $0.reason.rawValue < $1.reason.rawValue }
    }

    public static func summary(_ lessons: [Lesson]) -> String {
        guard !lessons.isEmpty else { return "" }
        let lines = lessons.map { lesson in
            let examples = lesson.examples.isEmpty ? "" : " Kept: " + lesson.examples.map { $0.oneLine(upTo: MarkValidator.noteLength) }.joined(separator: "; ")
            return "- \(lesson.year) \(lesson.reason.rawValue): user kept \(lesson.rescued) of \(lesson.marked) marked.\(examples)"
        }
        return (["What the user changed in reviewed years:"] + lines).joined(separator: "\n")
    }
}
