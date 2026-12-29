import Foundation

/// The pages that open in the browser.
public enum WebPage: String, Sendable, CaseIterable {
    case review, check

    /// The page when running without an app bundle, as `swift run` does.
    public var developmentURL: URL? {
        Bundle.module.url(forResource: rawValue, withExtension: "html", subdirectory: "Web")
    }
}
