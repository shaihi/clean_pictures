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
    /// Something to know that is not a problem.
    @Published var notice: String?
    /// What to filter once the user has signed in to Claude.
    @Published private(set) var waitingForSignIn: Period?
    /// True while Claude is looked for, so that a second click does not open a second session.
    @Published private(set) var isOpeningFilter = false
    let claude = ClaudeSetup()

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
        guard !isOpeningFilter else { return }
        isOpeningFilter = true
        defer { isOpeningFilter = false }
        await attempt {
            let program = try await self.claude.program()
            self.waitingForSignIn = program == nil ? period : nil
            guard let program else { return }
            let isFirst = self.sections.allSatisfy { $0.year.marked == 0 }
            try FilterSession(project: self.project, period: period, program: program).open()
            self.notice = isFirst ? Self.firstFilter : nil
        }
    }

    /// Continues with what the user wanted to filter.
    func signIn() async {
        guard let period = waitingForSignIn, await claude.signIn(), waitingForSignIn == period else { return }
        await filter(period)
    }

    func cancelSignIn() {
        waitingForSignIn = nil
        claude.cancel()
        claude.forgetProblem()
    }

    func review(_ period: Period) {
        guard let address else { return }
        NSWorkspace.shared.open(address.reviewURL(period))
    }

    func dismissJob() {
        dismissed = job
        job = nil
    }

    private static let firstFilter = """
        Claude Code has opened in Terminal. The first time, it asks whether you trust the folder of this app: \
        press the down arrow to choose Yes, then Return. Leave Terminal open until it is done.
        """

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
