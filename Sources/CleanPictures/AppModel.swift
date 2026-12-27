import AppKit
import CleanKit

/// One year with its months.
struct YearSection: Identifiable, Equatable {
    let year: PeriodStatus
    let months: [PeriodStatus]
    var id: Period { year.period }
}

/// State of the window. Refreshes regularly because marking happens in another process.
@MainActor
final class AppModel: ObservableObject {
    /// Newest year first; the months of a year in calendar order.
    @Published private(set) var sections: [YearSection] = []
    @Published private(set) var job: Job?
    @Published private(set) var isLoading = true
    @Published var problem: String?

    private let project: Project
    private let engine: Engine
    private var address: ServerAddress?
    /// The outcome the user has closed.
    private var dismissed: Job?

    init(project: Project) {
        self.project = project
        engine = Engine(library: project.library, dataDirectory: project.data)
    }

    var isBusy: Bool { job?.running == true }

    func start() async {
        await attempt { self.address = try await LocalServer(engine: self.engine, page: self.project.reviewPage()).start() }
        await reloadLibrary()
        isLoading = false
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: .seconds(1))
        }
    }

    func reloadLibrary() async { await attempt { try await self.engine.refreshCounts() } }

    func scan(_ period: Period) async { await attempt { _ = try await self.engine.scan(period) } }

    func delete(_ period: Period) async { await attempt { _ = try await self.engine.delete(period) } }

    func filter(_ period: Period) async {
        await attempt { try FilterSession(project: self.project, period: period).open() }
    }

    func review(_ period: Period) {
        guard let address else { return }
        NSWorkspace.shared.open(address.reviewURL(period))
    }

    func dismissJob() {
        dismissed = job
        job = nil
    }

    private func refresh() async {
        let latest = await engine.job
        let shown = latest == dismissed ? nil : latest
        if shown != job { job = shown }
        guard let statuses = try? await engine.overview() else { return }
        let months = Dictionary(grouping: statuses.filter { $0.period.month != nil }, by: \.period.wholeYear)
        let current = statuses.filter { $0.period.month == nil }.reversed()
            .map { YearSection(year: $0, months: months[$0.period] ?? []) }
        if current != sections { sections = current }
    }

    private func attempt(_ work: @escaping () async throws -> Void) async {
        do {
            problem = nil
            try await work()
        } catch {
            problem = error.localizedDescription
        }
        await refresh()
    }
}
