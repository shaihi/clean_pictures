import CleanKit
import Foundation

/// `./clean <command> <period>`. Filter commands only touch files; scan and delete go through the
/// running app, because macOS gives the Photos permission to the app and not to Terminal.
struct CommandLineTool {
    static let usage = """
    Usage: ./clean <command> [period]
    A period is a year (2021) or a month (2021-03).
      status            where every year stands
      status <year>     where every month of it stands
      scan <period>     save previews and group similar shots (through the app)
      filter <period>   open Terminal with the Opus session that marks the period
      next <period>     show the next batch to judge
      mark <period> <json>   record the marks of that batch and show the next one
      delete <period>   delete the approved list (through the app; macOS asks first)
    """

    let project: Project

    /// Runs the command and returns the exit code.
    func run(_ arguments: [String]) async -> Int32 {
        do {
            print(try await output(arguments))
            return 0
        } catch let problem as SubmissionError {
            return fail("Nothing was saved. Fix this and send the whole batch again:\n" + problem.problems.joined(separator: "\n"))
        } catch let error as DecodingError {
            return fail("Nothing was saved. The JSON is not valid: \(error)")
        } catch {
            return fail((error as? FilterError)?.description ?? error.localizedDescription)
        }
    }

    private func output(_ arguments: [String]) async throws -> String {
        guard let command = arguments.first else { return Self.usage }
        if command == "progress" { return progress() }
        if command == "status", arguments.count == 1 { return try status() }
        guard arguments.count == (command == "mark" ? 3 : 2), let period = Period(arguments[1])
        else { return Self.usage }
        let filter = FilterCommands(store: YearStore(dataDirectory: project.data, period: period),
                                    lessons: LessonStore(dataDirectory: project.data))
        switch command {
        case "status": return try months(of: period)
        case "next": return try filter.next()
        case "mark": return try filter.mark(Data(arguments[2].utf8)) + "\n\n" + filter.next()
        case "filter":
            guard try filter.isScanned() else { throw FilterError.notScanned(period) }
            guard let program = await ClaudeCode().find() else { throw ClaudeError.missing }
            guard await ClaudeCode().status() == .ready else { throw ClaudeError.notSignedIn }
            try FilterSession(project: project, period: period, program: program).open()
            return "Opened Terminal for \(period.title)."
        case "scan", "delete":
            if let folder = project.trialFolder {
                let engine = Engine(library: FolderLibrary(folder: folder), dataDirectory: project.data)
                return try await command == "scan" ? engine.scan(period) : engine.delete(period)
            }
            return try await AppClient(project: project).send(command, period: period)
        default: return Self.usage
        }
    }

    /// Follows a filter session that is piped in.
    private func progress() -> String {
        var progress = FilterProgress()
        while let event = readLine() {
            if let line = progress.line(for: event) { print(line) }
        }
        return progress.lastLine() ?? ""
    }

    private func status() throws -> String {
        let years = Engine.storedYears(in: project.data).sorted()
        guard !years.isEmpty else { return "No year has been scanned yet." }
        return try years.compactMap { try statuses(of: Period(year: $0)).first?.line }.joined(separator: "\n")
    }

    private func months(of period: Period) throws -> String {
        let all = try statuses(of: period).filter { period.month == nil || $0.period == period }
        return all.isEmpty ? "Nothing of \(period.title) has been scanned yet." : all.map(\.line).joined(separator: "\n")
    }

    private func statuses(of period: Period) throws -> [PeriodStatus] {
        try PeriodStatus.all(YearStore(dataDirectory: project.data, period: period))
    }

    private func fail(_ message: String) -> Int32 {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        return 1
    }
}
