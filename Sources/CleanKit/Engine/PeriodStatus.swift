import Foundation

/// Where one year or month stands, for the app window and `./clean status`.
public struct PeriodStatus: Codable, Sendable, Identifiable, Equatable {
    /// What is waiting to be done next.
    public enum Stage: String, Codable, Sendable { case scan, filter, review, approve, delete, done }

    public let period: Period
    public var id: Period { period }
    /// Items in Photos right now, or nil when the library was not asked.
    public var inLibrary: Int?
    /// How many of those are videos.
    public var videosInLibrary: Int?
    /// Items in Photos that no scan has seen yet.
    public var new = 0
    public var scanned = 0
    public var toMark = 0
    public var marked = 0
    public var markedDelete = 0
    public var markedMaybe = 0
    public var reviewed = 0
    /// Chosen for deletion on the review page, but not approved.
    public var chosen = 0
    /// Approved and not deleted yet.
    public var approved = 0
    public var deleted = 0
    /// The review page needs the previews, which are removed when a period is done.
    public var hasPreviews = false

    public var isFiltered: Bool { toMark > 0 && marked >= toMark }
    public var suggested: Int { markedDelete + markedMaybe }
    public var leftToReview: Int { suggested - reviewed }

    public var stage: Stage {
        if approved > 0 { return .delete }
        if marked < toMark { return .filter }
        if leftToReview > 0 { return .review }
        if chosen > 0 { return .approve }
        return new > 0 || (scanned == 0 && deleted == 0) ? .scan : .done
    }

    public init(period: Period) { self.period = period }

    /// The year of the store, followed by its months that have anything in them.
    public static func all(_ store: YearStore, counts: [Period: ItemCount]? = nil) throws -> [PeriodStatus] {
        let records = try Records(store)
        let months = (1...12).map { month -> PeriodStatus in
            let period = Period(year: store.year, month: month)
            var status = records.status(period)
            status.inLibrary = counts.map { $0[period]?.total ?? 0 }
            status.videosInLibrary = counts.map { $0[period]?.videos ?? 0 }
            // Counted by date alone, the way Photos counts.
            status.new = max(0, (status.inLibrary ?? 0) - records.present(in: month))
            return status
        }
        var year = records.status(store.period.wholeYear)
        year.inLibrary = counts.map { _ in months.compactMap(\.inLibrary).reduce(0, +) }
        year.videosInLibrary = counts.map { _ in months.compactMap(\.videosInLibrary).reduce(0, +) }
        year.new = months.map(\.new).reduce(0, +)
        return [year] + months.filter { ($0.inLibrary ?? 0) + $0.scanned + $0.deleted > 0 }
    }

    public var line: String {
        var parts = ["\(period):"]
        if let inLibrary { parts.append("\(inLibrary) in Photos,") }
        parts.append("\(scanned) scanned, \(marked)/\(toMark) marked (\(markedDelete) delete, \(markedMaybe) maybe),")
        parts.append("\(reviewed) reviewed, \(approved) approved, \(deleted) deleted")
        return parts.joined(separator: " ")
    }
}

/// The records of one year, read once for all of its months.
private struct Records {
    let items: [Item]
    let marks: [Mark]
    let decisions: [Int: Bool]
    let approved: Set<Int>
    let gone: Set<Int>
    let previews: Set<Int>
    let index: MonthIndex

    init(_ store: YearStore) throws {
        let deletions = try store.deletions()
        items = try store.scan()?.items ?? []
        marks = try store.marks()
        decisions = Dictionary(try store.decisions().map { ($0.id, $0.delete) }, uniquingKeysWith: { $1 })
        approved = Set(try store.approval()?.decisions.filter(\.delete).map(\.id) ?? [])
        gone = Set(deletions.map(\.id))
        let files = (try? FileManager.default.contentsOfDirectory(atPath: store.previews.path)) ?? []
        previews = Set(files.compactMap { Int($0.replacingOccurrences(of: ".jpg", with: "")) })
        index = MonthIndex(items: items, marks: marks, deletions: deletions)
    }

    func status(_ period: Period) -> PeriodStatus {
        // Items that disappeared from Photos in another way belong to no month and are not counted.
        let members = index.ids(in: period.month)
        let own = items.filter { members.contains($0.id) }
        let judgable = Set(own.filter(BatchPlanner.needsJudging).map(\.id))
        // A picture made a favorite after it was marked always stays, so there is nothing to review.
        let locked = Set(own.filter(\.isLocked).map(\.id)).subtracting(gone)
        let ownMarks = marks.filter { members.contains($0.id) && !locked.contains($0.id) }
        let waiting = Set(own.map(\.id)).subtracting(gone)
        let chosen = waiting.filter { decisions[$0] == true }
        var status = PeriodStatus(period: period)
        status.scanned = own.count
        status.toMark = judgable.count
        status.marked = judgable.intersection(ownMarks.map(\.id)).count
        status.markedDelete = ownMarks.filter { $0.verdict == .delete }.count
        status.markedMaybe = ownMarks.filter { $0.verdict == .maybe }.count
        status.reviewed = ownMarks.filter { $0.verdict != .keep && (decisions[$0.id] != nil || gone.contains($0.id)) }.count
        status.approved = waiting.intersection(approved).count
        status.chosen = chosen.subtracting(approved).count
        status.deleted = gone.intersection(members).count
        status.hasPreviews = !previews.isDisjoint(with: waiting)
        return status
    }

    func present(in month: Int) -> Int {
        items.filter { !gone.contains($0.id) && Calendar.current.component(.month, from: $0.date) == month }.count
    }
}
