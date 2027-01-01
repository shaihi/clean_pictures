import Foundation

/// Turns the event stream of a filter session into a few lines a person can follow.
public struct FilterProgress {
    /// The last thing known about how far the session is.
    private var latest: String?
    private var isDone = false
    private var hasEnded = false
    /// The last message of the session, which comes again as its result.
    private var said = ""
    /// Also tells what the session says and which pictures it opens.
    private let isDetailed: Bool

    public init(isDetailed: Bool = false) { self.isDetailed = isDetailed }

    private struct Event: Decodable {
        struct Message: Decodable { let content: Content }
        let type: String
        let message: Message?
        let result: String?
        let isError: Bool?
        enum CodingKeys: String, CodingKey { case type, message, result, isError = "is_error" }
    }

    /// Text, or a list of parts of which some contain text.
    private enum Content: Decodable {
        struct Input: Decodable {
            let file: String?
            enum CodingKeys: String, CodingKey { case file = "file_path" }
        }
        struct Part: Decodable { let text: String?; let content: Content?; let input: Input? }
        case text(String)
        case parts([Part])

        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let text = try? value.decode(String.self) { self = .text(text) } else { self = .parts(try value.decode([Part].self)) }
        }

        var all: String {
            switch self {
            case .text(let text): text
            case .parts(let parts): parts.map { $0.text ?? $0.content?.all ?? "" }.joined(separator: "\n")
            }
        }

        /// Names of the pictures that are being opened.
        var pictures: [String] {
            guard case .parts(let parts) = self else { return [] }
            return parts.compactMap(\.input?.file).filter { $0.hasSuffix(".jpg") }.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent }
        }
    }

    /// What to print for one line of the stream, or nil when it says nothing new.
    public mutating func line(for event: String) -> String? {
        news(of: event)?.withoutControlCharacters
    }

    private mutating func news(of event: String) -> String? {
        guard let event = try? JSONDecoder().decode(Event.self, from: Data(event.utf8)) else { return nil }
        switch event.type {
        case "user": return event.message.flatMap { news(in: $0.content.all) }
        case "assistant": return isDetailed ? event.message.flatMap { activity(in: $0.content) } : nil
        case "result":
            hasEnded = true
            let result = event.result ?? ""
            return ending(result.trimmingCharacters(in: .whitespacesAndNewlines) == said ? "" : result, failed: event.isError == true)
        default: return nil
        }
    }

    /// What to print when the stream is over, or nil when the session has said how it ended.
    public func lastLine() -> String? {
        hasEnded ? nil : ending("Claude ended unexpectedly. If there is an error, it is above.", failed: !isDone)
    }

    private mutating func news(in answer: String) -> String? {
        let outcome = answer.split(separator: "\n").map(String.init).first { $0.hasPrefix("Saved ") || $0.hasPrefix("Nothing was saved.") }
        let news = [isDetailed ? outcome : nil, progress(in: answer)].compactMap { $0 }
        return news.isEmpty ? nil : news.joined(separator: "\n")
    }

    private mutating func activity(in content: Content) -> String? {
        let opened = content.pictures.map { $0.hasPrefix("sheet-") ? "Looking at the next photos" : "Looking closer at \($0)" }
        let text = content.all.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { said = text }
        let lines = (text.isEmpty ? [] : [text]) + opened
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private mutating func progress(in answer: String) -> String? {
        let lines = answer.split(separator: "\n").map(String.init)
        if lines.contains(where: { $0.hasPrefix("DONE. ") }) { isDone = true }
        guard let line = lines.first(where: { $0.hasPrefix("DONE. ") || $0.firstMatch(of: #/: \d+ of \d+ marked, /#) != nil }),
              line != latest else { return nil }
        latest = line
        return line
    }

    private func ending(_ text: String, failed: Bool) -> String { Self.ending(text, isFinished: isDone && !failed) }

    static func ending(_ text: String, isFinished: Bool) -> String {
        let text = text.isEmpty ? "" : "\n\(text.withoutControlCharacters)\n"
        if isFinished { return "\(text)\nFinished. In Clean Pictures, press Review." }
        return "\(text)\nStopped before the end. What was marked is saved: press Resume in Clean Pictures to continue."
    }
}
