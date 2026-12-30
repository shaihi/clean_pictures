import AppKit
import CleanKit

/// One year with its months.
struct YearSection: Identifiable, Equatable {
    let year: PeriodStatus
    let months: [PeriodStatus]
    var id: Period { year.period }
}

/// A filter that runs in the app, with what it has said so far.
struct FilterRun: Equatable {
    struct Line: Identifiable, Equatable { let id: Int; let text: String }
    static let longest = 500

    enum Step: Equatable {
        /// This Mac looks for private photos.
        case looking(done: Int, total: Int)
        /// The user decides on the check page what may be sent.
        case checking
        case marking
    }

    let period: Period
    let assistant: Assistant
    var step = Step.marking
    var lines: [Line] = []
    var isRunning = true
    var isStopping = false

    func adding(_ text: String) -> FilterRun {
        var run = self
        run.lines = (lines + [Line(id: (lines.last?.id ?? 0) + 1, text: text)]).suffix(Self.longest)
        return run
    }

    /// A year and its months share their items.
    func overlaps(_ other: Period) -> Bool {
        period.year == other.year && (period.month == nil || other.month == nil || period.month == other.month)
    }
}

/// State of the window. Refreshes regularly because marking happens in another process.
@MainActor
final class AppModel: ObservableObject {
    struct Problem: Equatable {
        let text: String
        /// Where it happened, for a report.
        let step: ProblemReport.Step?
    }

    /// Newest year first; the months of a year in calendar order.
    @Published private(set) var sections: [YearSection] = []
    @Published private(set) var job: Job?
    @Published private(set) var isLoading = true
    @Published var problem: Problem?
    /// Something to know that is not a problem.
    @Published var notice: String?
    /// What to filter once the user has signed in.
    @Published private(set) var waitingForSignIn: Period?
    /// True while the assistant is looked for, so that a second click does not open a second session.
    @Published private(set) var isOpeningFilter = false
    @Published private(set) var filterRun: FilterRun?
    /// Who suggests what to delete.
    @Published private(set) var assistant: Assistant
    /// Which special items may be suggested for deletion.
    @Published private(set) var candidates = Candidates.standard
    let setup: AssistantSetup
    let updates: Updates
    /// Opens the main window again when it was closed. Only a view can do that.
    var showMainWindow: () -> Void = {}

    private let project: Project
    private let engine: Engine
    private var address: ServerAddress?
    private var isStarted = false
    private var filterTask: Task<Void, Never>?
    private lazy var pages = PageWindows(onFinish: { [weak self] in self?.finish($0) },
                                         onProblem: { [weak self] in self?.problem = Problem(text: $0, step: nil) })
    /// The outcome the user has closed.
    private var dismissed: Job?

    private static let assistantKey = "assistant"

    init(project: Project) {
        let saved = UserDefaults.standard.string(forKey: Self.assistantKey).flatMap(Assistant.init)
        assistant = saved ?? .standard
        setup = AssistantSetup(saved ?? .standard)
        self.project = project
        updates = Updates(canInstall: project.isInstalled)
        engine = Engine(library: project.library, dataDirectory: project.data)
        updates.isWorking = { [weak self] in self?.work != nil }
    }

    var isBusy: Bool { job?.running == true }
    /// What quitting would interrupt.
    var work: String? {
        if let run = filterRun, run.isRunning { return "filtering \(run.period.title)" }
        guard let job, job.running else { return nil }
        return "\(job.kind == .scan ? "scanning" : "deleting from") \(job.period.title)"
    }
    var isFiltering: Bool { filterRun?.isRunning == true }
    /// One filter at a time, so that a second click never starts a second one.
    var canFilter: Bool { !isOpeningFilter && !isFiltering }

    func isScanning(_ period: Period) -> Bool {
        guard let job, job.running, job.kind == .scan, job.period.year == period.year else { return false }
        return job.period.month == nil || job.period == period
    }

    func isFiltering(_ period: Period) -> Bool { isFiltering && filterRun?.overlaps(period) == true }

    var isMarking: Bool { isFiltering && filterRun?.step == .marking }

    /// The page of hidden photos is open for this period, or for a year or month it belongs to.
    func isWaitingForCheck(_ period: Period) -> Bool { isFiltering(period) && filterRun?.step == .checking }

    /// Back to the page as the user left it.
    func openCheck() { if let filterRun { open(.check, filterRun.period, isFresh: false) } }

    /// Work that runs now, for the row or tile it belongs to.
    struct Activity: Equatable {
        let text: String
        let share: Double?

        init(_ word: String, _ done: Int = 0, of total: Int = 0) {
            text = total > 0 ? "\(done.formatted()) of \(total.formatted())" : word
            share = total > 0 ? Double(min(done, total)) / Double(total) : nil
        }
    }

    func activity(of status: PeriodStatus) -> Activity? {
        if let job, job.running, job.period == status.period {
            return job.kind == .scan ? Activity("Scanning…", job.done, of: job.total) : Activity("Confirm in macOS")
        }
        if isScanning(status.period) { return Activity("Scanning…") }
        guard isFiltering(status.period), let run = filterRun else { return nil }
        switch run.step {
        case .looking(let done, let total): return Activity("Looking…", done, of: total)
        case .checking: return nil
        case .marking: return Activity("Filtering…", status.marked, of: status.toMark)
        }
    }

    /// Nothing is left to do, and nothing runs.
    func isDone(_ status: PeriodStatus) -> Bool { status.stage == .done && activity(of: status) == nil }

    /// The years that wait for the user first, then those not started.
    var openYears: [YearSection] {
        let open = sections.filter { !isDone($0.year) }
        func isActive(_ year: PeriodStatus) -> Bool { year.isStarted || activity(of: year) != nil }
        return open.filter { isActive($0.year) } + open.filter { !isActive($0.year) }
    }

    var doneYears: [YearSection] { sections.filter { isDone($0.year) } }

    func status(of period: Period) -> PeriodStatus? {
        sections.flatMap { [$0.year] + $0.months }.first { $0.period == period }
    }

    /// Follows the work for as long as the app runs, also while the window is closed.
    func start() {
        guard !isStarted else { return }
        isStarted = true
        updates.start()
        Task { await follow() }
    }

    func allow(_ candidates: Candidates) async {
        guard work == nil else { return }
        await attempt {
            try await self.engine.allow(candidates)
            self.candidates = candidates
        }
    }

    private func follow() async {
        await attempt { self.candidates = try await self.engine.candidates() }
        await attempt { self.address = try await LocalServer(engine: self.engine, pages: self.project.pages()).start() }
        await reloadLibrary()
        isLoading = false
        while true {
            await refresh()
            try? await Task.sleep(for: .seconds(1))
        }
    }

    func reloadLibrary() async { await attempt { try await self.engine.refreshCounts() } }

    func scan(_ period: Period) async { await attempt(.scan) { _ = try await self.engine.scan(period) } }

    func delete(_ period: Period) async { await attempt(.delete) { _ = try await self.engine.delete(period) } }

    /// Tells at once where the photos go, because that differs.
    func choose(_ assistant: Assistant) async {
        guard assistant != self.assistant, setup.activity == nil, canFilter else { return }
        self.assistant = assistant
        UserDefaults.standard.set(assistant.rawValue, forKey: Self.assistantKey)
        notice = "Filter now sends small versions of your photos to \(assistant.company)."
            + (assistant == .standard ? "" : " It missed more than \(Assistant.standard.title) in our test.")
        await setup.use(assistant)
    }

    func filter(_ period: Period) async {
        guard canFilter else { return }
        isOpeningFilter = true
        defer { isOpeningFilter = false }
        await attempt(.filter) {
            let assistant = self.assistant
            let program = try await self.setup.readyProgram()
            self.waitingForSignIn = program == nil ? period : nil
            guard let program else { return }
            guard try !self.engine.store(period).isBeingFiltered() else { throw FilterError.alreadyFiltering(period) }
            self.start(FilterSession(project: self.project, period: period, assistant: assistant, program: program))
        }
    }

    private func start(_ session: FilterSession) {
        filterRun = FilterRun(period: session.period, assistant: session.assistant)
        filterTask = Task {
            do {
                try await checkPrivatePhotos(of: session.period)
                filterRun?.step = .marking
                try await session.run { line in
                    // The counts above the lines should not be behind what a line says.
                    await self.refresh()
                    await self.show(line)
                }
            } catch is CancellationError {
                let isMarking = filterRun?.step == .marking
                show(isMarking ? "Stopped. What was marked is saved: press Resume to continue."
                     : "Stopped before anything more was sent. Press Review hidden to continue.")
            } catch {
                show((error as? FilterError)?.description ?? error.localizedDescription)
            }
            filterRun?.isRunning = false
            await refresh()
        }
    }

    /// Nothing is sent before this Mac has looked for private photos and the user has continued on the check page.
    private func checkPrivatePhotos(of period: Period) async throws {
        let check = PrivacyCheck(store: engine.store(period))
        guard try !check.isDone() else { return }
        filterRun?.step = .looking(done: 0, total: 0)
        if !PrivatePicture.usesModel {
            show("Apple Intelligence is off, so more is missed. Check the page carefully.")
        }
        let finder = PrivatePhotoFinder(check: check)
        try await finder.run { done, total in await self.showLooking(done, total) }
        filterRun?.step = .checking
        open(.check, period)
        try await check.waitForUser(using: finder)
        // Hidden photos no longer count as waiting for the filter.
        await refresh()
    }

    /// From the menu, in any stage. Only the stage itself goes on with the filter.
    func reviewHidden(_ status: PeriodStatus) async {
        if isWaitingForCheck(status.period) { return openCheck() }
        if status.stage == .check { return await filter(status.period) }
        await attempt(.reviewHidden) {
            // Favorites that were never looked at can be left.
            try await PrivatePhotoFinder(check: PrivacyCheck(store: self.engine.store(status.period))).run { _, _ in }
            self.open(.check, status.period)
        }
    }

    private func showLooking(_ done: Int, _ total: Int) { filterRun?.step = .looking(done: done, total: total) }

    private func show(_ line: String) { filterRun = filterRun?.adding(line) }

    func stopFilter() {
        guard isFiltering else { return }
        filterRun?.isStopping = true
        filterTask?.cancel()
    }

    /// Before quitting: the filter would go on without the app. Does not wait forever.
    func endFilter() async {
        stopFilter()
        let limit = Date.now.addingTimeInterval(50)
        while isFiltering, Date.now < limit { try? await Task.sleep(for: .milliseconds(100)) }
    }

    func dismissFilter() { if !isFiltering { filterRun = nil } }

    /// Continues with what the user wanted to filter.
    func signIn() async {
        guard let period = waitingForSignIn, await setup.signIn(), waitingForSignIn == period else { return }
        await filter(period)
    }

    func cancelSignIn() {
        waitingForSignIn = nil
        setup.cancel()
        setup.forgetProblem()
    }

    func open(_ page: WebPage, _ period: Period, isFresh: Bool = true) {
        guard let address else { return }
        pages.show(.init(kind: page, period: period), at: address.url(of: page, period), isFresh: isFresh)
    }

    /// The user has sent the photos, or approved a review with nothing left in it.
    private func finish(_ page: PageWindows.Page) {
        // First, because closing the last window can quit the app.
        showMainWindow()
        pages.close(page)
        Task {
            await refresh()
            guard page.kind == .review else { return }
            notice = (status(of: page.period)?.approved ?? 0) > 0
                ? "The list of \(page.period.title) is saved. Nothing is deleted until you press Delete."
                : "The review of \(page.period.title) is saved. There is nothing to delete."
        }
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

    private func attempt(_ step: ProblemReport.Step? = nil, _ work: @escaping () async throws -> Void) async {
        do {
            problem = nil
            try await work()
        } catch {
            problem = Problem(text: (error as? FilterError)?.description ?? error.localizedDescription, step: step)
        }
        await refresh()
    }
}
