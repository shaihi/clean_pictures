import CryptoKit
import XCTest
@testable import CleanKit

final class UpdateTests: XCTestCase {
    private struct FakeSource: ReleaseSource {
        let release: Release
        var archive: URL?
        func latest() async throws -> Release { release }
        func download(_ asset: Release.Asset, of release: Release, to file: URL) async throws {
            guard let archive else { throw UpdateError.offline }
            try FileManager.default.copyItem(at: archive, to: file)
        }
    }

    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    // MARK: - Versions

    func testComparesVersionsByNumber() throws {
        func version(_ text: String) throws -> AppVersion { try XCTUnwrap(AppVersion(text)) }
        XCTAssertLessThan(try version("1.9.0"), try version("v1.10.0"))
        XCTAssertLessThan(try version("0.13.0"), try version("1.0.0"))
        XCTAssertEqual(try version("1.0"), try version("1.0.0"))
        XCTAssertEqual(try version("v1.2.3").description, "1.2.3")
        for text in ["", "v", "1..2", "1.0-beta", "-1", "latest"] { XCTAssertNil(AppVersion(text), text) }
    }

    func testOffersOnlyALaterVersion() async throws {
        let source = FakeSource(release: try release("1.1.0"))
        let offered = try await Updater(source: source, current: XCTUnwrap(AppVersion("1.0.0"))).newer()
        XCTAssertEqual(offered?.tag, "v1.1.0")
        for current in ["1.1.0", "1.2.0"] {
            let none = try await Updater(source: source, current: XCTUnwrap(AppVersion(current))).newer()
            XCTAssertNil(none)
        }
    }

    // MARK: - Installing

    func testReplacesTheApp() async throws {
        let app = try makeApp("1.0.0", in: "Applications")
        let zip = try pack(try makeApp("1.1.0", in: "new"))
        try await install(try release("1.1.0", zip), zip, over: app)
        XCTAssertEqual(try version(of: app), "1.1.0")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: app.deletingLastPathComponent().path), ["Clean Pictures.app"])
    }

    func testLeavesTheAppAloneWhenTheDownloadIsWrong() async throws {
        let app = try makeApp("1.0.0", in: "Applications")
        let good = try pack(try makeApp("1.1.0", in: "new"))
        let otherApp = try pack(try makeApp("1.1.0", in: "other", identifier: "com.example.other"))
        let otherVersion = try pack(try makeApp("1.0.5", in: "older"))
        let changed = try makeApp("1.1.0", in: "changed")
        try Data("changed".utf8).write(to: changed.appendingPathComponent("Contents/Resources/page.html"))
        let broken = try pack(changed)
        let cases: [(String, Release, URL)] = [
            ("checksum of another file", try release("1.1.0", otherApp), good),
            ("no checksum", try release("1.1.0"), good),
            ("another app", try release("1.1.0", otherApp), otherApp),
            ("another version", try release("1.1.0", otherVersion), otherVersion),
            ("changed after signing", try release("1.1.0", broken), broken),
        ]
        for (name, release, zip) in cases {
            do {
                try await install(release, zip, over: app)
                XCTFail("Installed: \(name)")
            } catch { XCTAssertEqual(error as? UpdateError, .damaged, name) }
            XCTAssertEqual(try version(of: app), "1.0.0", name)
        }
    }

    func testKeepsAnAppThatThisMacCanRun() async throws {
        let app = try makeApp("1.0.0", in: "Applications")
        let zip = try pack(try makeApp("1.1.0", in: "new", needs: "99.0"))
        do {
            try await install(try release("1.1.0", zip), zip, over: app)
            XCTFail("Installed an app that cannot be opened")
        } catch { XCTAssertEqual(error as? UpdateError, .needsNewerSystem("99.0")) }
        XCTAssertEqual(try version(of: app), "1.0.0")
    }

    func testRefusesAPlaceThatCannotBeReplaced() throws {
        for path in ["/Volumes/Clean Pictures/Clean Pictures.app", "/private/var/folders/x/AppTranslocation/1/d/Clean Pictures.app", "/System/Clean Pictures.app"] {
            XCTAssertThrowsError(try Updater.checkPlace(of: URL(fileURLWithPath: path)), path)
        }
        XCTAssertNoThrow(try Updater.checkPlace(of: folder.appendingPathComponent("Clean Pictures.app")))
    }

    // MARK: - GitHub

    func testReadsAPublicRelease() async throws {
        let found = try await GitHubReleases(session: session(200, json("2.0.0", digest: nil)), program: nil).latest()
        XCTAssertEqual(found.tag, "v2.0.0")
    }

    func testAsksGhOnlyWhenTheReleaseIsNotPublic() async throws {
        let program = folder.appendingPathComponent("gh")
        try json("3.0.0", digest: nil).write(to: folder.appendingPathComponent("answer.json"))
        try Data("#!/bin/sh\ncat '\(folder.path)/answer.json'\n".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        let found = try await GitHubReleases(session: session(404, Data()), program: program).latest()
        XCTAssertEqual(found.tag, "v3.0.0")
        for (code, program, problem) in [(404, nil, UpdateError.notPublic), (403, program, .refused(403))] as [(Int, URL?, UpdateError)] {
            do {
                _ = try await GitHubReleases(session: session(code, Data()), program: program).latest()
                XCTFail("Should fail")
            } catch { XCTAssertEqual(error as? UpdateError, problem) }
        }
    }

    // MARK: - Helpers

    private func session(_ code: Int, _ body: Data) -> URLSession {
        FakeGitHub.code = code
        FakeGitHub.body = body
        let settings = URLSessionConfiguration.ephemeral
        settings.protocolClasses = [FakeGitHub.self]
        return URLSession(configuration: settings)
    }

    private func install(_ release: Release, _ zip: URL, over app: URL) async throws {
        try await Updater(source: FakeSource(release: release, archive: zip), current: XCTUnwrap(AppVersion("1.0.0"))).install(release, over: app)
    }

    private func json(_ version: String, digest: String?) -> Data {
        let digest = digest.map { "\"sha256:\($0)\"" } ?? "null"
        return Data("""
        {"tag_name": "v\(version)", "html_url": "https://example.com/v\(version)", "assets": [
          {"name": "Clean-Pictures-\(version).zip", "digest": \(digest), "browser_download_url": "https://example.com/a.zip"}]}
        """.utf8)
    }

    private func release(_ version: String, _ zip: URL? = nil) throws -> Release {
        let sum = try zip.map { SHA256.hash(data: try Data(contentsOf: $0)).map { String(format: "%02x", $0) }.joined() }
        return try JSONDecoder().decode(Release.self, from: json(version, digest: sum))
    }

    private func makeApp(_ version: String, in name: String, identifier: String = "test.clean-pictures", needs system: String = "15.0") throws -> URL {
        let app = folder.appendingPathComponent("\(name)/Clean Pictures.app"), contents = app.appendingPathComponent("Contents")
        for part in ["MacOS", "Resources"] {
            try FileManager.default.createDirectory(at: contents.appendingPathComponent(part), withIntermediateDirectories: true)
        }
        let info = ["CFBundleIdentifier": identifier, "CFBundleShortVersionString": version, "CFBundleExecutable": "run", "CFBundlePackageType": "APPL",
                    "LSMinimumSystemVersion": system]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
        try Data("page".utf8).write(to: contents.appendingPathComponent("Resources/page.html"))
        try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: contents.appendingPathComponent("MacOS/run").path)
        try run("/usr/bin/codesign", "--force", "--sign", "-", app.path)
        return app
    }

    private func pack(_ app: URL) throws -> URL {
        let zip = folder.appendingPathComponent("\(UUID().uuidString).zip")
        try run("/usr/bin/ditto", "-c", "-k", "--keepParent", app.path, zip.path)
        return zip
    }

    private func version(of app: URL) throws -> String? {
        let data = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        return (try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])?["CFBundleShortVersionString"] as? String
    }

    private func run(_ program: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, program)
    }
}

/// Answers every request itself, so that the tests need no network.
private final class FakeGitHub: URLProtocol {
    nonisolated(unsafe) static var code = 200
    nonisolated(unsafe) static var body = Data()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let answer = HTTPURLResponse(url: request.url!, statusCode: Self.code, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: answer, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
