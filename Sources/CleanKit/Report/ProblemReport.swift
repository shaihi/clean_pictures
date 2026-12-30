import Foundation

/// A problem to report on GitHub: opens the form there with what the app knows. The user adds the rest and sends it.
///
/// Everyone can read a report, and GitHub gets the address as soon as it opens. So it has only the app's own messages,
/// never what an assistant said, because that can describe photos.
public struct ProblemReport: Sendable {
    /// The choices in the form, .github/ISSUE_TEMPLATE/bug.yml.
    public enum Step: String, CaseIterable, Sendable {
        case install = "Install", scan = "Scan", reviewHidden = "Review hidden", filter = "Filter", review = "Review",
             delete = "Delete", update = "Update", other = "Other"
    }

    private static let form = "https://github.com/shaihi/clean_pictures/issues/new?template=bug.yml"
    private static let longest = 800

    public let address: URL

    /// - Parameter step: nil lets the user choose.
    public init(step: Step?, message: String?, versions: String, model: String, home: String = NSHomeDirectory()) {
        let fields = [("step", step?.rawValue), ("message", message.map { Self.cleaned($0, home: home) }), ("versions", versions), ("model", model)]
        address = URL(string: fields.reduce(Self.form) { address, field in
            field.1.map { "\(address)&\(field.0)=\(Self.encoded($0))" } ?? address
        })!
    }

    /// The app, macOS and the kind of Mac.
    public static func versions(app: AppVersion?) -> String {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        #if arch(arm64)
        let mac = "Apple silicon"
        #else
        let mac = "Intel"
        #endif
        return "Clean Pictures \(app?.description ?? "from source"), macOS \(system.majorVersion).\(system.minorVersion).\(system.patchVersion), \(mac)"
    }

    /// The pattern starts only at the start of a word: otherwise a very long word takes many seconds.
    private static func cleaned(_ message: String, home: String) -> String {
        let text = message.replacingOccurrences(of: home, with: "~")
            .replacingOccurrences(of: #"(?<![\w.+-])[\w.+-]++@[\w-]+(\.[\w-]+)+"#, with: "(email)", options: .regularExpression)
        return text.count > longest ? text.prefix(longest) + "…" : text
    }

    private static func encoded(_ text: String) -> String {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: plain) ?? ""
    }
}
