import Foundation

/// The words and the progress the window shows for a period.
extension PeriodStatus {
    public var headline: String {
        switch stage {
        case .scan where unfinished > 0: "Scan not finished"
        case .scan: scanned == 0 && deleted == 0 ? "Not scanned" : "\(new.formatted()) new to scan"
        case .check: "Hidden photos to review"
        case .filter: marked == 0 ? "Ready to filter" : "\(marked.formatted()) of \(toMark.formatted()) filtered"
        case .review: "\(leftToReview.formatted()) to review"
        case .approve: "\(chosen.formatted()) chosen, not approved"
        case .delete: "\(approved.formatted()) approved to delete"
        case .done: "Done"
        }
    }

    /// Something was done here already.
    public var isStarted: Bool { scanned + unfinished + deleted > 0 }

    private var count: Int { inLibrary ?? scanned - deleted }
    /// How many items there are.
    public var size: String { "\(count.formatted()) \(count == 1 ? "item" : "items")" }

    public var detail: String {
        if stage == .scan, unfinished > 0 {
            return inLibrary == nil ? "\(unfinished.formatted()) read" : "\(unfinished.formatted()) of \(max(new, unfinished).formatted()) read"
        }
        let items = size
        if deleted > 0 {
            let share = (Double(deleted) / Double(count + deleted)).formatted(.percent.precision(.fractionLength(0)))
            return "\(items) left, \(deleted.formatted()) deleted (\(share))" + (saved.text.map { ", \($0)" } ?? "")
        }
        return stage != .scan && new > 0 ? "\(items), \(new.formatted()) not scanned" : items
    }

    /// How far scan, review of hidden photos, filter, review and delete are, each from 0 to 1.
    public var progress: [Double] {
        let isScanned = scanned + deleted > 0
        let scan = unfinished > 0 ? min(share(scanned + unfinished, of: scanned + max(new, unfinished)), 0.99)
            : isScanned ? share(scanned, of: scanned + new) : 0
        let check = !isScanned || scan == 0 ? 0 : marked >= toMark ? 1 : share(sendable - toCheck, of: sendable)
        let filter = !isScanned || scan == 0 ? 0 : share(marked, of: toMark)
        let review = suggested > 0 ? share(reviewed, of: suggested) : filter == 1 ? 1 : 0
        let delete = deleted + approved + chosen > 0 ? share(deleted, of: deleted + approved + chosen)
            : stage == .done ? 1 : 0
        // Whatever comes after an unfinished step cannot be finished either.
        let open = [scan, check, filter, review].contains { $0 < 1 }
        return [scan, check, filter, review, open ? min(delete, 0.99) : delete]
    }

    /// How much of what was suggested has been reviewed, from 0 to 1.
    public var reviewShare: Double { min(share(reviewed, of: suggested), 1) }
    /// Rounded down, so it says 100 only when nothing is left.
    public var reviewPercent: Int { suggested == 0 ? 100 : min(reviewed * 100 / suggested, 100) }

    private func share(_ part: Int, of total: Int) -> Double { total == 0 ? 1 : Double(part) / Double(total) }
}
