import Foundation

public enum ReviewPage {
    /// The page when running without an app bundle, as `swift run` does.
    public static var developmentURL: URL? {
        Bundle.module.url(forResource: "review", withExtension: "html", subdirectory: "Web")
    }
}
