import AppKit
import CleanKit

/// The windows with the pages: one for each page of a year or month.
@MainActor
final class PageWindows: NSObject {
    struct Page: Hashable { let kind: WebPage; let period: Period }
    private struct Shown { let window: NSWindow; let view: PageView }

    private var shown: [Page: Shown] = [:]
    private let onFinish: (Page) -> Void
    private let onProblem: (String) -> Void

    init(onFinish: @escaping (Page) -> Void, onProblem: @escaping (String) -> Void) {
        self.onFinish = onFinish; self.onProblem = onProblem
    }

    /// - Parameter isFresh: what the page shows can have changed since it was opened.
    func show(_ page: Page, at address: URL, isFresh: Bool) {
        if let open = shown[page] {
            open.view.loadAgain(isFresh: isFresh)
            return bringForward(open)
        }
        let view = PageView(address: address, onFinish: { [weak self] in self?.onFinish(page) }, onProblem: onProblem)
        let new = Shown(window: makeWindow(for: page, view), view: view)
        shown[page] = new
        bringForward(new)
    }

    func close(_ page: Page) { shown[page]?.window.close() }

    private func bringForward(_ page: Shown) {
        NSApplication.shared.activate()
        page.window.makeKeyAndOrderFront(nil)
        // The keys belong to the page.
        page.window.makeFirstResponder(page.view.webView)
    }

    private func makeWindow(for page: Page, _ view: PageView) -> NSWindow {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let window = NSWindow(contentRect: screen.insetBy(dx: screen.width * 0.05, dy: screen.height * 0.04),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = page.kind == .check ? "Hidden photos of \(page.period.title)" : "Review \(page.period.title)"
        // The pages are always dark.
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(srgbRed: 0.075, green: 0.075, blue: 0.082, alpha: 1)
        window.minSize = NSSize(width: 820, height: 560)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.contentView = view.webView
        window.setFrameAutosaveName(page.kind.rawValue)
        window.delegate = self
        return window
    }
}

extension PageWindows: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        guard let page = shown.first(where: { $0.value.window === notification.object as? NSWindow })?.key else { return }
        shown.removeValue(forKey: page)?.view.close()
    }
}
