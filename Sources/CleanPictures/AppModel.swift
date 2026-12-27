import AppKit
import CleanKit

/// State of the window. Refreshes regularly because marking happens in another process.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var years: [YearStatus] = []
    @Published private(set) var job: Job?
    @Published var problem: String?

    private let project: Project
    private let engine: Engine
    private var address: ServerAddress?

    init(project: Project) {
        self.project = project
        engine = Engine(library: project.library, dataDirectory: project.data)
    }

    var isBusy: Bool { job?.running == true }

    func start() async {
        await attempt { self.address = try await LocalServer(engine: self.engine, page: self.project.reviewPage()).start() }
        await attempt { try await self.engine.refreshCounts() }
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(for: .seconds(1))
        }
    }

    func reloadLibrary() async { await attempt { try await self.engine.refreshCounts() } }

    func scan(_ year: Int) async { await attempt { _ = try await self.engine.scan(year) } }

    func delete(_ year: Int) async { await attempt { _ = try await self.engine.delete(year) } }

    func filter(_ year: Int) async { await attempt { try FilterSession(project: self.project, year: year).open() } }

    func review(_ year: Int) {
        guard let address else { return }
        NSWorkspace.shared.open(address.reviewURL(year: year))
    }

    private func refresh() async {
        job = await engine.job
        if let current = try? await engine.overview(), current != years { years = current }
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
