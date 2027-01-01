import Foundation

/// Files of one year: `data/<year>/`. JSON records stay; previews are removed when their period is done.
/// A month uses the files of its year, so work done by month counts for the year and the other way round.
public struct YearStore: Sendable {
    public let period: Period
    public let root: URL
    public var year: Int { period.year }

    public init(dataDirectory: URL, period: Period) {
        self.period = period
        self.root = dataDirectory.appendingPathComponent(String(period.year), isDirectory: true)
    }

    /// Numbers of the items that belong to this period, including deleted ones.
    public func members() throws -> Set<Int> {
        MonthIndex(items: try scan()?.items ?? [], marks: try marks(), deletions: try deletions()).ids(in: period.month)
    }

    public var previews: URL { root.appendingPathComponent("previews", isDirectory: true) }
    public var frames: URL { root.appendingPathComponent("frames", isDirectory: true) }
    private var allSheets: URL { root.appendingPathComponent("sheets", isDirectory: true) }
    /// The pictures of the current batch, all that a Claude session may open.
    /// One folder per period, because sessions for different months can run at the same time.
    public var sheets: URL { allSheets.appendingPathComponent(period.description, isDirectory: true) }
    public var media: URL { root.appendingPathComponent("media", isDirectory: true) }

    /// Folders with pictures of everything, which an assistant must not open.
    public static let closedFolders = ["previews", "frames", "media"]

    /// Removes the batches of filters that were stopped. A photo in them may have been hidden since.
    public static func removeOldSheets(in dataDirectory: URL) throws {
        for year in names(in: dataDirectory) where Int(year) != nil {
            for name in names(in: dataDirectory.appendingPathComponent("\(year)/sheets")) {
                guard let period = Period(name) else { continue }
                let store = YearStore(dataDirectory: dataDirectory, period: period)
                guard let lock = try store.filterLock() else { continue }
                defer { withExtendedLifetime(lock) {} }
                try FileManager.default.removeItem(at: store.sheets)
            }
        }
    }

    private static func names(in folder: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    public func preview(_ id: Int) -> URL { previews.appendingPathComponent("\(id).jpg") }
    public func framesSheet(_ id: Int) -> URL { frames.appendingPathComponent("\(id).jpg") }

    /// When the preview was made, which is the state of the item that the user and the assistant see.
    func previewDate(_ id: Int) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: preview(id).path))?[.modificationDate] as? Date
    }

    public func prepare() throws {
        try makeRoot()
        for directory in [previews, frames, sheets, media] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }

    /// The items know what the user allows to be suggested for deletion.
    public func scan() throws -> YearScan? {
        guard let scan: YearScan = try load("scan.json") else { return nil }
        let candidates = try Candidates.saved(in: root.deletingLastPathComponent())
        let items = scan.items.map { item in
            var item = item
            item.candidates = candidates
            return item
        }
        // Without its preview nobody can judge or review an item that was locked when its period was finished, so it
        // stays locked until it is scanned again. Otherwise a change in Settings would open every finished year.
        let unseen = items.filter {
            ($0.isFavorite || $0.isEdited || !$0.albums.isEmpty) && !$0.isLocked && $0.hasPreview
                && !FileManager.default.fileExists(atPath: preview($0.id).path)
        }
        let closed = unseen.isEmpty ? [] : Set(unseen.map(\.id)).subtracting(try settled())
        return YearScan(year: scan.year, scannedAt: scan.scannedAt, items: items.map { item in
            guard closed.contains(item.id) else { return item }
            var item = item
            item.candidates = .none
            return item
        })
    }

    /// Items with an outcome: gone, or staying.
    private func settled() throws -> Set<Int> {
        Set(try deletions().map(\.id)).union(try marks().filter { $0.verdict == .keep }.map(\.id))
            .union(try decisions().filter { !$0.delete }.map(\.id))
    }

    /// For items whose picture was changed: whatever was made of the old one, or decided about it.
    /// What the user hid stays hidden.
    func forget(pictures ids: Set<Int>) throws {
        guard !ids.isEmpty else { return }
        // Dropping a choice cancels the approval, so only when there is one.
        let chosen = ids.intersection(try decisions().map(\.id))
        if !chosen.isEmpty { try undecide(chosen) }
        try updateMarks { $0.filter { !ids.contains($0.id) } }
        try updatePrivacy { record in
            for id in ids where !record.hidden.contains(id) && record.choices[id] != true {
                record.found[id] = nil
                record.choices[id] = nil
                record.basic.remove(id)
                record.passed.remove(id)
            }
        }
        let files = ids.flatMap { [preview($0), framesSheet($0), media.appendingPathComponent("\($0).jpg"), media.appendingPathComponent("\($0).mp4")] }
        for file in files where FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }

    public func save(scan: YearScan) throws { try write(scan, "scan.json") }

    /// The number of every item ever seen, by Photos identifier. Numbers are never reused, so a
    /// new photo can never inherit the preview or the mark of a deleted one.
    public func numbers() throws -> [String: Int] { try load("numbers.json") ?? [:] }
    public func save(numbers: [String: Int]) throws { try write(numbers, "numbers.json") }

    /// The month of every item in a scan that has started and not ended, by number.
    func startedScan() throws -> [Int: Int] { try load("started-scan.json") ?? [:] }
    func save(startedScan: [Int: Int]) throws {
        guard startedScan.isEmpty else { return try write(startedScan, "started-scan.json") }
        let url = file("started-scan.json")
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    public func marks() throws -> [Mark] { try load("marks.json") ?? [] }
    public func save(marks: [Mark]) throws { try write(marks, "marks.json") }
    /// Changes the marks while no other session can, because each session is a process of its own.
    public func updateMarks(_ change: ([Mark]) throws -> [Mark]) throws {
        try locked { try save(marks: try change(try marks())) }
    }

    public func privacy() throws -> PrivacyRecord { try load("private.json") ?? PrivacyRecord() }
    public func updatePrivacy(_ change: (inout PrivacyRecord) throws -> Void) throws {
        try locked {
            var record = try privacy()
            try change(&record)
            try write(record, "private.json")
        }
    }

    /// Taken by a filter for as long as it holds on to the result. Nil when another one has it.
    public func filterLock() throws -> FileHandle? {
        try makeRoot()
        let descriptor = open(file(".filter-\(period).lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        if flock(descriptor, LOCK_EX | LOCK_NB) == 0 { return handle }
        guard errno == EWOULDBLOCK else { throw CocoaError(.fileLocking) }
        return nil
    }

    /// Whether a filter is working on exactly this period, in the app or in Terminal.
    public func isBeingFiltered() throws -> Bool { try filterLock() == nil }

    private var pendingName: String { period.month.map { String(format: "pending-%02d.json", $0) } ?? "pending.json" }
    public func pendingBatch() throws -> [Int]? { try load(pendingName) }
    public func save(pendingBatch: [Int]) throws { try write(pendingBatch, pendingName) }
    public func clearPendingBatch() { try? FileManager.default.removeItem(at: file(pendingName)) }

    public func decisions() throws -> [Decision] { Self.onePerItem(try load("decisions.json") ?? []) }
    public func save(decisions: [Decision]) throws { try write(decisions, "decisions.json") }

    public func approval() throws -> Approval? {
        let saved: Approval? = try load("approved.json")
        return saved.map { Approval(approvedAt: $0.approvedAt, decisions: Self.onePerItem($0.decisions)) }
    }
    public func save(approval: Approval) throws { try write(approval, "approved.json") }

    /// Called whenever a choice changes, so only an approval of the current choices can be used.
    public func removeApproval() throws {
        let url = file("approved.json")
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }

    public func deletions() throws -> [DeletionRecord] { try load("deleted.json") ?? [] }
    public func append(deletions new: [DeletionRecord]) throws {
        try write(try deletions() + new, "deleted.json")
    }

    /// Removes the images of the period but keeps every record.
    public func removeImages() throws {
        guard period.month == nil else {
            let names = try members().map(String.init)
            let files = names.flatMap { name in
                [previews, frames, media].map { $0.appendingPathComponent("\(name).jpg") }
                    + [media.appendingPathComponent("\(name).mp4")]
            }
            for file in files + [sheets] where FileManager.default.fileExists(atPath: file.path) {
                try FileManager.default.removeItem(at: file)
            }
            return
        }
        for directory in [previews, frames, allSheets, media]
        where FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }

    // MARK: - Private

    /// An earlier version could save two choices for one item. The later one counts.
    private static func onePerItem(_ decisions: [Decision]) -> [Decision] {
        var seen: Set<Int> = []
        return decisions.reversed().filter { seen.insert($0.id).inserted }.reversed()
    }

    private func file(_ name: String) -> URL { root.appendingPathComponent(name) }

    /// The data folder first, so that it is closed to others too when this is what makes it.
    private func makeRoot() throws {
        try DataFolder.create(root.deletingLastPathComponent())
        try DataFolder.create(root)
    }

    private func load<T: Decodable>(_ name: String) throws -> T? {
        let url = file(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSON.decoder.decode(T.self, from: Data(contentsOf: url))
    }

    private func locked<T>(_ work: () throws -> T) throws -> T {
        try makeRoot()
        let descriptor = open(file(".lock").path, O_CREAT | O_RDWR, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        // Closing also releases the lock.
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX) == 0 else { throw CocoaError(.fileLocking) }
        return try work()
    }

    private func write<T: Encodable>(_ value: T, _ name: String) throws {
        try makeRoot()
        try JSON.encoder.encode(value).write(to: file(name), options: .atomic)
    }
}

public enum JSON {
    public static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
