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
    /// What to filter once the user has signed in.
    @Published private(set) var waitingForSignIn: Period?
    /// True while the assistant is looked for, so that a second click does not open a second session.
    @Published private(set) var isOpeningFilter = false
    /// Who suggests what to delete.
    @Published private(set) var assistant: Assistant
    let setup: AssistantSetup

    private let project: Project
    private let engine: Engine
    private var address: ServerAddress?
    /// The outcome the user has closed.
    private var dismissed: Job?

    private static let assistantKey = "assistant"

    init(project: Project) {
        let saved = UserDefaults.standard.string(forKey: Self.assistantKey).flatMap(Assistant.init)
        assistant = saved ?? .standard
        setup = AssistantSetup(saved ?? .standard)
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

    /// Tells at once where the photos go, because that differs.
    func choose(_ assistant: Assistant) async {
        guard assistant != self.assistant, setup.activity == nil, !isOpeningFilter else { return }
        self.assistant = assistant
        UserDefaults.standard.set(assistant.rawValue, forKey: Self.assistantKey)
        notice = "\(assistant.title) suggests what to delete from now on. Filter sends small versions of your photos to \(assistant.company)."
            + (assistant == .standard ? "" : " In our test it missed more than \(Assistant.standard.title).")
        await setup.use(assistant)
    }

    func filter(_ period: Period) async {
        guard !isOpeningFilter else { return }
        isOpeningFilter = true
        defer { isOpeningFilter = false }
        await attempt {
            let assistant = self.assistant
            let program = try await self.setup.readyProgram()
            self.waitingForSignIn = program == nil ? period : nil
            guard let program else { return }
            let isFirst = self.sections.allSatisfy { $0.year.marked == 0 }
            try FilterSession(project: self.project, period: period, assistant: assistant, program: program).open()
            self.notice = isFirst ? Self.firstFilter(assistant) : nil
        }
    }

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

    func review(_ period: Period) {
        guard let address else { return }
        NSWorkspace.shared.open(address.reviewURL(period))
    }

    func dismissJob() {
        dismissed = job
        job = nil
    }

    private static func firstFilter(_ assistant: Assistant) -> String {
        "\(assistant.title) is working in Terminal, and the progress shows here too. Leave Terminal open until it is done."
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
