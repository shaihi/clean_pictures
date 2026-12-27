import Foundation

/// Where one year stands, for the app window and `./clean status`.
public struct YearStatus: Codable, Sendable, Identifiable, Equatable {
    public let year: Int
    public var id: Int { year }
    /// Items in Photos right now, or nil when the library was not asked.
    public var inLibrary: Int?
    public var scanned = 0
    public var toMark = 0
    public var marked = 0
    public var markedDelete = 0
    public var markedMaybe = 0
    public var reviewed = 0
    /// Approved and not deleted yet.
    public var approved = 0
    public var deleted = 0

    public var isFiltered: Bool { toMark > 0 && marked >= toMark }

    public init(year: Int, inLibrary: Int? = nil) { self.year = year; self.inLibrary = inLibrary }

    public init(store: YearStore, inLibrary: Int? = nil) throws {
        self.init(year: store.year, inLibrary: inLibrary)
        let items = try store.scan()?.items ?? []
        let ids = Set(items.map(\.id))
        let gone = Set(try store.deletions().map(\.id))
        let marks = try store.marks()
        let judgable = Set(items.filter(BatchPlanner.needsJudging).map(\.id))
        let decided = Set(try store.decisions().map(\.id))
        scanned = ids.count
        toMark = judgable.count
        marked = judgable.intersection(marks.map(\.id)).count
        markedDelete = marks.filter { $0.verdict == .delete }.count
        markedMaybe = marks.filter { $0.verdict == .maybe }.count
        reviewed = marks.filter { $0.verdict != .keep && decided.contains($0.id) }.count
        approved = try store.approval()?.decisions.filter { $0.delete && !gone.contains($0.id) }.count ?? 0
        deleted = gone.count
    }

    public var line: String {
        var parts = ["\(year):"]
        if let inLibrary { parts.append("\(inLibrary) in Photos,") }
        parts.append("\(scanned) scanned, \(marked)/\(toMark) marked (\(markedDelete) delete, \(markedMaybe) maybe),")
        parts.append("\(reviewed) reviewed, \(approved) approved, \(deleted) deleted")
        return parts.joined(separator: " ")
    }
}
