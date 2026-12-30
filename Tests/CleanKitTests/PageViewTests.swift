import WebKit
import XCTest
@testable import CleanKit

/// The real pages in the web view of the app, without a window.
@MainActor
final class PageViewTests: XCTestCase {
    private var directory: URL!
    private var store: YearStore!
    private var address: ServerAddress!
    private var view: PageView?
    private var finishes = 0
    private let period = Period(year: 2019)

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let engine = Engine(library: FakeLibrary(), dataDirectory: directory)
        store = engine.store(period)
        try store.prepare()
        try store.save(scan: YearScan(year: 2019, scannedAt: Date(), items: [makeItem(1), makeItem(2), makeItem(3)]))
        for id in 1...3 { try ImageFile.save(smallPicture(), to: store.preview(id), quality: 0.5) }
        let pages = try CleanKit.WebPage.allCases.map { ($0, try Data(contentsOf: XCTUnwrap($0.developmentURL))) }
        address = try await LocalServer(engine: engine, pages: Dictionary(uniqueKeysWithValues: pages)).start()
    }

    override func tearDown() async throws {
        view?.close()
        try? FileManager.default.removeItem(at: directory)
    }

    private func open(_ page: CleanKit.WebPage) -> PageView {
        let view = PageView(address: address.url(of: page, period), onFinish: { self.finishes += 1 }, onProblem: { XCTFail($0) })
        view.webView.frame = NSRect(x: 0, y: 0, width: 1200, height: 800)
        self.view = view
        return view
    }

    private func run(_ script: String, in view: PageView) async throws {
        _ = try await view.webView.evaluateJavaScript(script + "; null")
    }

    private func waitUntil(_ condition: String, in view: PageView, line: UInt = #line) async throws {
        for _ in 0..<200 {
            if try await view.webView.evaluateJavaScript("Boolean(\(condition))") as? Bool == true { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("never: \(condition)", line: line)
    }

    private func waitForFinish() async throws {
        for _ in 0..<200 where finishes == 0 { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(finishes, 1)
    }

    func testSendingFinishesTheCheck() async throws {
        try PrivacyCheck(store: store).save([1: .ordinary, 2: .item, 3: .ordinary])
        let view = open(.check)
        try await waitUntil("document.getElementById('continue')?.textContent === 'Send 2'", in: view)
        XCTAssertEqual(finishes, 0)
        try await run("document.getElementById('continue').click()", in: view)
        try await waitForFinish()
        XCTAssertEqual(try store.privacy().passed, [1, 3])
    }

    func testApprovingFinishesTheReviewOnlyWhenNothingIsLeft() async throws {
        try store.save(marks: [Mark(id: 1, verdict: .keep), Mark(id: 2, verdict: .delete, reason: .blurry, confidence: 0.9),
                               Mark(id: 3, verdict: .delete, reason: .screenshot, confidence: 0.9)])
        let view = open(.review)
        let loaded = "document.querySelector('.card img')?.naturalWidth"
        let enter = "document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter' }))"
        try await waitUntil(loaded, in: view)
        try await run(enter, in: view)
        try await waitUntil("document.getElementById('reviewed').textContent.startsWith('1 of 2') && \(loaded)", in: view)
        try await run("document.getElementById('approve').click()", in: view)
        try await waitUntil("document.getElementById('message').textContent.startsWith('Saved: 1')", in: view)
        XCTAssertEqual(finishes, 0, "one is left to review")
        try await run(enter, in: view)
        try await waitUntil("document.getElementById('reviewed').textContent.startsWith('2 of 2')", in: view)
        try await run("document.getElementById('approve').click()", in: view)
        try await waitForFinish()
    }

    func testKeepingEverythingCanBeFinished() async throws {
        // The second was made a favorite after it was marked, so there is nothing to decide about it.
        try store.save(scan: YearScan(year: 2019, scannedAt: Date(), items: [makeItem(1), makeItem(2, favorite: true), makeItem(3)]))
        try store.save(marks: [Mark(id: 1, verdict: .keep), Mark(id: 2, verdict: .delete, reason: .blurry, confidence: 0.9),
                               Mark(id: 3, verdict: .delete, reason: .screenshot, confidence: 0.9)])
        let view = open(.review), approve = "document.getElementById('approve')"
        try await waitUntil("document.querySelector('.card img')?.naturalWidth && \(approve).disabled", in: view)
        try await run("document.getElementById('keepAll').click(); document.getElementById('accept').click()", in: view)
        try await waitUntil("document.getElementById('reviewed').textContent.startsWith('1 of 1')", in: view)
        try await waitUntil("!\(approve).disabled && \(approve).textContent === 'Done'", in: view)
        try await waitUntil("document.getElementById('empty').textContent.includes('Press Done')", in: view)
        try await run("\(approve).click()", in: view)
        try await waitForFinish()
        XCTAssertEqual(try store.approval()?.decisions.filter(\.delete).count, 0)
    }

    func testOpeningTheCheckAgainKeepsTheSelectionUnlessThePageIsStale() async throws {
        try PrivacyCheck(store: store).save([1: .ordinary, 2: .item, 3: .ordinary])
        let view = open(.check), send = "document.getElementById('continue')"
        try await waitUntil("\(send)?.textContent === 'Send 2'", in: view)
        try await run("window.isOld = true; selected.add(pictures[0]); draw()", in: view)
        view.loadAgain(isFresh: false)
        try await Task.sleep(for: .milliseconds(300))
        try await waitUntil("window.isOld && selected.size === 1", in: view)
        // Something else is hidden now, so Send is refused.
        try store.updatePrivacy { $0.hidden.insert(3) }
        try await run("\(send).click()", in: view)
        try await waitUntil("isStale", in: view)
        XCTAssertEqual(finishes, 0)
        view.loadAgain(isFresh: false)
        try await waitUntil("!window.isOld && \(send)?.textContent === 'Send 1'", in: view)
    }

    func testOpeningTheReviewAgainKeepsChoicesThatAreNotAccepted() async throws {
        try store.save(marks: [Mark(id: 1, verdict: .keep), Mark(id: 2, verdict: .delete, reason: .similar, keeper: 1, confidence: 0.9), Mark(id: 3, verdict: .keep)])
        let view = open(.review), loaded = "document.querySelector('.card img')?.naturalWidth"
        let enter = "document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter' }))"
        try await waitUntil(loaded, in: view)
        try await run("window.isOld = true", in: view)
        view.loadAgain(isFresh: true)
        try await waitUntil("!window.isOld && \(loaded)", in: view)
        try await run(enter, in: view)
        try await waitUntil("document.getElementById('reviewed').textContent.startsWith('1 of 1')", in: view)
        // A photo that was suggested to stay.
        try await run("window.isOld = true; choices.set(1, true)", in: view)
        view.loadAgain(isFresh: true)
        try await Task.sleep(for: .milliseconds(300))
        try await waitUntil("window.isOld && choices.get(1)", in: view)
        try await run("document.getElementById('approve').click()", in: view)
        try await waitUntil("document.getElementById('message').textContent.includes('not saved')", in: view)
        XCTAssertEqual(finishes, 0)
    }

    func testTheReviewCanBeDoneWithTheMouse() async throws {
        try store.save(marks: [Mark(id: 1, verdict: .keep), Mark(id: 2, verdict: .delete, reason: .similar, keeper: 1, confidence: 0.9), Mark(id: 3, verdict: .keep)])
        let view = open(.review), accept = "document.getElementById('accept')"
        func click(_ id: String) async throws { try await run("document.getElementById('\(id)').click()", in: view) }
        try await waitUntil("document.querySelector('.card img')?.naturalWidth && \(accept).textContent.startsWith('Keep 1, delete 1')", in: view)
        // Only what goes is marked.
        try await waitUntil("document.querySelectorAll('.badge').length === 1 && document.querySelector('.delete .badge')", in: view)
        try await click("keepAll")
        try await waitUntil("\(accept).textContent.startsWith('Keep 2') && !document.querySelector('.badge')", in: view)
        try await click("deleteAll")
        try await waitUntil("\(accept).textContent.startsWith('Delete 2') && document.querySelector('.card img')?.naturalWidth", in: view)
        // Losing every shot of a moment takes a second press.
        try await click("accept")
        try await waitUntil("\(accept).textContent.startsWith('Delete every shot?')", in: view)
        try await waitUntil("document.getElementById('reviewed').textContent.startsWith('0 of')", in: view)
        try await click("accept")
        try await waitUntil("\(accept).disabled && !document.querySelector('.card')", in: view)
        try await click("undo")
        try await waitUntil("!\(accept).disabled && document.querySelector('.card')", in: view)
        // The second click of a double-click is not meant for the next group.
        try await run("\(accept).dispatchEvent(new MouseEvent('click', { bubbles: true, detail: 2 }))", in: view)
        try await click("show")
        try await waitUntil("document.getElementById('filters').matches(':popover-open')", in: view)
        // The keys and a click beside the menu leave the pictures alone.
        try await run("window.before = JSON.stringify([...choices]); document.dispatchEvent(new KeyboardEvent('keydown', { key: 'k' }))", in: view)
        try await run("document.querySelector('.card').dispatchEvent(new PointerEvent('pointerdown', { bubbles: true })); document.querySelector('.card').click()", in: view)
        try await waitUntil("JSON.stringify([...choices]) === window.before && document.getElementById('reviewed').textContent.startsWith('0 of')", in: view)
        try await run("document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' }))", in: view)
        try await waitUntil("!document.querySelector(':popover-open')", in: view)
        try await run("document.getElementById('filter').value = 'all'; document.getElementById('filter').onchange({ target: document.getElementById('filter') })", in: view)
        try await waitUntil("document.getElementById('show').textContent.startsWith('Everything')", in: view)
    }

    func testStaysOnItsOwnPages() async throws {
        let view = open(.review)
        XCTAssertTrue(view.isOwn(address.url(of: .check, period)))
        for other in ["https://example.com/", "file:///etc/hosts", "http://127.0.0.1:1/review", "http://127.0.0.1.example.com:\(address.port)/"] {
            XCTAssertFalse(view.isOwn(URL(string: other)), other)
        }
        XCTAssertFalse(view.webView.configuration.websiteDataStore.isPersistent)
    }
}
