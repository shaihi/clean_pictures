import CleanKit
import XCTest

final class TermsTests: XCTestCase {
    private func file(_ name: String) throws -> String {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appending(path: name), encoding: .utf8)
    }

    func testReadsHeadingsAndParagraphs() {
        let terms = Terms(markdown: "# Title\n\nSee the [license](LICENSE).\n\n## Risk\n\nYours.\n")
        XCTAssertEqual(terms.blocks.map(\.text), ["See the license.", "Risk", "Yours."])
        XCTAssertEqual(terms.blocks.map(\.isHeading), [false, true, false])
    }

    /// The app asks again only when the version in the code changes.
    func testFileHasTheVersionThatTheAppAsksFor() throws {
        XCTAssertTrue(try file("TERMS.md").contains("\nVersion \(Terms.version), "))
    }

    func testAppBringsTheTermsAndTheReadmeLinksToThem() throws {
        XCTAssertTrue(try file("build-app.sh").contains(" TERMS.md "))
        XCTAssertTrue(try file("README.md").contains("(TERMS.md)"))
    }
}
