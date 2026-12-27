import Foundation

/// Tells which month every item of a year belongs to. Similar shots belong to the month of the first
/// one, and a marked shot to the month of the one that stays, so no group is ever split.
struct MonthIndex {
    private let months: [Int: Int]

    init(items: [Item], marks: [Mark], deletions: [DeletionRecord], calendar: Calendar = .current) {
        let grouped = items.compactMap { item in item.group.map { ($0, item.date) } }
        let start = Dictionary(grouped, uniquingKeysWith: min)
        let deleted = Dictionary(deletions.map { ($0.id, $0.date) }, uniquingKeysWith: { $1 })
        let dates = deleted.merging(items.map { ($0.id, $0.group.flatMap { start[$0] } ?? $0.date) }) { $1 }
        let keepers = Dictionary(marks.compactMap { mark in mark.keeper.map { (mark.id, $0) } }, uniquingKeysWith: { $1 })
        months = Dictionary(uniqueKeysWithValues: dates.map { id, date in
            (id, calendar.component(.month, from: keepers[id].flatMap { dates[$0] } ?? date))
        })
    }

    /// The items of one month, or of the whole year.
    func ids(in month: Int?) -> Set<Int> {
        guard let month else { return Set(months.keys) }
        return Set(months.filter { $0.value == month }.keys)
    }
}
