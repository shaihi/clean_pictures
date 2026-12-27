import CleanKit
import Foundation

/// `./clean <command> <year>`. Filter commands only touch files; scan and delete go through the
/// running app, because macOS gives the Photos permission to the app and not to Terminal.
struct CommandLineTool {
    static let usage = """
    Usage: ./clean <command> [year]
      status          where every year stands
      scan <year>     save previews and group similar shots (through the app)
      filter <year>   open Terminal with the Opus session that marks the year
      next <year>     show the next batch to judge
      mark <year> <json>   record the marks of that batch and show the next one
      delete <year>   delete the approved list (through the app; macOS asks first)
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
        if command == "status" { return try status() }
        guard arguments.count == (command == "mark" ? 3 : 2), let year = Int(arguments[1]), (1800...2200).contains(year)
        else { return Self.usage }
        let filter = FilterCommands(store: YearStore(dataDirectory: project.data, year: year),
                                    lessons: LessonStore(dataDirectory: project.data))
        switch command {
        case "next": return try filter.next()
        case "mark": return try filter.mark(Data(arguments[2].utf8)) + "\n\n" + filter.next()
        case "filter":
            guard try filter.isScanned() else { throw FilterError.notScanned(year) }
            try FilterSession(project: project, year: year).open()
            return "Opened Terminal for \(year)."
        case "scan", "delete":
            if let folder = project.trialFolder {
                let engine = Engine(library: FolderLibrary(folder: folder), dataDirectory: project.data)
                return try await command == "scan" ? engine.scan(year) : engine.delete(year)
            }
            return try await AppClient(project: project).send(command, year: year)
        default: return Self.usage
        }
    }

    private func status() throws -> String {
        let years = Engine.storedYears(in: project.data).sorted()
        guard !years.isEmpty else { return "No year has been scanned yet." }
        return try years.map { try YearStatus(store: YearStore(dataDirectory: project.data, year: $0)).line }
            .joined(separator: "\n")
    }

    private func fail(_ message: String) -> Int32 {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        return 1
    }
}
