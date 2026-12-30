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
      filter <period> [assistant]   open Terminal with the session that marks the period
                        (assistant: claude, codex or gemini; claude when left out)
      judge <period> <assistant>   what a filter runs for codex and gemini
      next <period>     show the next batch to judge
      mark <period> <json>   record the marks of that batch and show the next one
      delete <period>   delete the approved list (through the app; macOS asks first)
      version           the version of the app
      update            install the newest version (quit the app first)
    """

    let project: Project

    /// Runs the command and returns the exit code.
    func run(_ arguments: [String]) async -> Int32 {
        do {
            setvbuf(stdout, nil, _IOLBF, 0) // Shows the progress at once, also when it is piped.
            if arguments.first == "judge" { return try await judge(arguments) }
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
        if command == "progress" { return progress(arguments) }
        if command == "hold" { return try hold(arguments) }
        if command == "looks-private" { return try await looksPrivate(arguments.dropFirst()) }
        if command == "version" { return Updates.version?.description ?? "Not built as an app." }
        if command == "update" { return try await update() }
        if command == "status", arguments.count == 1 { return try status() }
        let counts = ["mark": 3...3, "filter": 2...3][command] ?? 2...2
        guard counts.contains(arguments.count), let period = Period(arguments[1]) else { return Self.usage }
        let filter = FilterCommands(store: YearStore(dataDirectory: project.data, period: period),
                                    lessons: LessonStore(dataDirectory: project.data))
        switch command {
        case "status": return try months(of: period)
        case "next": return try filter.next()
        case "mark": return try filter.mark(Data(arguments[2].utf8)) + "\n\n" + filter.next()
        case "filter":
            guard try filter.isScanned() else { throw FilterError.notScanned(period) }
            guard let assistant = arguments.count == 3 ? Assistant(rawValue: arguments[2]) : .standard else { return Self.usage }
            let program = try await readyProgram(of: assistant)
            try FilterSession(project: project, period: period, assistant: assistant, program: program).open()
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

    private func update() async throws -> String {
        guard let version = Updates.version else { return "Not built as an app." }
        let updater = Updater(current: version)
        guard let release = try await updater.newer() else { return "Clean Pictures \(version) is the newest version." }
        guard project.isInstalled else { return "\(release.tag) is available. This copy is built from source: update that and build again." }
        try await updater.install(release, over: Bundle.main.bundleURL)
        return "Updated from \(version) to \(release.tag)."
    }

    /// Tells what the search for private photos thinks of pictures, for measuring it.
    private func looksPrivate(_ pictures: ArraySlice<String>) async throws -> String {
        for picture in pictures { print("\(try await PrivatePicture.look(at: [URL(fileURLWithPath: picture)]).rawValue) \(picture)") }
        return PrivatePicture.usesModel ? "With the model of macOS." : "With labels only."
    }

    private func readyProgram(of assistant: Assistant) async throws -> URL {
        guard let program = await AssistantProgram(assistant).find() else { throw AssistantError.missing(assistant) }
        guard await AssistantProgram(assistant).status() == .ready else { throw AssistantError.notSignedIn(assistant) }
        return program
    }

    /// Marks the period here, with an assistant that does not run the commands itself. Returns the exit code.
    private func judge(_ arguments: [String]) async throws -> Int32 {
        guard arguments.count == 3, let period = Period(arguments[1]),
              let assistant = Assistant(rawValue: arguments[2]), assistant != .claude
        else { return fail(Self.usage) }
        _ = try await readyProgram(of: assistant)
        let filter = BatchFilter(program: AssistantProgram(assistant),
                                 store: YearStore(dataDirectory: project.data, period: period),
                                 lessons: LessonStore(dataDirectory: project.data)) { print($0) }
        let work = Task { await filter.run() }
        // Closing the window must end the program of the assistant too.
        let signals = [SIGINT, SIGHUP, SIGTERM].map { number in
            signal(number) { _ in } // Not ignored, because the program would inherit that.
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
            source.setEventHandler { work.cancel() }
            source.resume()
            return source
        }
        defer { signals.forEach { $0.cancel() } }
        let end = await work.value
        print(end.text)
        return end.isFinished ? 0 : 1
    }

    /// Becomes the given program, which keeps other filters away from the period until it ends: the lock stays
    /// with the process and whatever it starts.
    private func hold(_ arguments: [String]) throws -> String {
        guard arguments.count > 2, let period = Period(arguments[1]) else { return Self.usage }
        guard let lock = try YearStore(dataDirectory: project.data, period: period).filterLock()
        else { throw FilterError.alreadyFiltering(period) }
        guard fcntl(lock.fileDescriptor, F_SETFD, 0) == 0 else { throw CocoaError(.fileLocking) }
        // This thread keeps signals away, and the program would inherit that and could not be stopped politely.
        var none = sigset_t()
        sigemptyset(&none)
        pthread_sigmask(SIG_SETMASK, &none, nil)
        var words = arguments.dropFirst(2).map { strdup($0) } + [nil]
        execv(arguments[2], &words)
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .ENOENT)
    }

    /// Follows a filter session that is piped in.
    private func progress(_ arguments: [String]) -> String {
        var progress = FilterProgress(isDetailed: arguments.last == "detailed")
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
