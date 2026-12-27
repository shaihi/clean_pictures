import Foundation

/// Marks a period with an assistant that only answers questions: this shows it every batch and records the answer.
/// (A Claude session does both itself, with the `next` and `mark` commands.)
public struct BatchFilter: Sendable {
    typealias Ask = @Sendable (Question) async throws -> String

    private static let attempts = 3

    private let commands: FilterCommands
    private let pause: TimeInterval
    private let ask: Ask
    private let report: @Sendable (String) -> Void

    public init(program: AssistantProgram, store: YearStore, lessons: LessonStore, report: @escaping @Sendable (String) -> Void) {
        self.init(commands: FilterCommands(store: store, lessons: lessons), report: report) { try await program.answer(to: $0) }
    }

    /// `pause` is the number of seconds before asking again after a failure.
    init(commands: FilterCommands, pause: TimeInterval = 5, report: @escaping @Sendable (String) -> Void, ask: @escaping Ask) {
        self.commands = commands
        self.pause = pause
        self.report = report
        self.ask = ask
    }

    /// Returns what to tell the user at the end. What was marked before a failure stays saved.
    public func run() async -> (text: String, isFinished: Bool) {
        do {
            let summary = try await markEverything()
            report(summary)
            return (FilterProgress.ending("Everything is marked.", isFinished: true), true)
        } catch {
            let reason = error is CancellationError ? "Stopped." : (error as? FilterError)?.description ?? error.localizedDescription
            return (FilterProgress.ending(reason, isFinished: false), false)
        }
    }

    private func markEverything() async throws -> String {
        let store = commands.store
        guard try commands.isScanned() else { throw FilterError.notScanned(store.period) }
        guard let lock = try store.filterLock() else { throw FilterError.alreadyFiltering(store.period) }
        defer { withExtendedLifetime(lock) {} }
        var previous: [Int] = []
        while true {
            try Task.checkCancellation()
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("clean-batch-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: folder) }
            switch try commands.step(drawingIn: folder) {
            case .done(let summary): return summary
            case .batch(let batch):
                let ids = batch.items.map(\.id)
                // Another session can take over items while this one waits, but the same batch again means no progress.
                guard ids != previous else { throw FilterError.noProgress }
                previous = ids
                report(batch.progress)
                try await mark(batch, in: folder)
            }
        }
    }

    private func mark(_ batch: Batch, in folder: URL) async throws {
        let question = try question(about: batch, in: folder)
        var correction = ""
        for attempt in 1...Self.attempts {
            do {
                let answer = try await ask(Question(folder: folder, pictures: question.pictures, text: question.text + correction))
                guard let json = Self.json(in: answer) else {
                    guard attempt < Self.attempts else { throw FilterError.noMarks(Self.excerpt(of: answer)) }
                    correction = Self.correction(answer, problem: "There is no JSON in it.")
                    continue
                }
                guard let problem = try record(json, of: batch) else { return }
                guard attempt < Self.attempts else { throw FilterError.unusableAnswer(problem) }
                correction = Self.correction(answer, problem: problem)
            } catch let error as AssistantError {
                guard attempt < Self.attempts, case .noAnswer = error else { throw error }
                try await Task.sleep(for: .seconds(pause))
            }
        }
    }

    private static func correction(_ answer: String, problem: String) -> String {
        "\n\nYour last answer was not accepted, and nothing of it was saved:\n\(answer)\n\nProblem: \(problem)\n"
            + "Answer again with the JSON for the whole batch."
    }

    private static func json(in answer: String) -> Data? {
        guard let start = answer.firstIndex(of: "{"), let end = answer.lastIndex(of: "}"), start < end else { return nil }
        return Data(answer[start...end].utf8)
    }

    /// On one line, short enough for Terminal and without characters that could control it.
    private static func excerpt(of answer: String) -> String {
        let line = answer.components(separatedBy: .whitespacesAndNewlines.union(.controlCharacters)).filter { !$0.isEmpty }.joined(separator: " ")
        return line.count > 300 ? line.prefix(300) + "…" : line
    }

    /// Saves the marks, or tells what is wrong with them.
    private func record(_ json: Data, of batch: Batch) throws -> String? {
        do {
            _ = try commands.mark(json, of: batch.items.map(\.id))
            return nil
        } catch let error as SubmissionError {
            return error.description
        } catch let error as DecodingError {
            return "The JSON is not valid: \(error)"
        }
    }

    /// Puts the pictures of the batch together in the folder, which is all that the assistant may read.
    private func question(about batch: Batch, in folder: URL) throws -> Question {
        let files = FileManager.default, store = commands.store
        try files.moveItem(at: batch.sheet, to: folder.appendingPathComponent("sheet.jpg"))
        for item in batch.items where item.kind == .photo && files.fileExists(atPath: store.preview(item.id).path) {
            try files.copyItem(at: store.preview(item.id), to: folder.appendingPathComponent("\(item.id).jpg"))
        }
        let videos = VideoInstructions.videos(in: batch.items)
        for video in videos {
            try files.copyItem(at: VideoInstructions.picture(of: video, store: store),
                               to: folder.appendingPathComponent(Self.name(of: video)))
        }
        let text = batch.text(
            sheet: "sheet.jpg, attached", largerViews: "<id>.jpg in the current folder", video: { Self.name(of: $0) + ", attached" },
            ending: "Answer with the JSON only, without any other text. Use no tools except to look at pictures in the current folder.")
        return Question(folder: folder, pictures: ["sheet.jpg"] + videos.map(Self.name), text: text)
    }

    private static func name(of video: Item) -> String { "video-\(video.id).jpg" }
}
