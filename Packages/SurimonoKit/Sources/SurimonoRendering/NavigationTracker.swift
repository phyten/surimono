import Foundation
import WebKit

@MainActor
final class NavigationTracker: NSObject, WKNavigationDelegate {
    enum State: Equatable {
        case loading
        case finished
        case failed(String)
    }

    private(set) var state = State.loading
    /// Why the web content process ended, set once when it does: nothing the session waits for can arrive any more,
    /// and a later navigation callback that sets `state` must not make the session look healthy again.
    private(set) var terminationError: String?
    /// The main document has started to arrive; before that the web view still shows its initial empty page.
    private(set) var hasCommitted = false
    private var isStopped = false
    private var activeNavigation: WKNavigation?
    /// Set for generated pages, which may read any local file so that references such as ../images/ work. Images and
    /// style sheets only draw what they are, but a document shows a file's content: `<iframe>`, `<object>`, `<embed>`
    /// or a `<meta http-equiv="refresh">` in the document's raw HTML could otherwise put an unopened file, such as a
    /// private key, onto the paper. Only this page itself is loaded as a document; no frame loads a local file.
    var generatedPageURL: URL?
    var isDownloadedPage = false
    /// Set for the paginator: the paper is the document as first loaded. A `<meta http-equiv="refresh">` in a page
    /// laid out from memory navigated it to a blank page, which then printed without its text and without an error.
    var keepsFirstDocument = false
    /// Set for a document opened from a file: it may go on to another document within its read access (an
    /// `index.html` that refreshes to `chapter.html`), as it always could. Reloading itself is still refused.
    var followsLocalDocuments = false
    private var allowedDownloadedPage = false
    private var committedLocalPages = Set<String>()
    private var lastCommittedLocalPage: String?
    private var pendingLocalPage: String?
    var pendingLocalDocument: Bool { pendingLocalPage != nil }
    var isOnFirstLocalDocument: Bool { committedLocalPages.count == 1 && !pendingLocalDocument && !stoppedRefreshCycle }
    private(set) var stoppedRefreshCycle = false

    private(set) var localGeneration = 0
    struct PrintDestination: Equatable {
        let url: URL
        let generation: Int
    }
    private var selectedDestination: PrintDestination?

    func selectForPrinting(at url: URL?) throws {
        guard let url else {
            throw WebPaginator.PaginationError.loadFailed(URLError(.resourceUnavailable).localizedDescription)
        }
        selectedDestination = PrintDestination(url: url, generation: localGeneration)
        try checkPrintNavigation(at: url)
    }

    @discardableResult
    func checkPrintNavigation(at url: URL?) throws -> PrintDestination {
        if let terminationError { throw WebPaginator.PaginationError.loadFailed(terminationError) }
        if case .failed(let reason) = state { throw WebPaginator.PaginationError.loadFailed(reason) }
        guard let selectedDestination, hasCommitted, state == .finished, !pendingLocalDocument,
            selectedDestination.generation == localGeneration, let url, Self.page(url).page == lastCommittedLocalPage
        else {
            throw WebPaginator.PaginationError.loadFailed(URLError(.resourceUnavailable).localizedDescription)
        }
        return selectedDestination
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        if selectedDestination != nil, navigationAction.targetFrame?.isMainFrame != false {
            decisionHandler(.cancel)
            return
        }
        if isDownloadedPage || keepsFirstDocument, navigationAction.targetFrame?.isMainFrame != false,
            !staysInDocument(navigationAction, current: webView.url)
        {
            // The paper is the fetched response, even if a script or meta refresh tries to navigate elsewhere.
            guard navigationAction.targetFrame != nil else {
                decisionHandler(.cancel)
                return
            }
            if followsLocalDocuments, !isDownloadedPage, let url = navigationAction.request.url,
                url.isFileURL || url.scheme == LocalResourceSchemeHandler.scheme
            {
                // A custom-scheme request may be offered more than once before it commits. Only a return to a
                // committed page is a cycle. webView.url can already name the provisional destination.
                let destination = Self.page(url).page
                if committedLocalPages.contains(destination) {
                    if destination != lastCommittedLocalPage { stoppedRefreshCycle = true }
                    decisionHandler(.cancel)
                    return
                }
                pendingLocalPage = destination
            } else if allowedDownloadedPage {
                let leaves =
                    followsLocalDocuments && !isDownloadedPage && navigationAction.navigationType != .reload
                    && !Self.isSameDocument(navigationAction.request.url, webView.url)
                guard leaves else {
                    decisionHandler(.cancel)
                    return
                }
            }
            allowedDownloadedPage = true
        }
        decisionHandler(Self.allows(navigationAction, generatedPageURL: generatedPageURL) ? .allow : .cancel)
    }

    /// A jump to an anchor of the committed document: a GET that is not a form submission or reload, to the same
    /// page with another fragment. The paginator let it through before it kept the first document. A refresh to an
    /// anchor is reported as a reload and, in a page laid out from memory, loaded a blank page; a form posted to an
    /// anchor loads a new document.
    private func staysInDocument(_ action: WKNavigationAction, current: URL?) -> Bool {
        guard keepsFirstDocument, !isDownloadedPage, hasCommitted, action.targetFrame != nil else { return false }
        guard ![.reload, .formSubmitted, .formResubmitted].contains(action.navigationType),
            (action.request.httpMethod ?? "GET").uppercased() == "GET"
        else { return false }
        return Self.differsOnlyByFragment(action.request.url, from: current)
    }

    /// The URL without its fragment. A page laid out from memory is `about:blank`, whose fragment WebKit reports
    /// escaped (`about:blank%23b`).
    private static func page(_ url: URL) -> (page: String, fragment: Bool) {
        let string = url.absoluteString
        if let hash = string.firstIndex(of: "#") { return (String(string[..<hash]), true) }
        if url.scheme == "about", let escaped = string.range(of: "%23") {
            return (String(string[..<escaped.lowerBound]), true)
        }
        return (string, false)
    }

    /// Whether the two URLs name the same document, whatever their fragments.
    static func isSameDocument(_ url: URL?, _ current: URL?) -> Bool {
        guard let url, let current else { return url == current }
        return page(url).page == page(current).page
    }

    /// Whether `url` is `current` with another fragment: a navigation that does not load a document.
    static func differsOnlyByFragment(_ url: URL?, from current: URL?) -> Bool {
        guard let url, let current, url.absoluteString != current.absoluteString else { return false }
        return page(url).fragment && isSameDocument(url, current)
    }

    private static func allows(_ action: WKNavigationAction, generatedPageURL: URL?) -> Bool {
        guard let generatedPageURL else { return true }
        let url = action.request.url
        if action.targetFrame?.isMainFrame ?? true {
            return url?.absoluteURL.standardizedFileURL == generatedPageURL.absoluteURL.standardizedFileURL
        }
        return url?.isFileURL != true
    }

    /// Stopping reports the navigation as failed with a cancellation, which is not a failure of the document.
    func finishStopped() {
        isStopped = true
        state = .finished
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        let message =
            terminationError
            ?? NSError(domain: WKError.errorDomain, code: WKError.Code.webContentProcessTerminated.rawValue)
            .localizedDescription
        terminationError = message
        state = .failed(message)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        // A new provisional load after selection invalidates the paper, including after a resource timeout.
        guard !isStopped || selectedDestination != nil else { return }
        isStopped = false
        activeNavigation = navigation
        hasCommitted = false
        state = .loading
    }

    // A cancelled older navigation can fail after the replacement has committed.
    private func accepts(_ navigation: WKNavigation?) -> Bool {
        !isStopped && (activeNavigation == nil || activeNavigation === navigation)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // Even a late commit whose cancellation we otherwise ignore supersedes the selected document.
        guard accepts(navigation) || selectedDestination != nil else { return }
        hasCommitted = true
        if followsLocalDocuments {
            localGeneration += 1
            guard let url = webView.url else {
                lastCommittedLocalPage = nil
                return
            }
            let destination = Self.page(url).page
            committedLocalPages.insert(destination)
            lastCommittedLocalPage = destination
            if destination == pendingLocalPage { pendingLocalPage = nil }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard accepts(navigation) else { return }
        state = .finished
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        guard accepts(navigation) else { return }
        state = .failed(error.localizedDescription)
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error
    ) {
        guard accepts(navigation) else { return }
        state = .failed(error.localizedDescription)
    }
}
