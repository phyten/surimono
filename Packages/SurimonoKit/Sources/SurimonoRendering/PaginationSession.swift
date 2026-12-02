import AppKit
import PDFKit
import SurimonoCore
import WebKit
import os

/// Owns the web view, its window, and the temporary files for one pagination, so they outlive the call until the
/// print thread is done with them.
@MainActor
final class PaginationSession {
    /// Lets a test change each new web view before it loads, such as its device scale (restored by the test).
    static var prepareForTesting: (@MainActor (WKWebView) -> Void)?

    let webView: WKWebView
    private let window: NSWindow
    private let navigationTracker = NavigationTracker()
    private let snapshotHandler = SnapshotSchemeHandler()
    private let pageSize: CGSize
    private let margins: WebPaginator.Margins
    private let allowsJavaScript: Bool
    private let printTimeout: Duration
    private let onPrintStart: (WKWebView) -> Void
    private let onPrintFinish: () -> Void
    private let onClose: () -> Void
    let localHandler: LocalResourceSchemeHandler?
    private var temporaryFiles: [URL] = []
    private var printCompletion: PrintCompletion?
    private(set) var isPrinting = false
    private var closeRequested = false
    private var isClosed = false

    var requiresStableDestination: Bool { navigationTracker.followsLocalDocuments }
    var localGeneration: Int { navigationTracker.localGeneration }
    var navigationState: NavigationTracker.State { navigationTracker.state }
    /// Why the page's process ended, once it has.
    var terminationError: String? { navigationTracker.terminationError }
    @discardableResult
    func checkPrintNavigation() throws -> NavigationTracker.PrintDestination? {
        guard requiresStableDestination else { return nil }
        return try navigationTracker.checkPrintNavigation(at: webView.url)
    }
    var hasCommitted: Bool { navigationTracker.hasCommitted }

    /// Gives up on the resources still loading; the document counts as loaded with what has arrived.
    func stopLoadingResources() throws {
        navigationTracker.finishStopped()
        if requiresStableDestination {
            try navigationTracker.selectForPrinting(at: webView.url)
        }
        webView.stopLoading()
    }

    init(
        source: WebPaginator.Source, pageSize: CGSize, margins: WebPaginator.Margins, allowsJavaScript: Bool,
        printsBackgrounds: Bool,
        drawsBackground: Bool = true, printTimeout: Duration, onPrintStart: @escaping (WKWebView) -> Void,
        onPrintFinish: @escaping () -> Void, onClose: @escaping () -> Void
    ) {
        self.pageSize = pageSize
        self.margins = margins
        self.allowsJavaScript = allowsJavaScript
        self.printTimeout = printTimeout
        self.onPrintStart = onPrintStart
        self.onPrintFinish = onPrintFinish
        self.onClose = onClose
        if case .sandboxed(let html, let access, _) = source {
            localHandler = LocalResourceSchemeHandler(access: access, html: html)
        } else {
            localHandler = nil
        }
        let configuration = WKWebViewConfiguration()
        if case .html(_, let base?) = source, !base.isFileURL {
            configuration.websiteDataStore = .nonPersistent()
            navigationTracker.isDownloadedPage = true
        }
        if let localHandler {
            configuration.setURLSchemeHandler(localHandler, forURLScheme: LocalResourceSchemeHandler.scheme)
        }
        configuration.defaultWebpagePreferences.allowsContentJavaScript = allowsJavaScript
        // Incremental rendering is not suppressed: WebKit then draws nothing until the load completes, so a page
        // whose pending resources were given up on would print blank.
        configuration.preferences.shouldPrintBackgrounds = printsBackgrounds
        configuration.setURLSchemeHandler(snapshotHandler, forURLScheme: SnapshotSchemeHandler.scheme)
        let printableWidth = max(pageSize.width - margins.left - margins.right, 72)
        let frame = CGRect(x: 0, y: 0, width: printableWidth, height: pageSize.height)
        webView = WKWebView(frame: frame, configuration: configuration)
        if !drawsBackground { WebPaginator.clearBackground?(webView) }
        Self.prepareForTesting?(webView)
        // WebKit only produces non-blank print output for a view that lives in a window.
        window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = webView
        navigationTracker.keepsFirstDocument = true
        navigationTracker.followsLocalDocuments = WebPaginator.followsOtherDocuments(source)
        webView.navigationDelegate = navigationTracker
    }

    func load(_ source: WebPaginator.Source) throws {
        switch source {
        case .sandboxed(_, let access, _):
            webView.load(URLRequest(url: LocalResourceSchemeHandler.url(for: access.documentURL)))
        case .html(let html, let baseURL?) where baseURL.isFileURL && !allowsJavaScript:
            // loadHTMLString does not grant file read access, so images next to the document would not load.
            // Load a temporary copy instead. Reading is allowed broadly so that references such as ../images/
            // keep working, which is acceptable only because the page cannot run JavaScript to read and send
            // local files, and no other local file is loaded as a document (`generatedPageURL`).
            let url = temporaryURL(extension: "html")
            try Data(WebPaginator.injectingBase(baseURL, into: html).utf8).write(to: url)
            navigationTracker.generatedPageURL = url
            webView.loadFileURL(url, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        case .html(let html, let baseURL):
            // With JavaScript enabled, grant no file access beyond what loadHTMLString allows.
            webView.loadHTMLString(html, baseURL: baseURL)
        case .file(let url, let readAccessURL):
            webView.loadFileURL(url, allowingReadAccessTo: readAccessURL)
        case .snapshot(let html, let directory):
            snapshotHandler.serve(
                WebPaginator.injectingBase(SnapshotSchemeHandler.rootURL, into: html), directory: directory)
            webView.load(URLRequest(url: SnapshotSchemeHandler.pageURL))
        }
    }

    // A zero-delay refresh may have started during the first document's resource wait.
    func waitForLocalDestination(timeout: Duration) async throws {
        let deadline = ContinuousClock.now + timeout
        if let first = webView.url, navigationTracker.isOnFirstLocalDocument {
            // A local load can finish before WebKit offers its zero-delay refresh. Give that navigation
            // a chance to start without issuing it ourselves or waiting on ordinary pages and delayed refreshes.
            let probe = #"""
                const meta = document.querySelector('meta[http-equiv="refresh" i]');
                const match = meta?.content.match(/^\s*0(?:\.0+)?\s*;\s*(?:url\s*=\s*)?(.+?)\s*$/i);
                if (!match) return false;
                const target = new URL(match[1].replace(/^(['"])(.*)\1$/, '$2'), document.baseURI);
                const current = new URL(location.href);
                target.hash = current.hash = '';
                return target.protocol === current.protocol && target.host === current.host && target.href !== current.href;
                """#
            if (try? await webView.evaluateForPrinting(probe, until: deadline)) as? Bool == true {
                do {
                    try await WebPaginator.waitUntil(
                        timeout: min(ContinuousClock.now.duration(to: deadline), .seconds(2))
                    ) {
                        !navigationTracker.isOnFirstLocalDocument || webView.url != first
                            || navigationState != .finished
                    }
                } catch WebPaginator.PaginationError.timedOut {
                    // WebKit may suppress a refresh. Its current, finished document can still print.
                }
            }
        }
        try Task.checkCancellation()
        try await WebPaginator.waitUntil(timeout: ContinuousClock.now.duration(to: deadline)) {
            if case .failed = navigationState { return true }
            return !navigationTracker.pendingLocalDocument && navigationState == .finished
        }
        if case .failed(let reason) = navigationState { throw WebPaginator.PaginationError.loadFailed(reason) }
        try navigationTracker.selectForPrinting(at: webView.url)
    }

    func loadForPrinting(
        _ source: WebPaginator.Source, timeout: Duration,
        expireAfterCommit: (@MainActor (WKWebView) async throws -> Void)?
    ) async throws -> Bool {
        try load(source)
        var expired = false
        do {
            try await WebPaginator.waitUntil(timeout: timeout) {
                navigationState != .loading || navigationTracker.terminationError != nil
                    || (expireAfterCommit != nil && hasCommitted)
            }
        } catch WebPaginator.PaginationError.timedOut {
            expired = true
        }
        if !expired, let expireAfterCommit, hasCommitted, navigationState == .loading,
            navigationTracker.terminationError == nil
        {
            try await expireAfterCommit(webView)
            expired = navigationState == .loading
        }
        if expired {
            // A never-loading resource may hold up a complete, printable document.
            guard hasCommitted else { throw WebPaginator.PaginationError.timedOut }
            let state =
                try await webView.evaluateForPrinting(
                    "return document.readyState", until: .now + min(timeout, .seconds(2))) as? String
            guard state == "complete" || state == "interactive" else { throw WebPaginator.PaginationError.timedOut }
            try stopLoadingResources()
            return true
        }
        if let message = navigationTracker.terminationError { throw WebPaginator.PaginationError.loadFailed(message) }
        if case .failed(let message) = navigationState { throw WebPaginator.PaginationError.loadFailed(message) }
        return false
    }

    /// A timed-out probe can still be drawing. Keep the DOM and the completion delegate intact until it finishes.
    func waitForPendingPrint() async throws {
        let deadline = ContinuousClock.now + printTimeout
        while isPrinting {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw WebPaginator.PaginationError.timedOut }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    /// - Parameter checkingBelowPaper: Whether the document may draw below the paper, so that the pages are cut back
    ///   to the paper only after finding nothing there.
    func printToPDF(
        checkingBelowPaper: Bool, latexMarginInk: Bool = false, footnotePass: WebPaginator.FootnotePass? = nil,
        deadline: ContinuousClock.Instant? = nil
    ) async throws -> Data {
        let deadline = deadline ?? .now + printTimeout
        try checkPrintNavigation()
        let outputURL = temporaryURL(extension: "pdf")
        let printInfo = NSPrintInfo()
        printInfo.paperSize = CGSize(width: pageSize.width, height: pageSize.height + Self.pageHeightAllowance)
        printInfo.topMargin = margins.top
        printInfo.leftMargin = margins.left
        // The allowance goes into the bottom margin, so a document laid out with these margins keeps its height.
        printInfo.bottomMargin = margins.bottom + Self.pageHeightAllowance
        // Only the print asks for the whole column: the layout before it keeps its measure, and the
        // LaTeX margin path below prints the whole paper, where the column edge is not at the cut.
        printInfo.rightMargin = margins.wholeColumn(in: pageSize).right
        if latexMarginInk {
            // NSPrintOperation clips to the printable width before Quartz sees the page. Give the root
            // the horizontal white space instead, so a number outside its pre or a frame on the last
            // fractional pixel can still paint. The text keeps exactly the same physical measure.
            _ = try await webView.evaluateForPrinting(
                """
                if (globalThis.surimonoMarginInk) globalThis.surimonoMarginInk.remove();
                const zoom = parseFloat(getComputedStyle(document.documentElement).zoom) || 1;
                const style = document.createElement('style');
                style.textContent = `@media print { html { box-sizing: border-box !important;
                  padding-left: ${left / zoom}px !important; padding-right: ${right / zoom}px !important; } }`;
                document.head.append(style);
                globalThis.surimonoMarginInk = style;
                """,
                arguments: [
                    "left": margins.left * WebPaginator.printPixelsPerPoint,
                    "right": margins.right * WebPaginator.printPixelsPerPoint,
                ],
                until: deadline)
            printInfo.leftMargin = 0
            printInfo.rightMargin = 0
        }
        // The footnote passes find their notes by WebKit's own destinations and place the notes themselves.
        let linkTargets =
            footnotePass == nil
            ? try await PushedDestinations.targets(in: webView, until: deadline) : PushedDestinations.Targets()
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .automatic
        printInfo.isHorizontallyCentered = false
        printInfo.isVerticallyCentered = false
        printInfo.jobDisposition = .save
        printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = outputURL

        let operation = webView.printOperation(with: printInfo)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        // A separate print thread keeps the main run loop free for WebKit's callbacks.
        operation.canSpawnSeparateThread = true
        var printBounds = webView.bounds
        if latexMarginInk { printBounds.size.width = pageSize.width }
        operation.view?.frame = printBounds

        // The completion keeps this session alive (and the session keeps the completion) until printing ends.
        let completion = PrintCompletion { [self] in printDidFinish() }
        printCompletion = completion
        isPrinting = true
        #if DEBUG
            // Observe the hidden print window itself; the visible document can be on another display.
            if let state = ProcessInfo.processInfo.environment["SURIMONO_SNAPSHOT_STATE"],
                ProcessInfo.processInfo.arguments.contains("-SurimonoExportPath"), let screen = window.screen,
                let display = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            {
                let url = URL(fileURLWithPath: state).deletingLastPathComponent().appendingPathComponent(
                    "layout-screen.json")
                let metadata: [String: Any] = ["displayID": display, "backingScale": screen.backingScaleFactor]
                try? JSONSerialization.data(withJSONObject: metadata, options: .sortedKeys).write(
                    to: url, options: .atomic)
            }
        #endif
        onPrintStart(webView)
        operation.runModal(
            for: window, delegate: completion,
            didRun: #selector(PrintCompletion.printOperationDidRun(_:success:contextInfo:)), contextInfo: nil)

        while completion.result == nil {
            // Cancellation takes precedence over the deadline.
            try Task.checkCancellation()
            if ContinuousClock.now >= deadline { throw WebPaginator.PaginationError.timedOut }
            // A print of a page whose process has ended waits out the whole deadline (a minute or more) without this.
            if let message = navigationTracker.terminationError {
                throw WebPaginator.PaginationError.loadFailed(message)
            }
            // Task.sleep returns immediately once cancelled, which would spin the main thread and starve the
            // completion callback, so pause on the main queue instead.
            await withCheckedContinuation { continuation in
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(10)) { continuation.resume() }
            }
        }
        // The task may have been cancelled while the last pause was in flight.
        try Task.checkCancellation()
        // The process may have ended between the last check and the print's end; its pages would lack their text.
        if let message = navigationTracker.terminationError {
            throw WebPaginator.PaginationError.loadFailed(message)
        }
        guard completion.result == true else { throw WebPaginator.PaginationError.printFailed }
        if latexMarginInk {
            _ = try await webView.evaluateForPrinting(
                "globalThis.surimonoMarginInk.remove(); delete globalThis.surimonoMarginInk;",
                arguments: [:], until: deadline)
        }
        return try await Self.cutToPaper(
            at: outputURL, pageSize: pageSize, checkingBelowPaper: checkingBelowPaper, footnotePass: footnotePass,
            linkTargets: linkTargets)
    }

    /// WebKit cuts the printable height into pages of whole CSS pixels and lets a document's `@page` size and margins
    /// override the print info, so a sheet exactly as tall as its page (A4 is 1122.52 pixels) spilled a sliver onto a
    /// page of its own. Pages are laid out this much taller and then cut back to the paper, keeping their top. In the
    /// measured setup 0.5 pt was rounded back to the standard paper size and 1 pt was enough.
    static let pageHeightAllowance: CGFloat = 2

    /// Cuts the pages back to the paper unless something is drawn in the strip the cut would take off. With the
    /// allowance added to the bottom margin, only a document whose own `@page` margin leaves less than that at the
    /// bottom draws there; its pages keep the strip, and composing fits them onto the paper.
    ///
    /// The cut pages come back as a document read anew: PDFKit keeps reporting some characters of a page whose boxes
    /// were just changed at zero size, which would break finding and selecting text on the paper.
    @concurrent private static func cutToPaper(
        at url: URL, pageSize: CGSize, checkingBelowPaper: Bool, footnotePass: WebPaginator.FootnotePass?,
        linkTargets: PushedDestinations.Targets = .init()
    ) async throws
        -> Data
    {
        guard var bytes = try? Data(contentsOf: url) else { throw WebPaginator.PaginationError.emptyDocument }
        if let footnotePass {
            // Quartz can emit all the references to a named stock destination but omit
            // the destination object. PDFKit discards that shared identity when saving the crop.
            if let recovered = try? FootnotePlacer.recoverStock(in: bytes, expected: footnotePass.stock) {
                bytes = recovered
            }
            try Task.checkCancellation()
        }
        guard let document = PDFDocument(data: bytes), document.pageCount > 0 else {
            throw WebPaginator.PaginationError.emptyDocument
        }
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { continue }
            if checkingBelowPaper, drawsBelowPaper(page, paperHeight: pageSize.height) { return bytes }
            let media = page.bounds(for: .mediaBox)
            let height = min(pageSize.height, media.height)
            let paper = CGRect(x: media.minX, y: media.maxY - height, width: media.width, height: height)
            page.setBounds(paper, for: .mediaBox)
            page.setBounds(paper, for: .cropBox)
        }
        guard let cut = document.dataRepresentation() else { throw WebPaginator.PaginationError.printFailed }
        guard !linkTargets.isEmpty else { return cut }
        do {
            return try PushedDestinations.moving(cut, targets: linkTargets)
        } catch {
            try Task.checkCancellation()
            // Moving the destinations only corrects links; the pages as cut are still the document.
            Logger(subsystem: "app.surimono.Surimono", category: "Pagination")
                .error(
                    "Pushed link destinations were left as printed: \(String(describing: type(of: error)), privacy: .public)"
                )
            return cut
        }
    }

    /// Whether the page draws anything below the paper's height. The strip is rendered on white and any pixel that is
    /// not near-white counts, so text, rules, images and backgrounds all keep the page whole.
    nonisolated static func drawsBelowPaper(_ page: PDFPage, paperHeight: CGFloat) -> Bool {
        let media = page.bounds(for: .mediaBox)
        let stripHeight = media.height - paperHeight
        guard stripHeight > 0 else { return false }
        let scale: CGFloat = 4
        let width = max(1, Int((media.width * scale).rounded(.up)))
        let height = max(1, Int((stripHeight * scale).rounded(.up)))
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
            let data = context.data
        else { return true }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // The box's lower left corner lands on the bitmap's origin, so the bitmap holds the bottom of the page.
        context.scaleBy(x: scale, y: scale)
        page.draw(with: .mediaBox, to: context)
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        for index in stride(from: 0, to: width * height * 4, by: 4)
        where pixels[index] < 250 || pixels[index + 1] < 250 || pixels[index + 2] < 250 {
            return true
        }
        return false
    }

    /// Closes now, or as soon as an in-flight print operation finishes.
    func requestClose() {
        if isPrinting {
            closeRequested = true
        } else {
            close()
        }
    }

    private func printDidFinish() {
        isPrinting = false
        printCompletion = nil
        onPrintFinish()
        if closeRequested { close() }
    }

    private func close() {
        guard !isClosed else { return }
        isClosed = true
        webView.stopLoading()
        webView.navigationDelegate = nil
        window.contentView = nil
        window.close()
        for url in temporaryFiles { try? FileManager.default.removeItem(at: url) }
        temporaryFiles.removeAll()
        onClose()
    }

    private func temporaryURL(extension pathExtension: String) -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "surimono-pagination-\(UUID().uuidString).\(pathExtension)")
        temporaryFiles.append(url)
        return url
    }
}

private final class PrintCompletion: NSObject, @unchecked Sendable {
    // Written on the main queue from the print callback and read on the main actor.
    nonisolated(unsafe) private(set) var result: Bool?
    private let onFinish: @MainActor () -> Void

    init(onFinish: @escaping @MainActor () -> Void) {
        self.onFinish = onFinish
    }

    @objc nonisolated func printOperationDidRun(
        _ printOperation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?
    ) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.result = success
                self.onFinish()
            }
        }
    }
}
