import XCTest
@testable import CleanKit

final class LiveProcessTests: XCTestCase {
    private actor Lines {
        var all: [String] = []
        func add(_ line: String) { all.append(line) }
    }

    private func shell(_ script: String) -> LiveProcess {
        LiveProcess(executable: URL(fileURLWithPath: "/bin/bash"), arguments: ["-c", script], grace: 1)
    }

    func testPassesOnLinesAndErrors() async throws {
        let lines = Lines()
        try await shell("echo one; echo two >&2").run { await lines.add($0) }
        let all = await lines.all
        XCTAssertEqual(all, ["one", "two"])
    }

    func testPassesOnALineBeforeTheEnd() async throws {
        let first = expectation(description: "a line while it still runs")
        let work = Task { try await shell("echo one; sleep 30").run { _ in first.fulfill() } }
        await fulfillment(of: [first], timeout: 5)
        work.cancel()
        _ = await work.result
    }

    func testStoppingEndsWhatIgnoresIt() async throws {
        let started = expectation(description: "started")
        // The first to end is the script itself, while the part that ignores the request goes on.
        let work = Task { try await shell("(trap '' TERM; echo one; sleep 30; sleep 30) & wait").run { _ in started.fulfill() } }
        await fulfillment(of: [started], timeout: 5)
        let begin = Date()
        work.cancel()
        _ = await work.result
        XCTAssertLessThan(Date().timeIntervalSince(begin), 5)
    }

    func testSomethingLeftBehindDoesNotKeepItOpen() async throws {
        let begin = Date()
        try await shell("sleep 30 & echo one").run { _ in }
        XCTAssertLessThan(Date().timeIntervalSince(begin), 10)
    }

    func testStoppingEndsWhatItStarted() async throws {
        let started = expectation(description: "started"), lines = Lines()
        let work = Task { try await shell("sleep 30 & echo $!; wait").run { await lines.add($0); started.fulfill() } }
        await fulfillment(of: [started], timeout: 5)
        work.cancel()
        let begin = Date()
        do { try await work.value; XCTFail("it was stopped") } catch { XCTAssert(error is CancellationError, "\(error)") }
        XCTAssertLessThan(Date().timeIntervalSince(begin), 5)
        let printed = await lines.all
        let child = try XCTUnwrap(printed.first.flatMap { Int32($0) })
        XCTAssertEqual(kill(child, 0), -1)
    }
}
