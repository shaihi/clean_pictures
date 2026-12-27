import XCTest
@testable import CleanKit

final class InstallationTests: XCTestCase {
    private let support = URL(fileURLWithPath: "/Users/x/Library/Application Support")
    private let current = URL(fileURLWithPath: "/work")

    func testKeepsFilesInProjectApplicationSupportOrCurrentFolder() {
        let app = URL(fileURLWithPath: "/Applications/Clean Pictures.app")
        func root(_ project: String?, _ bundle: URL) -> String {
            Installation.root(projectDirectory: project, bundle: bundle, applicationSupport: support, current: current).path
        }
        XCTAssertEqual(root("/src", app), "/src")
        XCTAssertEqual(root(nil, app), support.path + "/Clean Pictures")
        XCTAssertEqual(root(nil, URL(fileURLWithPath: "/src/.build/debug")), "/work")
    }

    func testWritesACommandThatRunsTheApp() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        // A name with a space and an apostrophe must survive the shell.
        let folder = root.appendingPathComponent("it's here")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let executable = folder.appendingPathComponent("echo")
        try FileManager.default.createSymbolicLink(at: executable, withDestinationURL: URL(fileURLWithPath: "/bin/echo"))
        try Installation.writeCommand(in: root, executable: executable)

        let process = Process(), output = Pipe()
        process.executableURL = root.appendingPathComponent("clean")
        process.arguments = ["next", "2020"]
        process.standardOutput = output
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), "next 2020\n")
    }
}
