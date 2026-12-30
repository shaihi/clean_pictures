import Foundation

/// Where one year or month stands, for the app window and `./clean status`.
public struct PeriodStatus: Codable, Sendable, Identifiable, Equatable {
    /// What is waiting to be done next.
    public enum Stage: String, Codable, Sendable { case scan, check, filter, review, approve, delete, done }

    public let period: Period
    public var id: Period { period }
    /// Items in Photos right now, or nil when the library was not asked.
    public var inLibrary: Int?
    /// How many of those are videos.
    public var videosInLibrary: Int?
    /// Items in Photos that no scan has seen yet.
    public var new = 0
    public var scanned = 0
    /// Items that a scan has read before it was stopped. Scanning again continues after them.
    public var unfinished = 0
    /// Items that a filter could send, and how many of those the user has not decided about on the page of hidden photos.
    public var sendable = 0
    public var toCheck = 0
    public var toMark = 0
    public var marked = 0
    public var markedDelete = 0
    public var markedMaybe = 0
    /// Private items without a mark, which wait for the user alone.
    public var hidden = 0
    public var reviewed = 0
    /// Chosen for deletion on the review page, but not approved.
    public var chosen = 0
    /// Approved and not deleted yet.
    public var approved = 0
    public var deleted = 0
    public var saved = SavedSpace()
    /// The review page needs the previews, which are removed when a period is done.
    public var hasPreviews = false

    public var isFiltered: Bool { toMark + hidden > 0 && marked >= toMark }
    public var suggested: Int { markedDelete + markedMaybe + hidden }
    public var leftToReview: Int { suggested - reviewed }

    public var stage: Stage {
        if approved > 0 { return .delete }
        if marked < toMark { return toCheck > 0 ? .check : .filter }
        if leftToReview > 0 { return .review }
        if chosen > 0 { return .approve }
        return new > 0 || unfinished > 0 || (scanned == 0 && deleted == 0) ? .scan : .done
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
        return [year] + months.filter { ($0.inLibrary ?? 0) + $0.scanned + $0.unfinished + $0.deleted > 0 }
    }

    public var line: String {
        var parts = ["\(period):"]
        if let inLibrary { parts.append("\(inLibrary) in Photos,") }
        parts.append("\(scanned) scanned, \(marked)/\(toMark) marked (\(markedDelete) delete, \(markedMaybe) maybe),")
        if unfinished > 0 { parts.append("\(unfinished) read by an unfinished scan,") }
        if hidden > 0 { parts.append("\(hidden) private,") }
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
    let deletions: [DeletionRecord]
    let previews: Set<Int>
    let hidden: Set<Int>
    let privacy: PrivacyRecord
    /// What an unfinished scan has read, with the month when it is known.
    let unfinished: [Int: Int?]
    let index: MonthIndex

    init(_ store: YearStore) throws {
        let deletions = try store.deletions()
        self.deletions = deletions
        let items = try store.scan()?.items ?? []
        self.items = items
        marks = try store.marks()
        decisions = Dictionary(try store.decisions().map { ($0.id, $0.delete) }, uniquingKeysWith: { $1 })
        approved = Set(try store.approval()?.decisions.filter(\.delete).map(\.id) ?? [])
        gone = Set(deletions.map(\.id))
        privacy = try store.privacy()
        hidden = privacy.hidden.subtracting(marks.map(\.id))
        let files = (try? FileManager.default.contentsOfDirectory(atPath: store.previews.path)) ?? []
        previews = Set(files.compactMap { Int($0.replacingOccurrences(of: ".jpg", with: "")) })
        let started = try store.startedScan()
        let unscanned = previews.subtracting(items.map(\.id)).subtracting(gone)
        // Without any finished scan, every preview comes from an unfinished one, also of an app that did not record it.
        // Otherwise it can also be left from a photo that is no longer in Photos.
        unfinished = Dictionary(uniqueKeysWithValues: unscanned.filter { items.isEmpty || started[$0] != nil }.map { ($0, started[$0]) })
        index = MonthIndex(items: items, marks: marks, deletions: deletions)
    }

    func status(_ period: Period) -> PeriodStatus {
        // Items that disappeared from Photos in another way belong to no month and are not counted.
        let members = index.ids(in: period.month)
        let own = items.filter { members.contains($0.id) }
        let judgable = Set(own.filter(BatchPlanner.needsJudging).map(\.id)).subtracting(hidden)
        // A picture that got locked after it was marked always stays, so there is nothing to review or delete.
        let locked = Set(own.filter(\.isLocked).map(\.id)).subtracting(gone)
        let ownMarks = marks.filter { members.contains($0.id) && !locked.contains($0.id) }
        let ownHidden = hidden.intersection(members).subtracting(locked)
        let waiting = Set(own.map(\.id)).subtracting(gone)
        let chosen = waiting.subtracting(locked).filter { decisions[$0] == true }
        var status = PeriodStatus(period: period)
        status.scanned = own.count
        status.unfinished = unfinished.values.filter { period.month == nil || $0 == period.month }.count
        let marked = Set(ownMarks.map(\.id)), sendable = own.filter { PrivacyCheck.canBeSent($0) && !gone.contains($0.id)
            && (BatchPlanner.needsJudging($0) || previews.contains($0.id)) }
        status.sendable = sendable.count
        status.toCheck = sendable.filter { !marked.contains($0.id) && !privacy.isChecked($0.id) }.count
        status.toMark = judgable.count
        status.marked = judgable.intersection(marked).count
        status.markedDelete = ownMarks.filter { $0.verdict == .delete }.count
        status.markedMaybe = ownMarks.filter { $0.verdict == .maybe }.count
        status.hidden = ownHidden.count
        status.reviewed = (ownMarks.filter { $0.verdict != .keep }.map(\.id) + ownHidden)
            .filter { decisions[$0] != nil || gone.contains($0) }.count
        status.approved = waiting.subtracting(locked).intersection(approved).count
        status.chosen = chosen.subtracting(approved).count
        status.deleted = gone.intersection(members).count
        status.saved = SavedSpace(deletions.filter { members.contains($0.id) })
        status.hasPreviews = !previews.isDisjoint(with: waiting)
        return status
    }

    func present(in month: Int) -> Int {
        items.filter { !gone.contains($0.id) && Calendar.current.component(.month, from: $0.date) == month }.count
    }
}
