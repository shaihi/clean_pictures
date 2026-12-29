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

    public func prepare() throws {
        for directory in [previews, frames, sheets, media] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }

    public func scan() throws -> YearScan? { try load("scan.json") }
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
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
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

    public func decisions() throws -> [Decision] { try load("decisions.json") ?? [] }
    public func save(decisions: [Decision]) throws { try write(decisions, "decisions.json") }

    public func approval() throws -> Approval? { try load("approved.json") }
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

    private func file(_ name: String) -> URL { root.appendingPathComponent(name) }

    private func load<T: Decodable>(_ name: String) throws -> T? {
        let url = file(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSON.decoder.decode(T.self, from: Data(contentsOf: url))
    }

    private func locked<T>(_ work: () throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let descriptor = open(file(".lock").path, O_CREAT | O_RDWR, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        // Closing also releases the lock.
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX) == 0 else { throw CocoaError(.fileLocking) }
        return try work()
    }

    private func write<T: Encodable>(_ value: T, _ name: String) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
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
