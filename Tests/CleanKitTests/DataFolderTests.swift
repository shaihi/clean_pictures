import XCTest
@testable import CleanKit

/// The data holds previews, also of private photos, so other users of the Mac must not get in.
final class DataFolderTests: XCTestCase {
    private var temporary: URL!
    private var mask: mode_t = 0
    private var data: URL { temporary.appendingPathComponent("data") }

    override func setUpWithError() throws {
        // The usual one, so that folders are open to others unless the app closes them.
        mask = umask(0o022)
        temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try make(temporary)
    }
    override func tearDown() {
        umask(mask)
        try? FileManager.default.removeItem(at: temporary)
    }

    private func make(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
    }

    private func mode(_ folder: URL) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: folder.resolvingSymlinksInPath().path)[.posixPermissions] as? Int
    }

    private func start(_ folder: URL) throws {
        try ServerAddress(port: 20_000, token: "token").save(to: folder)
    }

    /// A folder as an earlier version left it.
    private func makeOldData(_ folder: URL) throws {
        try make(folder.appendingPathComponent("2019/previews"))
        try make(folder)
        try make(folder.appendingPathComponent("2019"))
        for name in ["server.json", "lessons.json", "candidates.json", "filter-2019.command", "2019/scan.json", ".DS_Store"] {
            try Data().write(to: folder.appendingPathComponent(name))
        }
    }

    func testMakesNewFoldersForThisUserOnly() throws {
        try YearStore(dataDirectory: data, period: Period(year: 2019)).prepare()
        XCTAssertEqual(try mode(data), 0o700)
        XCTAssertEqual(try mode(data.appendingPathComponent("2019")), 0o700)
        let other = temporary.appendingPathComponent("other")
        try start(other)
        XCTAssertEqual(try mode(other), 0o700)
    }

    func testClosesTheDataOfAnEarlierVersion() throws {
        try makeOldData(data)
        try start(data)
        XCTAssertEqual(try mode(data), 0o700)
        XCTAssertEqual(try mode(data.appendingPathComponent("2019")), 0o700)
    }

    func testClosesDataReachedThroughALink() throws {
        let target = temporary.appendingPathComponent("support/data")
        try makeOldData(target)
        try FileManager.default.createSymbolicLink(at: data, withDestinationURL: target)
        try start(data)
        XCTAssertEqual(try mode(target), 0o700)
    }

    func testClosesAFolderOfAYearThatIsALink() throws {
        try makeOldData(data)
        let moved = temporary.appendingPathComponent("moved")
        try FileManager.default.moveItem(at: data.appendingPathComponent("2019"), to: moved)
        try FileManager.default.createSymbolicLink(at: data.appendingPathComponent("2019"), withDestinationURL: moved)
        try start(data)
        XCTAssertEqual(try mode(moved), 0o700)
    }

    func testLeavesFoldersOfTheUserAsTheyAre() throws {
        // Empty, so the app did not make it.
        try make(data)
        try start(data)
        XCTAssertEqual(try mode(data), 0o755)
        // Holds other things, also a folder named like a year.
        try make(data.appendingPathComponent("2018"))
        try Data().write(to: data.appendingPathComponent("letter.txt"))
        try start(data)
        XCTAssertEqual(try mode(data), 0o755)
        XCTAssertEqual(try mode(data.appendingPathComponent("2018")), 0o755)
        // Not named as the app names it.
        let own = temporary.appendingPathComponent("own")
        try makeOldData(own)
        try start(own)
        XCTAssertEqual(try mode(own), 0o755)
        XCTAssertEqual(try mode(own.appendingPathComponent("2019")), 0o700, "the app made the folder of the year")
    }
}
