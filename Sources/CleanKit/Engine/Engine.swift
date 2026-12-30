import Foundation

public struct Job: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable { case scan, delete }
    public let kind: Kind
    public let period: Period
    public var step = "Starting"
    public var done = 0
    public var total = 0
    public var running = true
    /// The outcome in words once it has finished.
    public var message: String?
}

public enum EngineError: LocalizedError {
    case busy(Job)
    public var errorDescription: String? {
        switch self { case .busy(let job): "Still busy with \(job.kind.rawValue) of \(job.period.title)." }
    }
}

/// Runs scans and deletions one at a time and knows where every year and month stands.
public actor Engine {
    public nonisolated let library: any PhotoLibrary
    public nonisolated let dataDirectory: URL
    public private(set) var job: Job?

    private var libraryCounts: [Period: ItemCount]?
    private var cache: [Int: (changed: Date, statuses: [PeriodStatus])] = [:]

    public init(library: any PhotoLibrary, dataDirectory: URL) {
        self.library = library; self.dataDirectory = dataDirectory
    }

    public nonisolated func store(_ period: Period) -> YearStore {
        YearStore(dataDirectory: dataDirectory, period: period)
    }
    public nonisolated var lessons: LessonStore { LessonStore(dataDirectory: dataDirectory) }

    public func candidates() throws -> Candidates { try Candidates.saved(in: dataDirectory) }

    public func allow(_ candidates: Candidates) throws {
        if let job, job.running { throw EngineError.busy(job) }
        try candidates.save(in: dataDirectory)
        cache = [:]
    }

    // MARK: - Status

    public func refreshCounts() async throws {
        libraryCounts = try await library.countsByMonth()
        cache = [:]
    }

    /// Every year, each followed by its months.
    public func overview() throws -> [PeriodStatus] {
        let years = Set(libraryCounts?.keys.map(\.year) ?? []).union(Self.storedYears(in: dataDirectory))
        return try years.sorted().flatMap { try statuses(of: $0) }
    }

    public static func storedYears(in directory: URL) -> [Int] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .compactMap { Period($0) }.filter { $0.month == nil }.map(\.year)
    }

    /// Every save replaces a file in the year's folder, so the folder's date tells whether anything changed.
    private func statuses(of year: Int) throws -> [PeriodStatus] {
        let store = store(Period(year: year))
        let changed = (try? FileManager.default.attributesOfItem(atPath: store.root.path))?[.modificationDate] as? Date
        if let changed, let cached = cache[year], cached.changed == changed { return cached.statuses }
        let statuses = try PeriodStatus.all(store, counts: libraryCounts)
        cache[year] = changed.map { ($0, statuses) }
        return statuses
    }

    // MARK: - Jobs

    public func scan(_ period: Period) async throws -> String {
        try await run(Job(kind: .scan, period: period)) { [library] store in
            let items = try await Scanner(library: library, store: store).run { progress in
                Task { await self.report(progress) }
            }
            let unreadable = items.filter { !$0.hasPreview }.count
            return "Scanned \(items.count) items"
                + (unreadable > 0 ? "; \(unreadable) could not be read and are left alone." : ".")
        }
    }

    public func delete(_ period: Period) async throws -> String {
        try await run(Job(kind: .delete, period: period)) { [library] store in
            let report = try await Deleter(library: library, store: store).run()
            return (["Deleted \(report.deleted) items. They stay in Recently Deleted for about 30 days."]
                    + report.skipped + [report.stopped].compactMap { $0 }).joined(separator: "\n")
        }
    }

    private func run(_ new: Job, work: @Sendable (YearStore) async throws -> String) async throws -> String {
        if let job, job.running { throw EngineError.busy(job) }
        job = new
        // Images may come or go without a change that the cache notices.
        defer { cache[new.period.year] = nil }
        do {
            let message = try await work(store(new.period))
            finish(message)
            try? await refreshCounts()
            return message
        } catch {
            finish(error.localizedDescription)
            throw error
        }
    }

    private func report(_ progress: ScanProgress) {
        guard var current = job, current.running else { return }
        // Progress arrives through separate tasks and may be out of order.
        if current.step == progress.step && progress.done < current.done { return }
        current.step = progress.step
        current.done = progress.done
        current.total = progress.total
        job = current
    }

    private func finish(_ message: String) {
        job?.running = false
        job?.message = message
    }
}
