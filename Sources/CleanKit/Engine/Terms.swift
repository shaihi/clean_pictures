import Foundation

/// The terms of use in `TERMS.md`, which the user agrees to before the app does anything.
public struct Terms: Sendable {
    /// Raise it together with the version in `TERMS.md` when the meaning changes. The app then asks again.
    public static let version = 1
    /// Where the app saves the version that the user agreed to.
    public static let agreedKey = "agreedTerms"

    public struct Block: Identifiable, Equatable, Sendable {
        public let id: Int
        public let text: String
        public let isHeading: Bool
    }

    public let blocks: [Block]

    /// Reads headings and paragraphs, all that the file has. The title is left out, because the window shows it.
    public init(markdown: String) {
        blocks = markdown.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("# ") }
            .enumerated()
            .map { index, text in
                let isHeading = text.hasPrefix("## ")
                return Block(id: index, text: isHeading ? String(text.dropFirst(3)) : Self.withoutLinks(text), isHeading: isHeading)
            }
    }

    /// Links to files of the project lead nowhere in the app.
    private static func withoutLinks(_ text: String) -> String {
        text.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
    }
}
