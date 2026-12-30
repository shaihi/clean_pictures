@testable import CleanKit
import XCTest

final class ProblemReportTests: XCTestCase {
    private func report(step: ProblemReport.Step? = nil, message: String? = nil) -> ProblemReport {
        ProblemReport(step: step, message: message, versions: "Clean Pictures 1.0.0, macOS 15.6.0, Apple silicon", model: "Claude Opus", home: "/Users/me")
    }

    private func fields(_ report: ProblemReport) throws -> [String: String] {
        let items = try XCTUnwrap(URLComponents(url: report.address, resolvingAgainstBaseURL: false)?.queryItems)
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    func testOpensTheFormWithWhatTheAppKnows() throws {
        let report = report(step: .scan, message: "Only 2 GB free.\nStopped.")
        XCTAssertTrue(report.address.absoluteString.hasPrefix("https://github.com/shaihi/clean_pictures/issues/new?template=bug.yml&"))
        XCTAssertEqual(try fields(report), ["template": "bug.yml", "step": "Scan", "message": "Only 2 GB free.\nStopped.",
                                            "versions": "Clean Pictures 1.0.0, macOS 15.6.0, Apple silicon", "model": "Claude Opus"])
    }

    func testLeavesOutWhatIsNotKnown() throws {
        XCTAssertEqual(Set(try fields(report()).keys), ["template", "versions", "model"])
    }

    /// A server reads a plus as a space, and an & would start another field.
    func testKeepsSpecialCharacters() throws {
        let address = report(message: "1+1 & more=#2").address.absoluteString
        XCTAssertTrue(address.contains("1%2B1%20%26%20more%3D%232"), address)
    }

    func testRemovesTheHomeFolderAndEmailAddresses() throws {
        let message = try fields(report(message: "/Users/me/Library/x is missing for jo.do+a@mail.example.com."))["message"]
        XCTAssertEqual(message, "~/Library/x is missing for (email).")
    }

    /// GitHub refuses very long addresses.
    func testShortensALongMessage() throws {
        let report = report(message: String(repeating: "é", count: 20_000))
        XCTAssertLessThan(report.address.absoluteString.utf8.count, 7_000)
        XCTAssertTrue(try XCTUnwrap(fields(report)["message"]).hasSuffix("…"))
    }

    func testFormHasEveryFieldAndStep() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let form = try String(contentsOf: root.appending(path: ".github/ISSUE_TEMPLATE/bug.yml"), encoding: .utf8)
        for field in try fields(report(step: .scan, message: "x")).keys where field != "template" {
            XCTAssertTrue(form.contains("    id: \(field)\n"), field)
        }
        let steps = ProblemReport.Step.allCases.map(\.rawValue).joined(separator: ", ")
        XCTAssertTrue(form.contains("options: [\(steps)]"), steps)
    }
}
