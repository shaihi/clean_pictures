import AVFoundation
import XCTest
@testable import CleanKit

final class ServerTests: XCTestCase {
    private var directory: URL!
    private var engine: Engine!
    private var address: ServerAddress!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        engine = Engine(library: FakeLibrary(), dataDirectory: directory)
        let store = engine.store(Period(year: 2019))
        try store.prepare()
        try store.save(scan: YearScan(year: 2019, scannedAt: Date(), items: [makeItem(1), makeItem(2)]))
        try store.save(marks: [Mark(id: 1, verdict: .keep),
                               Mark(id: 2, verdict: .delete, reason: .similar, keeper: 1, confidence: 0.9)])
        try Data("picture".utf8).write(to: store.preview(1))
        address = try await LocalServer(engine: engine, pages: [.review: Data("<html>".utf8), .check: Data("<html>".utf8)]).start()
    }

    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    private func request(_ path: String, token: String?, body: String? = nil,
                         headers: [String: String] = [:]) async throws -> (Int, Data) {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(address.port)\(path)")!)
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpBody = body.map { Data($0.utf8) }
        request.setValue(token, forHTTPHeaderField: "X-Token")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        let (data, response) = try await URLSession.shared.data(for: request)
        return ((response as! HTTPURLResponse).statusCode, data)
    }

    func testRefusesWithoutTokenOrWithForeignHost() async throws {
        for path in ["/check?period=2019", "/api/check?period=2019", "/frames?period=2019&id=1", "/review?period=2019", "/api/review?period=2019", "/preview?period=2019&id=1"] {
            let status = try await request(path, token: nil).0
            XCTAssertEqual(status, 403, path)
        }
        let deletion = try await request("/api/delete", token: "wrong", body: #"{"period":"2019"}"#).0
        XCTAssertEqual(deletion, 403)
        let parsed = HTTPRequest.parse(Data("GET /review?t=\(address.token) HTTP/1.1\r\nHost: evil.example\r\n\r\n".utf8))
        guard case .request(let foreign) = parsed else { return XCTFail("not parsed") }
        let router = Router(engine: engine, pages: [:], token: address.token)
        let answer = await router.respond(to: foreign)
        XCTAssertEqual(answer.status, 403)
    }

    func testKeepsItsAddressAfterARestart() async throws {
        let other = directory.appendingPathComponent("restart")
        let before = ServerAddress(port: UInt16.random(in: 20_000..<40_000), token: String(repeating: "k", count: 40))
        try before.save(to: other)
        let restarted = Engine(library: FakeLibrary(), dataDirectory: other)
        let after = try await LocalServer(engine: restarted, pages: [:]).start()
        XCTAssertEqual(after.port, before.port)
        XCTAssertEqual(after.token, before.token)
        // While that one runs, a third server must move to another port instead of failing.
        let third = try await LocalServer(engine: restarted, pages: [:]).start()
        XCTAssertNotEqual(third.port, before.port)
    }

    func testAddressFileIsPrivate() throws {
        let file = directory.appendingPathComponent("server.json").path
        let mode = try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
    }

    func testReviewApproveAndDelete() async throws {
        let early = try await request("/api/delete", token: address.token, body: #"{"period":"2019"}"#).0
        XCTAssertEqual(early, 500, "nothing is approved yet")
        let decide = #"{"period":"2019","decisions":[{"id":2,"delete":true,"withoutKeeper":false,"keeper":1}]}"#
        let decided = try await request("/api/decide", token: address.token, body: decide).0
        XCTAssertEqual(decided, 200)
        let approved = try await request("/api/approve", token: address.token, body: #"{"period":"2019","delete":[2]}"#)
        XCTAssertEqual(String(decoding: approved.1, as: UTF8.self), #"{"approved":1,"total":1}"#)
        let deleted = try await request("/api/delete", token: address.token, body: #"{"period":"2019"}"#)
        XCTAssertTrue(String(decoding: deleted.1, as: UTF8.self).contains("Deleted 1 items"))
        let library = engine.library as! FakeLibrary
        let ids = await library.deleted
        XCTAssertEqual(ids, ["L2"])
        let overview = try await engine.overview()
        XCTAssertEqual(overview.first?.deleted, 1)
    }

    func testNamesFilesOfKnownItems() async throws {
        let answer = try await request("/api/names?period=2019&ids=1,2,99", token: address.token)
        XCTAssertEqual(answer.0, 200)
        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: answer.1),
                       ["1": "IMG_L1.HEIC", "2": "IMG_L2.HEIC"])
        let refused = try await request("/api/names?period=2019&ids=1", token: nil).0
        XCTAssertEqual(refused, 403)
    }

    func testPreparesVideoOnceForTwoRequests() async throws {
        async let first = request("/video?period=2019&id=2", token: address.token)
        async let second = request("/video?period=2019&id=2", token: address.token)
        for answer in try await [first, second] {
            XCTAssertEqual(answer.0, 200)
            XCTAssertEqual(String(decoding: answer.1, as: UTF8.self), "movie")
        }
        let exports = await (engine.library as! FakeLibrary).exports
        XCTAssertEqual(exports, 1)
    }

    func testOpeningTheReviewFetchesItsVideosAhead() async throws {
        let store = engine.store(Period(year: 2018))
        try store.prepare()
        try store.save(scan: YearScan(year: 2018, scannedAt: Date(), items: (1...5).map { makeItem($0, kind: $0 == 5 ? .photo : .video) }))
        try store.save(marks: [Mark(id: 1, verdict: .keep)]
            + (2...5).map { Mark(id: $0, verdict: .delete, reason: .similar, keeper: 1, confidence: 0.9) })
        // Opening it twice must not fetch anything twice.
        for _ in 0..<2 {
            let status = try await request("/api/review?period=2018", token: address.token).0
            XCTAssertEqual(status, 200)
        }
        let wanted = Set((1...4).map { "\($0).mp4" })
        for _ in 0..<100 where try files(in: store.media) != wanted { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(try files(in: store.media), wanted)
        let exports = await (engine.library as! FakeLibrary).exports
        XCTAssertEqual(exports, 4)
    }

    private func files(in folder: URL) throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
    }

    func testServesPartsOfFiles() async throws {
        let part = try await request("/preview?period=2019&id=1", token: address.token, headers: ["Range": "bytes=1-3"])
        XCTAssertEqual(part.0, 206)
        XCTAssertEqual(String(decoding: part.1, as: UTF8.self), "ict")
        let missing = try await request("/preview?period=2019&id=../1", token: address.token).0
        XCTAssertEqual(missing, 404)
        XCTAssertEqual(HTTPResponse.bytes(of: "bytes=-3", size: 7), 4..<7)
        XCTAssertNil(HTTPResponse.bytes(of: "bytes=9-", size: 7))
        XCTAssertNil(HTTPResponse.bytes(of: "bytes=5-2", size: 7))
    }

    func testServesARangeThatEndsAtTheLargestNumber() async throws {
        let part = try await request("/preview?period=2019&id=1", token: address.token,
                                     headers: ["Range": "bytes=0-\(Int.max)"])
        XCTAssertEqual(part.0, 206)
        XCTAssertEqual(String(decoding: part.1, as: UTF8.self), "picture")
        XCTAssertEqual(HTTPResponse.bytes(of: "bytes=3-\(Int.max)", size: 7), 3..<7)
        XCTAssertEqual(HTTPResponse.bytes(of: "bytes=-\(Int.max)", size: 7), 0..<7)
        XCTAssertNil(HTTPResponse.bytes(of: "bytes=\(Int.max)-\(Int.max)", size: 7))
    }

    func testRefusesTwoChoicesForOneItem() async throws {
        let choice = #"{"id":2,"delete":true,"withoutKeeper":false}"#
        let body = #"{"period":"2019","decisions":["# + choice + "," + choice + "]}"
        let status = try await request("/api/decide", token: address.token, body: body).0
        XCTAssertEqual(status, 400)
        XCTAssertEqual(try engine.store(Period(year: 2019)).decisions(), [])
    }

    func testReadsSavedFilesThatChooseOneItemTwice() async throws {
        let store = engine.store(Period(year: 2019))
        let twice = [Decision(id: 2, delete: false), Decision(id: 2, delete: true)]
        try store.save(decisions: twice)
        let review = try await request("/api/review?period=2019", token: address.token)
        XCTAssertEqual(review.0, 200)
        XCTAssertEqual(try store.decisions(), [Decision(id: 2, delete: true)], "the later choice counts")
        let approved = try await request("/api/approve", token: address.token, body: #"{"period":"2019","delete":[2]}"#)
        XCTAssertEqual(String(decoding: approved.1, as: UTF8.self), #"{"approved":1,"total":1}"#)
        try store.save(approval: Approval(approvedAt: Date(), decisions: twice))
        XCTAssertEqual(try store.approval()?.decisions, [Decision(id: 2, delete: true)])
    }

    func testChecksPrivatePhotosBeforeAnythingIsSent() async throws {
        let store = engine.store(Period(year: 2018))
        try store.prepare()
        try store.save(scan: YearScan(year: 2018, scannedAt: Date(), items: (1...3).map { makeItem($0) }))
        let early = try await request("/api/check?period=2018", token: address.token).0
        XCTAssertEqual(early, 409, "nobody has looked at the photos yet")
        try PrivacyCheck(store: store).save([1: .ordinary, 2: .item, 3: .ordinary])
        let hide = try await request("/api/check/choose", token: address.token, body: #"{"period":"2018","ids":[3],"hide":true}"#).0
        XCTAssertEqual(hide, 200)
        let outdated = try await request("/api/check/pass", token: address.token, body: #"{"period":"2018","seen":[1,3]}"#).0
        XCTAssertEqual(outdated, 409, "the page must show what is saved")
        XCTAssertFalse(try PrivacyCheck(store: store).isDone())
        let passed = try await request("/api/check/pass", token: address.token, body: #"{"period":"2018","seen":[1]}"#).0
        XCTAssertEqual(passed, 200)
        XCTAssertEqual(try store.privacy().passed, [1])
        XCTAssertEqual(try store.privacy().hidden, [2, 3])
        let page = try await request("/check?period=2018", token: address.token)
        XCTAssertEqual(String(decoding: page.1, as: UTF8.self), "<html>")
    }

    func testRejectsBrokenRequests() async throws {
        let status = try await request("/api/decide", token: address.token, body: "nonsense").0
        XCTAssertEqual(status, 400)
        guard case .invalid = HTTPRequest.parse(Data("GET / HTTP/1.1\r\nContent-Length: 999999999\r\n\r\n".utf8))
        else { return XCTFail("too large a body must be refused") }
    }
}

/// Scans generated pictures and a generated video from start to finish.
final class ScanTests: XCTestCase {
    private var directory: URL!
    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("photos"),
                                                withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: directory) }

    func testScansPhotosAndVideoAndSurvivesBrokenFile() async throws {
        let photos = directory.appendingPathComponent("photos")
        try ImageFile.save(picture(hue: 0.1), to: photos.appendingPathComponent("a.jpg"), quality: 0.9)
        try ImageFile.save(picture(hue: 0.1), to: photos.appendingPathComponent("b.jpg"), quality: 0.8)
        try Data("broken".utf8).write(to: photos.appendingPathComponent("c.jpg"))
        try await video(at: photos.appendingPathComponent("d.mov"))

        let library = FolderLibrary(folder: photos)
        let counts = try await library.countsByMonth()
        let month = counts.keys.first!
        let store = YearStore(dataDirectory: directory.appendingPathComponent("data"), period: month)
        let scanned = try await Scanner(library: library, store: store).run { _ in }

        let items = Dictionary(uniqueKeysWithValues: scanned.map { ($0.localId, $0) })
        XCTAssertEqual(items.count, 4)
        XCTAssertEqual(counts.values.map(\.total), [4])
        XCTAssertEqual(items["c.jpg"]?.hasPreview, false)
        XCTAssertNotNil(items["a.jpg"]?.group)
        XCTAssertEqual(items["a.jpg"]?.group, items["b.jpg"]?.group)
        let video = try XCTUnwrap(items["d.mov"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.framesSheet(video.id).path))

        let filter = FilterCommands(store: store, lessons: LessonStore(dataDirectory: directory))
        XCTAssertThrowsError(try filter.next(), "nothing may be shown before the check") {
            XCTAssertEqual($0 as? FilterError, .notChecked(month))
        }
        try store.passEverything()
        let text = try filter.next()
        XCTAssertTrue(text.contains("0 of 3 marked"))
        let sheets = try FileManager.default.contentsOfDirectory(atPath: store.sheets.path)
        XCTAssertEqual(sheets.filter { $0.hasPrefix("sheet-") }.count, 1)
    }

    private func picture(hue: CGFloat) -> CGImage {
        let context = CGContext(data: nil, width: 640, height: 480, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        for index in 0..<12 {
            context.setFillColor(CGColor(red: hue, green: CGFloat(index) / 12, blue: 0.6, alpha: 1))
            context.fill(CGRect(x: index * 53, y: index * 20, width: 53, height: 240))
        }
        return context.makeImage()!
    }

    private func video(at url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 240,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<20 {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 320, 240, kCVPixelFormatType_32BGRA, nil, &buffer)
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10))
        }
        input.markAsFinished()
        await writer.finishWriting()
    }
}
