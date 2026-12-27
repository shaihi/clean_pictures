import Foundation

/// Splits a year or month into batches that fit one contact sheet, keeping similar shots together.
public enum BatchPlanner {
    public static let batchSize = 20

    /// Batches of items that still need a mark. Locked items appear only next to similar shots,
    /// so the assistant can use them as keepers.
    public static func batches(items: [Item], judged: Set<Int>, size: Int = batchSize) -> [[Int]] {
        let units = self.units(items: items, judged: judged, size: size)
        return units.reduce(into: [[Int]]()) { batches, unit in
            if let last = batches.last, last.count + unit.count <= size {
                batches[batches.count - 1] = last + unit
            } else {
                batches.append(unit)
            }
        }
    }

    public static func needsJudging(_ item: Item) -> Bool { !item.isLocked && item.hasPreview }

    /// Groups (or single items) in chronological order of their first member.
    private static func units(items: [Item], judged: Set<Int>, size: Int) -> [[Int]] {
        let sorted = items.filter(\.hasPreview).sorted { ($0.date, $0.id) < ($1.date, $1.id) }
        let groups = Dictionary(grouping: sorted.filter { $0.group != nil }, by: { $0.group! })
        var seen: Set<Int> = []
        var units: [[Int]] = []
        for item in sorted {
            guard let group = item.group else {
                if needsJudging(item), !judged.contains(item.id) { units.append([item.id]) }
                continue
            }
            guard seen.insert(group).inserted else { continue }
            let members = groups[group]!.filter { !judged.contains($0.id) }
            guard members.contains(where: needsJudging) else { continue }
            let ids = members.map(\.id)
            for start in stride(from: 0, to: ids.count, by: size) {
                units.append(Array(ids[start..<min(start + size, ids.count)]))
            }
        }
        return units
    }
}
