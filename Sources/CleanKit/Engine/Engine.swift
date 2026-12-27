import Foundation

public struct Job: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable { case scan, delete }
    public let kind: Kind
    public let year: Int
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
        switch self { case .busy(let job): "Still busy with \(job.kind.rawValue) of \(job.year)." }
    }
}

/// Runs scans and deletions one at a time and knows the state of every year.
public actor Engine {
    public nonisolated let library: any PhotoLibrary
    public nonisolated let dataDirectory: URL
    public private(set) var job: Job?

    private var libraryCounts: [Int: Int]?
    private var cache: [Int: (changed: Date, status: YearStatus)] = [:]

    public init(library: any PhotoLibrary, dataDirectory: URL) {
        self.library = library; self.dataDirectory = dataDirectory
    }

    public nonisolated func store(_ year: Int) -> YearStore { YearStore(dataDirectory: dataDirectory, year: year) }
    public nonisolated var lessons: LessonStore { LessonStore(dataDirectory: dataDirectory) }

    // MARK: - Status

    public func refreshCounts() async throws { libraryCounts = try await library.countsByYear() }

    public func overview() throws -> [YearStatus] {
        let years = Set(libraryCounts?.keys.map { $0 } ?? []).union(Self.storedYears(in: dataDirectory))
        return try years.sorted().map { year in
            var status = try storedStatus(year)
            status.inLibrary = libraryCounts?[year]
            return status
        }
    }

    public static func storedYears(in directory: URL) -> [Int] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).compactMap(Int.init)
    }

    /// Every save replaces a file in the year's folder, so the folder's date tells whether anything changed.
    private func storedStatus(_ year: Int) throws -> YearStatus {
        let root = store(year).root
        guard let changed = try? FileManager.default.attributesOfItem(atPath: root.path)[.modificationDate] as? Date
        else { return YearStatus(year: year) }
        if let cached = cache[year], cached.changed == changed { return cached.status }
        let status = try YearStatus(store: store(year))
        cache[year] = (changed, status)
        return status
    }

    // MARK: - Jobs

    public func scan(_ year: Int) async throws -> String {
        try await run(Job(kind: .scan, year: year)) { [library] store in
            let scan = try await Scanner(library: library, store: store).run { progress in
                Task { await self.report(progress) }
            }
            let unreadable = scan.items.filter { !$0.hasPreview }.count
            return "Scanned \(scan.items.count) items"
                + (unreadable > 0 ? "; \(unreadable) could not be read and are left alone." : ".")
        }
    }

    public func delete(_ year: Int) async throws -> String {
        try await run(Job(kind: .delete, year: year)) { [library] store in
            let report = try await Deleter(library: library, store: store).run()
            return (["Deleted \(report.deleted) items. They stay in Recently Deleted for about 30 days."]
                    + report.skipped + [report.stopped].compactMap { $0 }).joined(separator: "\n")
        }
    }

    private func run(_ new: Job, work: @Sendable (YearStore) async throws -> String) async throws -> String {
        if let job, job.running { throw EngineError.busy(job) }
        job = new
        do {
            let message = try await work(store(new.year))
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
