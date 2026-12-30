import WebKit

/// One of the pages, shown by the app itself. It keeps nothing: no history, no cache and no cookies.
@MainActor
public final class PageView: NSObject {
    /// The page calls this when the user is done with it.
    private static let finished = "finished"

    public let webView: WKWebView
    private let address: URL
    private let onFinish: () -> Void
    private let onProblem: (String) -> Void

    public init(address: URL, onFinish: @escaping () -> Void, onProblem: @escaping (String) -> Void) {
        self.address = address; self.onFinish = onFinish; self.onProblem = onProblem
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        // A video starts when its button is pressed, but has to load first.
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.isElementFullscreenEnabled = true
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.allowsMagnification = true
        webView.navigationDelegate = self
        configuration.userContentController.add(self, name: Self.finished)
        load()
    }

    /// Shows what is saved now.
    public func load() { webView.load(URLRequest(url: address)) }

    /// The user asks for a page that is open already. The page knows whether loading it again would lose something.
    /// - Parameter isFresh: what the page shows can have changed.
    public func loadAgain(isFresh: Bool) {
        webView.evaluateJavaScript("typeof mayReload !== 'function' || mayReload(\(isFresh))") { [weak self] answer, _ in
            if answer as? Bool != false { self?.load() }
        }
    }

    /// The web view holds on to this object until then.
    public func close() {
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        webView.navigationDelegate = nil
        webView.stopLoading()
        webView.removeFromSuperview()
    }

    func isOwn(_ url: URL?) -> Bool {
        url?.scheme == address.scheme && url?.host() == address.host() && url?.port == address.port
    }
}

extension PageView: WKScriptMessageHandler {
    public func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == Self.finished { onFinish() }
    }
}

extension PageView: WKNavigationDelegate {
    /// Nothing but the pages of the app, for example when a file is dropped on the window.
    public func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        isOwn(action.request.url) ? .allow : .cancel
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: Error) {
        // Loading again before it was done is no problem.
        guard (error as? URLError)?.code != .cancelled else { return }
        onProblem("The page could not be opened: \(error.localizedDescription)")
    }

    /// macOS can end the page when memory is short. Only what was not accepted yet is lost.
    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { load() }
}
