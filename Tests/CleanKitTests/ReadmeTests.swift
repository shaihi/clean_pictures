import XCTest

final class ReadmeTests: XCTestCase {
    /// The badge has a fixed number, because shields.io cannot read the releases of a private repo.
    func testReleaseBadgeShowsTheCurrentVersion() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let version = try String(contentsOf: root.appending(path: "VERSION"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let readme = try String(contentsOf: root.appending(path: "README.md"), encoding: .utf8)
        XCTAssertTrue(readme.contains("img.shields.io/badge/release-v\(version)-"), "Set the release badge in README.md to \(version)")
    }
}
