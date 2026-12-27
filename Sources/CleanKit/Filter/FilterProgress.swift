import Foundation

/// Turns the event stream of a filter session into a few lines a person can follow.
public struct FilterProgress {
    /// The last thing known about how far the session is.
    private var latest: String?
    private var isDone = false
    private var hasEnded = false

    public init() {}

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
        struct Part: Decodable { let text: String?; let content: Content? }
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
    }

    /// What to print for one line of the stream, or nil when it says nothing new.
    public mutating func line(for event: String) -> String? {
        guard let event = try? JSONDecoder().decode(Event.self, from: Data(event.utf8)) else { return nil }
        switch event.type {
        case "user": return event.message.flatMap { progress(in: $0.content.all) }
        case "result":
            hasEnded = true
            return ending(event.result ?? "", failed: event.isError == true)
        default: return nil
        }
    }

    /// What to print when the stream is over, or nil when the session has said how it ended.
    public func lastLine() -> String? {
        hasEnded ? nil : ending("Claude ended unexpectedly. If there is an error, it is above.", failed: !isDone)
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
        if isFinished { return "\n\(text)\n\nFinished. Go back to Clean Pictures and press Review. You can close this window." }
        return "\n\(text)\n\nStopped before the end. What was marked is saved: press Resume in Clean Pictures to continue."
    }
}
