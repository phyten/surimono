import AppKit
import PDFKit
import SurimonoCore
import SurimonoFormats
import WebKit
import os

/// Lays out HTML in an off-screen WKWebView and prints it into a paginated PDF.
@MainActor
public final class WebPaginator: NSObject {
    /// Whether the paper may go on to another document: only a document opened from a file, never generated HTML,
    /// a live page's copy or a page from memory.
    static func followsOtherDocuments(_ source: Source) -> Bool {
        switch source {
        case .file: true
        case .sandboxed(_, _, let follows): follows
        case .html, .snapshot: false
        }
    }

    public enum Source: Sendable {
        case html(String, baseURL: URL?)
        /// A page read through the sandbox's resource handler. `followsOtherDocuments` is decided from the original
        /// document before it became this source: an opened HTML file may go on to another document within its
        /// access, as it always could; HTML generated from Markdown and the other formats never does.
        case sandboxed(String?, access: LocalResourceAccess, followsOtherDocuments: Bool = false)
        case file(URL, readAccessURL: URL)
        /// A copy of a live page, which may read the files under its document's directory and no others.
        case snapshot(String, directory: URL)
    }

    public struct Margins: Sendable, Equatable {
        public var top: CGFloat
        public var left: CGFloat
        public var bottom: CGFloat
        public var right: CGFloat

        public init(top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {
            self.top = top
            self.left = left
            self.bottom = bottom
            self.right = right
        }

        public init(_ margins: PageMargins) {
            func points(_ millimeters: Double) -> CGFloat { CGFloat(millimeters * 72 / 25.4) }
            self.init(
                top: points(margins.top), left: points(margins.left), bottom: points(margins.bottom),
                right: points(margins.right))
        }

        public static func uniform(millimeters: Double) -> Margins { Margins(.uniform(millimeters)) }

        /// These margins with the text column brought down to a whole number of points.
        ///
        /// WebKit's printing view cuts the page rect back to whole points and keeps the left edge, so a rule
        /// on the last fraction of a point of the column is not drawn. The fraction joins the right margin
        /// instead. The column stays a hundredth above the whole point, so single-precision arithmetic in
        /// WebKit cannot land just under it; a column that is already there is left as it is. A page without
        /// a right margin has no column edge to save, and narrowing it would only shrink a full-bleed page.
        ///
        /// Only for the margins handed to the print: code that measures or places things before printing
        /// keeps the margins it was given.
        func wholeColumn(in pageSize: CGSize) -> Margins {
            guard right > 0 else { return self }
            let column = pageSize.width - left - right
            let whole = (column - 0.005).rounded(.down) + 0.01
            guard whole > 0, whole < column else { return self }
            var result = self
            result.right += column - whole
            return result
        }

        /// The margins of a left-hand page, whose outer side is on the left.
        public var mirrored: Margins { Margins(top: top, left: right, bottom: bottom, right: left) }
    }

    public enum PaginationError: Error, Equatable {
        case loadFailed(String)
        case timedOut
        case printFailed
        case emptyDocument
    }

    public struct FootnotePass: Sendable {
        struct Note: Sendable, Equatable {
            let references: Int
            let reservesRoom: Bool
        }
        let measuresOnly: Bool
        let stock: [Note]
    }

    @MainActor
    public struct Result {
        public fileprivate(set) var document: PDFDocument
        public let preparationResult: String?
        /// The document's own `@page` rules with a size, read before the preparation script ran; empty unless asked.
        public let pageRules: [PageRule]
        public var requiredFolderAccess: URL?
        public var issues: [PrintIssue] = []
        public var exportedHTML: String?
        /// The committed local document whose generation was verified before returning these pages.
        var printDestination: NavigationTracker.PrintDestination?
        var diagramPass: DiagramGeometry.Pass?
        var blockMatches = BlockBreakMatches()
        var diagrams: [RenderedDiagram] = []
        var richTextFigures: [RichTextFigure] = []
        /// What the renderer added to the pages of a text and read from it.
        var finishing = FinishedPages()
        var drawingBytes: Data?
        /// The reservation pass measures WebKit's native stock destinations, even if
        /// reading navigation replaced or removed a reference in the reader's copy.
        var footnoteLayout: PDFDocument?
        var fragmentAnchors: [String: PrintedFragmentLinks.Region] = [:]
        /// The LaTeX compositor's anchors. PDFKit may extract the columns out of order.
        var flowAnchors: [String: LaTeXFlowPaginator.Anchor] = [:]
        /// The blocks of each page the LaTeX compositor laid out in columns, in reading order.
        var flowRegions: [Int: [ReadingRegion]] = [:]
        var contentsRows: [[PrintedFragmentLinks.Region]] = []

        public init(
            document: PDFDocument, preparationResult: String? = nil, pageRules: [PageRule] = [],
            requiredFolderAccess: URL? = nil
        ) {
            self.requiredFolderAccess = requiredFolderAccess
            self.document = document
            self.preparationResult = preparationResult
            self.pageRules = pageRules
        }
    }

    /// Upper bound for the print step, which normally finishes in well under a second.
    var printTimeout: Duration?
    var flowEvaluator: LaTeXFlowPaginator.Evaluator?
    var inspectFlowPlan: LaTeXFlowPaginator.PlanObserver?
    // Test clients opt into paragraph text only when comparing the corpus or checking PDF output.
    var collectsLatinLineDiagnostics = false
    var collectsLatinBoxDiagnostics = false
    private(set) var latinLineRoute: String?
    private(set) var latinLinePasses: [String] = []
    private(set) var latinLineDiagnostics: String?

    /// Sessions whose web view and temporary files have not been released yet (observed by tests).
    private(set) var openSessionCount = 0
    /// Number of print operations started (observed by tests).
    private(set) var printStartCount = 0
    /// Whether the heading passes correct the pages or only measure them (the corpus harness measures).
    var headingKeepMode = HeadingKeepPasses.Mode.correct
    var collectsHeadingKeepDetails = false
    /// The limits the heading passes decide by, and a way for tests to make one of their steps fail.
    var headingKeepLimits = HeadingKeep.Limits()
    var headingKeepFault: (@MainActor (HeadingKeepPasses.Step) throws -> Void)?
    /// What the heading passes did, one entry for each pagination that ran them (observed by tests).
    private(set) var headingKeepReports: [HeadingKeepPasses.Report] = []
    /// The deadline handed to each native print, nil where the print took its own (observed by tests).
    private(set) var printDeadlines: [ContinuousClock.Instant?] = []
    /// Test hooks that make the order of events around printing deterministic.
    // Tests can deliver the navigation deadline once a committed document reaches a particular parser state.
    var expireNavigationAfterCommit: (@MainActor (WKWebView) async throws -> Void)?
    var didStartWaitingForResources: (@MainActor () -> Void)?
    var didFinishPrinting: (@MainActor () -> Void)?
    /// Lets layout tests read the prepared DOM before starting the native print operation.
    var inspectPrintLayout: (@MainActor (WKWebView) async -> Void)?
    /// Receives the web view of a session as it starts to print (a test ends that page's process there).
    var didStartPrinting: (@MainActor (WKWebView) -> Void)?
    /// Receives the web view of a session as it starts to serialize an HTML export (a test ends its process there).
    var didStartExporting: (@MainActor (WKWebView) -> Void)?
    /// Receives whether the document may draw below the paper (observed by tests).
    var didCheckPageRules: (@MainActor (Bool) -> Void)?

    /// One retained world: a world made by each `.world(name:)` call can be released between calls, which drops the
    /// globals a library loaded in one preparation call leaves for the next.
    static let preparationWorld = WKContentWorld.world(name: "surimono")

    /// Observed by tests to keep documents without diagrams free of the library load.
    private(set) var mermaidLoadCount = 0

    public override init() {}

    /// CSS pixels to a point of the printed page. WebKit lays a page out 1.25 times as wide as its paper and shrinks
    /// it to fit (a page wider than that shrinks further).
    public static let printPixelsPerPoint = 1.25

    // Only the distribution app may opt into platform-specific background removal.
    public static var clearBackground: (@MainActor (WKWebView) -> Void)?
    public static var drawsClearPages: Bool { clearBackground != nil }

    /// Keep one small SVG per hit. Embed the binary font programs only for the formula being exported.
    public static func exportSVG(_ graphic: RenderedDiagram) -> String {
        guard graphic.formulaSource != nil, let end = graphic.svg.range(of: "</title>") else { return graphic.svg }
        let css = MathRenderer.fontFaces(for: String(graphic.svg[end.upperBound...]))
        var svg = graphic.svg
        svg.insert(contentsOf: "<style>\(css)</style>", at: end.upperBound)
        if let root = svg.range(of: "<svg ") {
            svg.insert(
                contentsOf: "width=\"\(graphic.pointSize.width)pt\" height=\"\(graphic.pointSize.height)pt\" ",
                at: root.upperBound)
        }
        return svg
    }

    /// Load the SVG as an image so its text is rasterized at export scale on a plain white background.
    public static func diagramPNG(_ diagram: RenderedDiagram) async throws -> Data {
        let size = diagram.pointSize
        var scale: CGFloat = 3
        if diagram.formulaSource != nil, size.height > 0 {
            scale = max(3, min(96 / size.height, 12000 / max(size.width, size.height)))
        }
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
            (size.width * scale).rounded(.up) * (size.height * scale).rounded(.up) <= 12_000 * 12_000
        else { throw PaginationError.emptyDocument }
        let svg = exportSVG(diagram)
        let html: String
        let prepare: String
        var arguments: [String: Any] = [:]
        if #unavailable(macOS 26), diagram.formulaSource != nil {
            // SVG image.decode() does not wait for fonts inside the image. Keep the formula
            // in the document's font set so that Sequoia paints the same faces as the PDF.
            html = """
                <!doctype html><meta http-equiv="Content-Security-Policy" content="default-src 'none'; font-src data:; style-src 'unsafe-inline'">
                <style>*{margin:0}body{background:white}body>svg{display:block;width:\(size.width)px;height:\(size.height)px}</style><body></body>
                """
            arguments["svg"] = svg
            prepare = """
                const root = new DOMParser().parseFromString(svg, 'image/svg+xml').documentElement;
                if (root.localName !== 'svg') return false;
                document.body.append(document.importNode(root, true));
                document.body.getBoundingClientRect();
                await Promise.all([...document.fonts].map(font => font.load()));
                await document.fonts.ready;
                return true;
                """
        } else {
            let image = Data(svg.utf8).base64EncodedString()
            html = """
                <!doctype html><meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; font-src data:; style-src 'unsafe-inline'">
                <style>*{margin:0}body{background:white}img{display:block;width:\(size.width)px;height:\(size.height)px}</style>
                <img src="data:image/svg+xml;base64,\(image)">
                """
            prepare = "const image = document.images[0]; await image.decode(); return image.naturalWidth > 0;"
        }
        let source = Source.html(html, baseURL: nil)
        let session = PaginationSession(
            source: source, pageSize: size, margins: .uniform(millimeters: 0), allowsJavaScript: false,
            printsBackgrounds: true, printTimeout: .seconds(15), onPrintStart: { _ in }, onPrintFinish: {}, onClose: {})
        defer { session.requestClose() }
        try session.load(source)
        try await waitUntil(timeout: .seconds(15)) {
            session.navigationState != .loading || session.terminationError != nil
        }
        if let message = session.terminationError { throw PaginationError.loadFailed(message) }
        guard session.navigationState == .finished,
            try await session.webView.evaluateForPrinting(
                prepare, arguments: arguments, until: .now + .seconds(15)) as? Bool == true
        else { throw PaginationError.emptyDocument }
        try Task.checkCancellation()
        let bounds = CGRect(origin: .zero, size: size)
        return try await WebGraphicSnapshot(requestedScale: scale).png(
            in: session.webView, viewport: bounds, document: bounds, until: .now + .seconds(15))
    }

    public func paginate(
        _ source: Source, pageSize: CGSize, margins: Margins, allowsJavaScript: Bool,
        printsBackgrounds: Bool = true, preparationScript: String? = nil, timeout: Duration? = nil
    ) async throws -> PDFDocument {
        try await paginateWithResult(
            source, pageSize: pageSize, margins: margins, allowsJavaScript: allowsJavaScript,
            printsBackgrounds: printsBackgrounds, preparationScript: preparationScript, timeout: timeout
        ).document
    }

    public struct HTMLComposition: Sendable {
        var versoShift: CGFloat
        var rightBound: Bool
    }

    /// Returns the preparation script's string result together with the PDF made from that same DOM.
    /// - Parameters:
    ///   - readsPageRules: Whether to read the document's `@page` rules into the result.
    ///   - drawsBackground: Whether WebKit's white goes under a page without a background of its own; false leaves
    ///     such a page clear where `drawsClearPages` allows it.
    public func paginateWithResult(
        _ source: Source, pageSize: CGSize, margins: Margins, allowsJavaScript: Bool,
        printsBackgrounds: Bool = true, preparationScript: String? = nil, readsPageRules: Bool = false,
        drawsBackground: Bool = true, blockBreaks: PageBreakRules? = nil, fitsTables: Bool = false,
        rendersMermaid: Bool = false,
        rendersDiagrams: Bool = false,
        collectsDiagrams: Bool = false, indexesFormulas: Bool = false, exportHTMLTitle: String? = nil,
        richText: Bool = false,
        richTextTypeface: Typeface = .style, htmlComposition: HTMLComposition? = nil,
        latexPageNumbers: LaTeXPageNumbers? = nil, restartsAfterTitle: Bool = false,
        composesLaTeXParagraphs: Bool = false, latexFlow: Bool = false, latexMarginInk: Bool = false,
        checksVerticalLaTeXInk: Bool = false,
        verticalBooklet: Bool = false, verticalTextScale: Double = 1, flow: PrintFlow = .horizontal,
        contentsHeadingIDs: [String] = [], footnotePass: FootnotePass? = nil,
        keepsHeadingsWithText: Bool = false, timeout: Duration? = nil
    ) async throws -> Result {
        try await paginateOutput(
            source, pageSize: pageSize, margins: margins, allowsJavaScript: allowsJavaScript,
            printsBackgrounds: printsBackgrounds, preparationScript: preparationScript, readsPageRules: readsPageRules,
            drawsBackground: drawsBackground,
            blockBreaks: blockBreaks.map { BlockPaginationPlan(rules: $0, scope: nil, overrides: [:]) },
            fitsTables: fitsTables,
            rendersMermaid: rendersMermaid,
            rendersDiagrams: rendersDiagrams, collectsDiagrams: collectsDiagrams, indexesFormulas: indexesFormulas,
            exportHTMLTitle: exportHTMLTitle, richText: richText, richTextTypeface: richTextTypeface,
            htmlComposition: htmlComposition, latexPageNumbers: latexPageNumbers,
            restartsAfterTitle: restartsAfterTitle,
            composesLaTeXParagraphs: composesLaTeXParagraphs, latexFlow: latexFlow, latexMarginInk: latexMarginInk,
            checksVerticalLaTeXInk: checksVerticalLaTeXInk, verticalBooklet: verticalBooklet,
            verticalTextScale: verticalTextScale, flow: flow, contentsHeadingIDs: contentsHeadingIDs,
            footnotePass: footnotePass, keepsHeadingsWithText: keepsHeadingsWithText, timeout: timeout
        ).result
    }

    enum PaginationOutput {
        case pdf(Result)
        case html(HTMLExportResult)

        @MainActor var result: Result {
            switch self {
            case .pdf(let result): result
            case .html(let result): result.paginationResult
            }
        }
    }

    func paginateOutput(
        _ source: Source, pageSize: CGSize, margins: Margins, allowsJavaScript: Bool,
        printsBackgrounds: Bool = true, preparationScript: String? = nil, readsPageRules: Bool = false,
        drawsBackground: Bool = true, blockBreaks: BlockPaginationPlan? = nil, fitsTables: Bool = false,
        rendersMermaid: Bool = false,
        rendersDiagrams: Bool = false,
        collectsDiagrams: Bool = false, indexesFormulas: Bool = false, exportHTMLTitle: String? = nil,
        richText: Bool = false, generatedOrg: Bool = false,
        richTextTypeface: Typeface = .style, htmlComposition: HTMLComposition? = nil,
        latexPageNumbers: LaTeXPageNumbers? = nil, restartsAfterTitle: Bool = false,
        composesLaTeXParagraphs: Bool = false, latexFlow: Bool = false, latexMarginInk: Bool = false,
        checksVerticalLaTeXInk: Bool = false,
        verticalBooklet: Bool = false, verticalTextScale: Double = 1, flow: PrintFlow = .horizontal,
        contentsHeadingIDs: [String] = [], footnotePass: FootnotePass? = nil,
        keepsHeadingsWithText: Bool = false, timeout: Duration? = nil
    ) async throws -> PaginationOutput {
        let htmlExport = exportHTMLTitle.map {
            HTMLExportMode(
                title: $0, richText: richText, generatedOrg: generatedOrg, typeface: richTextTypeface,
                composition: htmlComposition)
        }
        let bytes: Int
        let features: LaTeXHTMLFeatures
        latinLineRoute = nil
        latinLinePasses.removeAll()
        latinLineDiagnostics = nil
        switch source {
        case .html(let html, _), .snapshot(let html, _), .sandboxed(.some(let html), _, _):
            bytes = html.utf8.count
            features = .detect(
                in: html, latexFlow: latexFlow, composesLaTeXParagraphs: composesLaTeXParagraphs,
                flow: flow, allowsJavaScript: allowsJavaScript)
        case .file(let url, _):
            bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            features = .inactive
        case .sandboxed(nil, let access, _):
            bytes = (try? access.documentURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            features = .inactive
        }
        let composesLatin = features.composesLatin
        let timeout = timeout ?? PageLayoutLimits.timeout(bytes: bytes, baseSeconds: 15)
        let printTimeout = printTimeout ?? PageLayoutLimits.timeout(bytes: bytes, baseSeconds: 60)
        openSessionCount += 1
        let session = PaginationSession(
            source: source, pageSize: pageSize, margins: margins, allowsJavaScript: allowsJavaScript,
            printsBackgrounds: printsBackgrounds, drawsBackground: drawsBackground, printTimeout: printTimeout,
            onPrintStart: { [weak self] webView in
                self?.printStartCount += 1
                self?.didStartPrinting?(webView)
            },
            onPrintFinish: { [weak self] in self?.didFinishPrinting?() },
            onClose: { [weak self] in self?.openSessionCount -= 1 })
        // Closing is deferred to the print completion while the print thread still uses the session.
        defer { session.requestClose() }

        if htmlExport != nil {
            let rules = try await WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: "SurimonoOfflineExport",
                encodedContentRuleList: #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}}]"#)
            guard let rules else { throw PaginationError.loadFailed("Offline export is unavailable.") }
            session.webView.configuration.userContentController.add(rules)
        }
        let stoppedResources: Bool
        do {
            stoppedResources = try await session.loadForPrinting(
                source, timeout: timeout, expireAfterCommit: expireNavigationAfterCommit)
        } catch {
            return .pdf(try await retrySingleColumn(after: error, usedFlow: latexFlow))
        }
        try await waitForCommittedResources(in: session, stoppedResources: stoppedResources, timeout: timeout)
        let preparedDOM: PreparedDOM
        do {
            preparedDOM = try await prepareDOM(
                in: session, pageSize: pageSize, margins: margins, timeout: timeout,
                options: DOMPreparation(
                    script: preparationScript, readsPageRules: readsPageRules, fitsTables: fitsTables,
                    rendersMermaid: rendersMermaid, rendersDiagrams: rendersDiagrams,
                    collectsDiagrams: collectsDiagrams,
                    splitsDiagrams: flow == .horizontal && !latexFlow && htmlExport == nil && !richText,
                    keepsHeadingsWithText: keepsHeadingsWithText, defersMarks: checksVerticalLaTeXInk || latexFlow))
        } catch {
            return .pdf(try await retrySingleColumn(after: error, usedFlow: latexFlow))
        }
        try Task.checkCancellation()
        if htmlExport == nil {
            // After the preparation, which reads the images' own pixel sizes (graphicx trims). HTML export and rich
            // text keep the original bytes.
            do {
                try await LargeImages.reduce(
                    in: session.webView, handler: session.localHandler, until: .now + timeout)
            } catch {
                // The originals stay; printing them is what happened before.
                try Task.checkCancellation()
            }
        }
        if let htmlExport {
            let exported = try await exportPreparedHTML(
                in: session, pageSize: pageSize, margins: margins, timeout: timeout, printTimeout: printTimeout,
                mode: htmlExport, composesLatin: composesLatin)
            return .html(exported)
        }
        let pageRules = preparedDOM.pageRules
        let preparationResult = preparedDOM.scriptResult
        let indexToken = UUID().uuidString
        func installFormulaIndex() async throws {
            guard let url = Bundle.module.url(forResource: "formula-index", withExtension: "js") else {
                throw PaginationError.loadFailed("formula-index")
            }
            let script = try String(contentsOf: url, encoding: .utf8)
            _ = try await session.webView.evaluateForPrinting(
                DiagramGeometry.placeAnchors + "\n" + LaTeXGraphicPreparation.glyphInk + "\n" + script,
                arguments: ["token": indexToken], until: .now + timeout)
        }
        func formulaPass(_ document: PDFDocument) async throws -> DiagramGeometry.Pass {
            guard
                let json = try await runPreparationScript(
                    "return JSON.stringify(surimonoFormulaIndex.sources)", in: session.webView, timeout: timeout)
            else { throw PaginationError.printFailed }
            let sources = try JSONDecoder().decode([DiagramGeometry.Source].self, from: Data(json.utf8))
            return .init(document: document, sources: sources, token: indexToken)
        }
        func openPrinted(_ bytes: Data) throws -> PDFDocument {
            guard let document = PDFDocument(data: bytes), document.pageCount > 0 else {
                throw PaginationError.emptyDocument
            }
            return document
        }
        // Snapshot only the committed page that produced the finished PDF. A late error
        // or a missing reply can discard navigation without invalidating the printed pages.
        func applyLinks(
            bytes: Data, to result: inout Result, bindsLinks: Bool = true,
            verticalLayout: PrintedFragmentLinks.VerticalLayout? = nil
        ) async throws {
            result.printDestination = try session.checkPrintNavigation()
            try Task.checkCancellation()
            // The measurement pass consumes only native stock annotations. No user-facing
            // links leave this pass, so it needs neither DOM matching nor URL restoration.
            guard footnotePass?.measuresOnly != true else { return }
            let view = session.webView
            let media = view.mediaType
            let snapshot: PrintedFragmentLinks?
            do {
                if flow == .horizontal { view.mediaType = "print" }
                defer { if flow == .horizontal { view.mediaType = media } }
                snapshot = try await PrintedFragmentLinks.measure(
                    in: view, source: source, vertical: flow == .vertical, headingIDs: contentsHeadingIDs)
            }
            if (try? session.checkPrintNavigation()) == result.printDestination,
                let navigation = try await snapshot?.resolve(
                    in: bytes, bindsLinks: bindsLinks, verticalLayout: verticalLayout)
            {
                if let reopened = navigation.reopened {
                    if footnotePass != nil { result.footnoteLayout = result.document }
                    result.document = reopened.document
                    result.drawingBytes = navigation.bytes
                }
                result.fragmentAnchors = navigation.anchors
                result.contentsRows = navigation.rows
            }
            try Task.checkCancellation()
            if session.localHandler != nil { LocalResourceSchemeHandler.restoreFileLinks(in: result.document) }
        }
        if flow == .vertical {
            if indexesFormulas { try await installFormulaIndex() }
            var layout = PrintedFragmentLinks.VerticalLayout()
            let webView = session.webView
            var blockMatches = BlockBreakMatches()
            if let blockBreaks {
                blockMatches = try await LongBlockPagination.prepareVertical(
                    in: webView, plan: blockBreaks, deadline: .now + timeout)
            }
            // The contents' page fields must be in the strip before it is measured. Their numbers fit in the
            // room the fields reserve, so filling them after the cuts are known leaves every line in place.
            var installation: LaTeXPageReferences.Installation?
            if let latexPageNumbers {
                let json = try await runPreparationScript(
                    LaTeXPageReferences.install(
                        token: UUID().uuidString, runningMarks: latexPageNumbers.needsRunningMarks,
                        classPlain: latexPageNumbers.usesClassPlain),
                    in: webView, timeout: timeout)
                installation = json.flatMap {
                    try? JSONDecoder().decode(LaTeXPageReferences.Installation.self, from: Data($0.utf8))
                }
            }
            let measured = LaTeXPageReferences.VerticalMeasurement()
            let resolvePages = installation.flatMap { installation in
                latexPageNumbers.map {
                    measured.resolver(
                        $0, installation: installation, restartsAfterTitle: restartsAfterTitle, in: webView)
                }
            }
            let printed = try await VerticalPaginator.data(
                in: webView, pageSize: pageSize, margins: margins, timeout: printTimeout,
                booklet: verticalBooklet, textScale: verticalTextScale, recordSlice: { layout.record($0, $1) },
                beforeCapture: resolvePages)
            let document = try openPrinted(printed)
            try session.checkPrintNavigation()
            var result = Result(
                document: document, preparationResult: preparationResult, pageRules: pageRules,
                requiredFolderAccess: session.localHandler?.requiredFolderAccess)
            result.blockMatches = blockMatches
            result.finishing.latexPages = measured.pages
            if measured.incomplete { result.issues.append(.unresolvedLaTeXPages) }
            if indexesFormulas {
                result.diagramPass = try await formulaPass(document)
            } else if collectsDiagrams {
                if let json = try? await runPreparationScript(
                    DiagramGeometry.anchors(printWidth: nil, token: ""),
                    in: webView, timeout: timeout),
                    let sources = try? JSONDecoder().decode([DiagramGeometry.Source].self, from: Data(json.utf8))
                {
                    result.diagrams = try DiagramGeometry.vertical(sources, layout: layout)
                }
                try Task.checkCancellation()
            }
            try await applyLinks(bytes: printed, to: &result, verticalLayout: layout)
            return .pdf(result)
        }
        // Only a document with `@page` rules can set margins of its own and so draw below the paper; an unknown
        // answer counts as yes.
        let mayDrawBelowPaper: Bool
        do {
            mayDrawBelowPaper =
                try await runPreparationScript(Self.pageRuleProbe, in: session.webView, timeout: timeout) != "false"
        } catch PaginationError.timedOut {
            mayDrawBelowPaper = true
        }
        didCheckPageRules?(mayDrawBelowPaper)
        if composesLatin {
            try await LaTeXFlowPaginator.installLatinLines(
                in: session.webView, diagnostics: collectsLatinLineDiagnostics, boxes: collectsLatinBoxDiagnostics,
                until: .now + timeout)
        }
        if collectsLatinLineDiagnostics && collectsLatinBoxDiagnostics {
            _ = try await session.webView.evaluateForPrinting(
                "globalThis.surimonoCollectJapaneseBoxes = true", until: .now + timeout)
        }
        var capturesLaTeXFlow = latexFlow
        // Page references, their reflow, and the final capture share one print budget.
        var layoutDeadline = ContinuousClock.now + printTimeout
        func remaining() -> Duration { ContinuousClock.now.duration(to: layoutDeadline) }
        func recordLines(final: Bool) async throws {
            guard collectsLatinLineDiagnostics else { return }
            let route = capturesLaTeXFlow ? "flow" : "native"
            latinLineRoute = route
            guard composesLatin || collectsLatinBoxDiagnostics else { return }
            let script = """
                const report = globalThis.surimonoLatinLast;
                const japanese = globalThis.surimonoJapaneseBoxes;
                if (!report && !japanese) return null;
                const summary = report ?? {qualifying:0, composed:0, fallbacks:0, paragraphs:[], hasLatinDiagnostics:false};
                return JSON.stringify({...summary, ...(japanese ? {japanese} : {}), route:'\(route)', final:\(final)});
                """
            guard let record = try await runPreparationScript(script, in: session.webView, timeout: timeout) else {
                if !composesLatin { return }
                throw PaginationError.printFailed
            }
            latinLinePasses.append(record)
            if final { latinLineDiagnostics = record }
        }
        /// - Parameter sharesDeadline: Whether the print runs within `layoutDeadline` with the prints before it, as the
        ///   page-reference prints and the heading prints do, rather than with a time of its own.
        // Where the column compositor placed each heading of the last flow print.
        var flowAnchors: [String: LaTeXFlowPaginator.Anchor] = [:]
        var flowRegions: [Int: [ReadingRegion]] = [:]
        func pageDataForPass(indexFormulas: Bool = false, sharesDeadline: Bool = false) async throws -> Data {
            guard capturesLaTeXFlow else {
                if composesLatin {
                    let width = (pageSize.width - margins.left - margins.right) * Self.printPixelsPerPoint
                    try await LaTeXFlowPaginator.prepareNativeLines(
                        in: session.webView, width: width, until: layoutDeadline)
                }
                if indexFormulas {
                    let width = (pageSize.width - margins.left - margins.right) * Self.printPixelsPerPoint
                    let media = session.webView.mediaType
                    session.webView.mediaType = "print"
                    defer { session.webView.mediaType = media }
                    _ = try await session.webView.evaluateForPrinting(
                        """
                        const root = document.documentElement;
                        const prior = root.style.cssText;
                        try {
                            root.style.width = width / (parseFloat(getComputedStyle(root).zoom) || 1) + 'px';
                            await document.fonts.ready;
                            surimonoFormulaIndex.native();
                        } finally { root.style.cssText = prior; }
                        """, arguments: ["width": width], until: layoutDeadline)
                }
                let deadline = latexPageNumbers != nil || sharesDeadline ? layoutDeadline : nil
                printDeadlines.append(deadline)
                let data = try await session.printToPDF(
                    checkingBelowPaper: mayDrawBelowPaper, latexMarginInk: latexMarginInk, footnotePass: footnotePass,
                    deadline: deadline)
                if composesLatin {
                    _ = try await session.webView.evaluateForPrinting("surimonoRestoreLatin()", until: layoutDeadline)
                }
                return data
            }
            let pass = try await LaTeXFlowPaginator.paginate(
                in: session.webView, pageSize: pageSize, margins: margins, timeout: remaining(),
                scriptTimeout: timeout, evaluator: flowEvaluator, inspectPlan: inspectFlowPlan)
            flowAnchors = pass.anchors
            flowRegions = pass.regions
            // Open the compositor's bytes directly so links retain their final page references.
            guard let data = pass.data else { throw PaginationError.emptyDocument }
            return data
        }
        func printHorizontal() async throws -> Result {
            if fitsTables {
                // Keep the staging view at the same CSS width as the native print. If cells wrap in the
                // narrower view between passes, WebKit can leave space from that pagination in a moved row.
                let printed = margins.wholeColumn(in: pageSize)
                let column = floor(pageSize.width - printed.left - printed.right)
                let width = column * Self.printPixelsPerPoint
                if width.isFinite, width > session.webView.bounds.width {
                    session.webView.frame.size.width = width
                }
            }
            if checksVerticalLaTeXInk || latexFlow {
                let width = (pageSize.width - margins.left - margins.right) * Self.printPixelsPerPoint
                // Failure of the ink measurement also needs a fresh single-column DOM.
                capturesLaTeXFlow = true
                let protrudes = try await LaTeXFlowPaginator.markVerticalInk(
                    in: session.webView, width: width, until: min(layoutDeadline, .now + timeout))
                capturesLaTeXFlow = latexFlow || protrudes
            }
            if checksVerticalLaTeXInk && !capturesLaTeXFlow && preparationScript != nil {
                _ = try await runPreparationScript(
                    "globalThis.surimonoFlowMarks?.(); delete globalThis.surimonoFlowMarks; delete globalThis.surimonoDefersMarks;",
                    in: session.webView, timeout: timeout)
            }
            let adjusted = try await Self.useHorizontalRootForOutput(in: session.webView, timeout: timeout)
            try Task.checkCancellation()
            // Only WebKit's own pagination leaves headings apart; the LaTeX compositor keeps them itself, and the
            // footnote measuring pass is read for its notes only.
            func headingPasses() -> HeadingKeepPasses? {
                guard keepsHeadingsWithText, !capturesLaTeXFlow, footnotePass?.measuresOnly != true else { return nil }
                var passes = HeadingKeepPasses(
                    view: session.webView, mode: headingKeepMode,
                    textArea: CGRect(
                        x: margins.left, y: margins.bottom, width: pageSize.width - margins.left - margins.right,
                        height: pageSize.height - margins.top - margins.bottom), deadline: layoutDeadline,
                    limits: headingKeepLimits)
                passes.collectsDetails = collectsHeadingKeepDetails
                passes.fault = headingKeepFault
                return passes
            }
            var blockMatches = BlockBreakMatches()
            if let blockBreaks {
                let started = ContinuousClock.now
                let probeDeadline = layoutDeadline
                blockMatches = try await LongBlockPagination.prepare(
                    in: session, size: pageSize, margins: margins, plan: blockBreaks, latexFlow: capturesLaTeXFlow,
                    deadline: probeDeadline
                ) { firstProbe in
                    func printProbe() async throws -> Data {
                        try await session.printToPDF(checkingBelowPaper: false, deadline: probeDeadline)
                    }
                    // A heading moved to the following paper changes the available space for all later fragments.
                    // Settle those original headings before measuring the first cut. The final heading pass also
                    // sees the repeated table headers and the actual fragments returned to the reader.
                    if firstProbe, headingKeepMode == .correct, var beforeCuts = headingPasses() {
                        let data = try await beforeCuts.run { _ in try await printProbe() }
                        if beforeCuts.report.failed || !beforeCuts.report.breaks.isEmpty {
                            // Install the breaks of the selected PDF, even if a later correction failed.
                            // The final heading pass owns a different set after the fragments change the groups.
                            try await session.waitForPendingPrint()
                            guard
                                try await HeadingKeepProbe.apply(
                                    beforeCuts.report.breaks, in: session.webView, forBlockCuts: true,
                                    until: .now + .seconds(3))
                            else { throw PaginationError.printFailed }
                        }
                        return data
                    }
                    return try await printProbe()
                }
                // Optional block probes must not spend the budget for the document itself.
                layoutDeadline += ContinuousClock.now - started
            }
            var headings = headingPasses()
            defer { if let report = headings?.report { headingKeepReports.append(report) } }
            var headingsSettledWithReferences = false
            var texPages: [LaTeXPageReferences.Page] = []
            var incompleteReferences = false
            if features.nativeBreaks && !capturesLaTeXFlow {
                let media = session.webView.mediaType
                session.webView.mediaType = "print"
                defer { session.webView.mediaType = media }
                _ = try await runPreparationScript(
                    LaTeXPageReferences.coalesceNativeBreaks, in: session.webView, timeout: timeout)
            }
            if let latexPageNumbers {
                var measuringColumns = false
                do {
                    let token = UUID().uuidString
                    let webView = session.webView
                    let json = try await runPreparationScript(
                        LaTeXPageReferences.install(
                            token: token, runningMarks: latexPageNumbers.needsRunningMarks,
                            classPlain: latexPageNumbers.usesClassPlain,
                            nativePrint: !capturesLaTeXFlow),
                        in: webView, timeout: min(timeout, remaining()))
                    let installation = json.flatMap {
                        try? JSONDecoder().decode(LaTeXPageReferences.Installation.self, from: Data($0.utf8))
                    }
                    guard let installation else { throw PaginationError.printFailed }
                    incompleteReferences = installation.missing != 0
                    let targets = installation.targets
                    if !targets.isEmpty {
                        var previous: [String: String] = [:]
                        var previousScores: [LaTeXPageReferences.ExamScore] = []
                        var previousLocations: [Int: Int] = [:]
                        // Filling a reference can rewrap a line. Measure at most twice, always delivering a clean final PDF.
                        // A heading moved to the next page changes the pages as well: its break is decided on the same
                        // print as the references, and buys one more measurement so that no reference is left stale.
                        var passes = 2
                        var pass = 0
                        // The references measured on each print, by the heading breaks it was made with, so that the
                        // headings can go back to an earlier print together with the references that belong to it.
                        var candidates: [Set<Int>: LaTeXPageReferences.Candidate] = [:]
                        // Once the headings go back to an earlier print, its breaks stay; the references may still
                        // be measured once more.
                        var headingsFrozen = false
                        var passTime = Duration.zero
                        measuring: while pass < passes {
                            defer { pass += 1 }
                            var headingMoved = false
                            var headingObservation: HeadingKeepProbe.Observation?
                            let printStarted = ContinuousClock.now
                            let locations: [Int: Int]
                            let count: Int
                            var blankPages: Set<Int> = []
                            var emptyBlankPages: Set<Int> = []
                            if capturesLaTeXFlow {
                                measuringColumns = true
                                let pass = try await LaTeXFlowPaginator.paginate(
                                    in: webView, pageSize: pageSize,
                                    margins: margins, timeout: remaining(), referencesOnly: true,
                                    scriptTimeout: timeout, evaluator: flowEvaluator)
                                measuringColumns = false
                                locations = pass.locations
                                count = pass.pageCount
                                blankPages = pass.blankPages
                                emptyBlankPages = pass.emptyBlankPages
                            } else {
                                let data = try await pageDataForPass()
                                passTime = ContinuousClock.now - printStarted
                                guard let measured = PDFDocument(data: data) else {
                                    throw PaginationError.emptyDocument
                                }
                                locations = LaTeXPageReferences.locations(
                                    in: measured, token: token, count: targets.count)
                                count = measured.pageCount
                                if var keeping = headings, !headingsFrozen {
                                    headingObservation = try await keeping.observe(data, recollect: true)
                                    headings = keeping
                                }
                            }
                            try await recordLines(final: false)
                            incompleteReferences =
                                installation.missing != 0 || targets.indices.contains { locations[$0] == nil }
                            let map = LaTeXPageReferences.map(
                                latexPageNumbers, targets: targets,
                                locations: locations, pageCount: count, restartsAfterTitle: restartsAfterTitle,
                                blankPages: blankPages, emptyBlankPages: emptyBlankPages)
                            texPages = map.pages
                            if var keeping = headings, let observation = headingObservation {
                                candidates[keeping.planner.forced] = .init(
                                    references: map.references, scores: map.examScores, locations: locations,
                                    pages: map.pages)
                                // Another heading print must leave time for it, one more measurement of the
                                // references after going back, and the final print.
                                let last = pass == passes - 1 && passes > 2
                                let decision = try await keeping.decide(
                                    after: observation, mayPrint: !last && remaining() > passTime * 3)
                                headings = keeping
                                switch decision {
                                case .print?:
                                    headingMoved = true
                                    if pass == passes - 1 { passes += 1 }
                                case .reuse(let breaks)?:
                                    // Back to an earlier print: its breaks are in the DOM again, and so are the
                                    // references measured on it.
                                    guard let candidate = candidates[breaks] else { throw PaginationError.printFailed }
                                    texPages = candidate.pages
                                    incompleteReferences =
                                        installation.missing != 0
                                        || targets.indices.contains { candidate.locations[$0] == nil }
                                    let layout = try await runPreparationScript(
                                        try LaTeXPageReferences.fill(
                                            candidate.references, physicalPages: candidate.locations,
                                            examScores: candidate.scores), in: webView,
                                        timeout: min(timeout, remaining()))
                                    guard let layout else { throw PaginationError.printFailed }
                                    if layout == "stable" { break measuring }
                                    // The values filled in can rewrap a line and move what they point to: measure the
                                    // references once more with these breaks.
                                    headingsFrozen = true
                                    previous = candidate.references
                                    previousScores = candidate.scores
                                    previousLocations = candidate.locations
                                    passes = max(passes, pass + 2)
                                    continue measuring
                                default: break
                                }
                            }
                            if map.references == previous && map.examScores == previousScores
                                && locations == previousLocations && !headingMoved
                            {
                                break
                            }
                            previousLocations = locations
                            previousScores = map.examScores
                            previous = map.references
                            let layout = try await runPreparationScript(
                                try LaTeXPageReferences.fill(
                                    previous, physicalPages: locations, examScores: previousScores), in: webView,
                                timeout: min(timeout, remaining()))
                            guard layout != nil else { throw PaginationError.printFailed }
                            if layout == "stable" && !capturesLaTeXFlow && !headingMoved { break }
                        }
                        headingsSettledWithReferences = headings != nil
                    }
                    guard
                        try await runPreparationScript(
                            LaTeXPageReferences.removeProbes, in: webView, timeout: min(timeout, remaining()))
                            == "clean"
                    else { throw PaginationError.printFailed }
                } catch {
                    try Task.checkCancellation()
                    // Native pagination can still resolve the same anchors when only column measurement failed.
                    if error is CancellationError || measuringColumns { throw error }
                    throw LaTeXPageReferences.MeasurementFailed()
                }
            }
            if indexesFormulas { try await installFormulaIndex() }
            if let inspectPrintLayout {
                let webView = session.webView
                let media = webView.mediaType
                webView.mediaType = "print"
                await inspectPrintLayout(webView)
                webView.mediaType = media
            }
            let printed: Data
            if var keeping = headings, !headingsSettledWithReferences {
                printed = try await keeping.run { first in
                    // The formula anchors stay in the DOM after the first print and move with their formulas.
                    try await pageDataForPass(indexFormulas: first && indexesFormulas, sharesDeadline: true)
                }
                headings = keeping
            } else {
                printed = try await pageDataForPass(indexFormulas: indexesFormulas)
                // The breaks were settled together with the references; this print is only read.
                if var keeping = headings {
                    _ = try await keeping.observe(printed, recollect: true)
                    headings = keeping
                }
            }
            try await recordLines(final: true)
            let document = try openPrinted(printed)
            var result = Result(
                document: document,
                preparationResult: preparationResult, pageRules: pageRules,
                requiredFolderAccess: session.localHandler?.requiredFolderAccess)
            result.blockMatches = blockMatches
            if capturesLaTeXFlow {
                result.flowAnchors = flowAnchors
                result.flowRegions = flowRegions
            }
            // A preamble-only exam header can use final totals without any body destination to measure.
            if texPages.isEmpty, let state = latexPageNumbers, state.needsExamTotals || state.usesJournalFurniture {
                texPages =
                    LaTeXPageReferences.map(
                        state, targets: [], locations: [:], pageCount: document.pageCount,
                        restartsAfterTitle: false
                    ).pages
            }
            result.finishing.latexPages = texPages
            result.drawingBytes = printed
            if adjusted { result.issues = [Self.verticalWritingIssue] }
            if incompleteReferences { result.issues.append(.unresolvedLaTeXPages) }
            if indexesFormulas {
                result.diagramPass = try await formulaPass(document)
            } else if collectsDiagrams, headings?.domMatchesPrint != false {
                // After a failed heading correction the DOM may hold other breaks than the pages returned, and its
                // geometry would not be theirs.
                // Keep the finished PDF untouched even if measurement fails or a theme styles the extra anchors.
                do {
                    let token = UUID().uuidString
                    let width = (pageSize.width - margins.left - margins.right) * Self.printPixelsPerPoint
                    let webView = session.webView
                    // All document resources have already been drawn. Measurement must not fetch another one,
                    // including a URL selected by an author stylesheet when the temporary anchors are inserted.
                    let controller = webView.configuration.userContentController
                    let rules = try await MermaidScript.measurementRules()
                    // The anchors remain in this private DOM until teardown. Keep the filter on this
                    // session's controller while media is restored and pending WebKit callbacks finish.
                    controller.add(rules)
                    let previousMedia = webView.mediaType
                    webView.mediaType = "print"
                    defer { webView.mediaType = previousMedia }
                    if let json = try await runPreparationScript(
                        DiagramGeometry.anchors(printWidth: width, token: token), in: webView, timeout: timeout),
                        let sources = try? JSONDecoder().decode([DiagramGeometry.Source].self, from: Data(json.utf8)),
                        !sources.isEmpty
                    {
                        let geometryData = try await pageDataForPass()
                        if let geometry = PDFDocument(data: geometryData), geometry.pageCount == document.pageCount {
                            result.diagramPass = .init(document: geometry, sources: sources, token: token)
                        }
                    }
                } catch {
                    try Task.checkCancellation()
                }
            }
            // The flow compositor already binds the links in its slices.
            try await applyLinks(bytes: printed, to: &result, bindsLinks: !capturesLaTeXFlow)
            return result
        }
        do {
            return .pdf(try await printHorizontal())
        } catch {
            return .pdf(try await retrySingleColumn(after: error, usedFlow: capturesLaTeXFlow))
        }

        func retrySingleColumn(after error: any Error, usedFlow: Bool) async throws -> Result {
            try Task.checkCancellation()
            if error is CancellationError || features.requiresProofLines || htmlComposition != nil { throw error }
            let lostReferences = error is LaTeXPageReferences.MeasurementFailed
            guard usedFlow || lostReferences else { throw error }
            // Why a LaTeX page layout fell back to one column, without anything of the document's text.
            Logger(subsystem: "app.surimono.Surimono", category: "Pagination")
                .notice(
                    "LaTeX layout fell back to one column: \(String(describing: type(of: error)), privacy: .public)"
                )
            // Discard this DOM even after a timeout: a late WebKit callback may still hold its measurement tree.
            session.requestClose()
            let cleanPreparation =
                lostReferences
                ? "{\n" + LaTeXPageReferences.prepareFields + "\n}\n" + (preparationScript ?? "") : preparationScript
            var fallback = try await paginateOutput(
                source, pageSize: pageSize, margins: margins,
                allowsJavaScript: allowsJavaScript, printsBackgrounds: printsBackgrounds,
                preparationScript: cleanPreparation,
                readsPageRules: readsPageRules, drawsBackground: drawsBackground, blockBreaks: blockBreaks,
                fitsTables: fitsTables,
                rendersMermaid: rendersMermaid,
                rendersDiagrams: rendersDiagrams, collectsDiagrams: collectsDiagrams, indexesFormulas: indexesFormulas,
                latexPageNumbers: lostReferences ? nil : latexPageNumbers,
                restartsAfterTitle: restartsAfterTitle, composesLaTeXParagraphs: composesLatin,
                latexMarginInk: latexMarginInk, contentsHeadingIDs: contentsHeadingIDs, footnotePass: footnotePass,
                keepsHeadingsWithText: keepsHeadingsWithText, timeout: timeout
            ).result
            if lostReferences { fallback.issues.append(.unresolvedLaTeXPages) }
            if usedFlow {
                fallback.issues.append(
                    PrintIssue(
                        id: "latex-flow-fallback", kind: .latex,
                        detail: "LaTeX page layout could not be completed. Printed in one column with endnotes."))
            }
            return fallback
        }
    }

    static let verticalWritingIssue = PrintIssue(id: "vertical-writing", kind: .verticalWriting, detail: "")

    static func useHorizontalRootForOutput(in webView: WKWebView, timeout: Duration) async throws -> Bool {
        let adjusted = try await useHorizontalRoot(in: webView, timeout: timeout)
        // A root can be horizontal on screen and vertical only when AppKit starts drawing.
        let media = webView.mediaType
        webView.mediaType = "print"
        defer { webView.mediaType = media }
        let adjustedForPrint = try await useHorizontalRoot(in: webView, timeout: timeout)
        return adjusted || adjustedForPrint
    }

    /// WebKit's printing view crashes on a vertical root. Nested writing modes are safe.
    static func useHorizontalRoot(in webView: WKWebView, timeout: Duration = .seconds(15)) async throws -> Bool {
        let script = """
            const roots = [document.documentElement, document.body].filter(Boolean);
            const horizontal = element => {
              const style = getComputedStyle(element);
              return (style.writingMode || style.webkitWritingMode) === 'horizontal-tb';
            };
            if (roots.every(horizontal)) return false;
            for (const root of roots) root.style.setProperty('writing-mode', 'horizontal-tb', 'important');
            if (roots.every(horizontal)) return true;
            """
        guard
            let adjusted = try await webView.evaluateForPrinting(script, until: .now + timeout) as? Bool
        else { throw PaginationError.printFailed }
        return adjusted
    }

    /// Returns "true" when a style sheet of the document, including those a script adopted, has an `@page` rule or
    /// cannot be read, and "false" otherwise.
    static let pageRuleProbe = """
        const hasPageRule = list => Array.from(list || []).some(rule => {
          if (rule.type === CSSRule.PAGE_RULE) return true;
          try { if (rule.styleSheet && hasPageRule(rule.styleSheet.cssRules)) return true; } catch (_) { return true; }
          try { return hasPageRule(rule.cssRules); } catch (_) { return false; }
        });
        const sheets = Array.from(document.styleSheets).concat(Array.from(document.adoptedStyleSheets || []));
        return String(sheets.some(sheet => {
          try { return hasPageRule(sheet.cssRules); } catch (_) { return true; }
        }));
        """

    /// Waits for the page's images and fonts, but prints what has loaded once the timeout passes.
    static func waitForResources(in webView: WKWebView, timeout: Duration) async throws {
        let script = """
            if (document.readyState !== 'complete') {
              await new Promise(resolve => window.addEventListener('load', resolve, { once: true }));
            }
            if (document.fonts && document.fonts.ready) { await document.fonts.ready; }
            await Promise.all(Array.from(document.images).filter(image => !image.complete).map(image =>
              new Promise(resolve => {
                image.addEventListener('load', resolve, { once: true });
                image.addEventListener('error', resolve, { once: true });
              })));
            return true;
            """
        do {
            _ = try await webView.evaluateForPrinting(script, world: .defaultClient, until: .now + timeout)
        } catch {
            // Missing resources and WebKit evaluation errors have always allowed a best-effort print.
            try Task.checkCancellation()
        }
    }

    func prepareMermaid(in webView: WKWebView, count: Int, timeout: Duration) async throws {
        do {
            // The document's own resources have loaded. Diagram-generated resources must never use the network.
            try await MermaidScript.preventResourceLoads(in: webView)
            guard let library = MermaidScript.library else {
                _ = try await runPreparationScript(MermaidScript.fallback, in: webView, timeout: timeout)
                return
            }
            mermaidLoadCount += 1
            guard
                try await runPreparationScript(
                    MermaidScript.loading(library), in: webView, timeout: timeout) == "function"
            else { throw PaginationError.timedOut }
            let budget = MermaidScript.budgetMilliseconds(count: count)
            _ = try await runPreparationScript(
                MermaidScript.rendering(budgetMilliseconds: budget), in: webView, timeout: .milliseconds(budget + 2000))
        } catch {
            try Task.checkCancellation()
            _ = try await runPreparationScript(MermaidScript.fallback, in: webView, timeout: timeout)
        }
    }

    func runPreparationScript(_ script: String, in webView: WKWebView, timeout: Duration) async throws
        -> String?
    {
        do {
            return try await webView.evaluateForPrinting(script, until: .now + timeout) as? String
        } catch PaginationError.timedOut {
            throw PaginationError.timedOut
        } catch {
            // A failing cleanup script must not block printing.
            try Task.checkCancellation()
            return nil
        }
    }

    static func waitUntil(timeout: Duration, _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + timeout
        while !condition() {
            if ContinuousClock.now >= deadline { throw PaginationError.timedOut }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Returns HTML whose relative URLs resolve against `baseURL`. The first `<base href>` in a document decides
    /// its base URL, so this inserts one at the start of the head. A `<base href>` the document already has is
    /// resolved against `baseURL` first, so it keeps its meaning after the HTML moves to a temporary file.
    static func injectingBase(_ baseURL: URL, into html: String) -> String {
        var base = baseURL
        var isDirectory: ObjCBool = false
        if !base.absoluteString.hasSuffix("/"),
            FileManager.default.fileExists(atPath: base.path, isDirectory: &isDirectory), isDirectory.boolValue
        {
            base = URL(fileURLWithPath: base.path, isDirectory: true)
        }
        if let existing = firstBaseHref(in: html), let resolved = URL(string: existing, relativeTo: base) {
            base = resolved.absoluteURL
        }
        let href = base.absoluteString.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        let tag = "<base href=\"\(href)\">"
        // Right after the doctype, the element becomes the first child of the head without switching the
        // document into quirks mode. Leading whitespace and comments may precede the doctype.
        var index = html.startIndex
        while true {
            while index < html.endIndex, html[index].isWhitespace || html[index] == "\u{FEFF}" {
                index = html.index(after: index)
            }
            guard html[index...].hasPrefix("<!--"), let end = html.range(of: "-->", range: index..<html.endIndex)
            else { break }
            index = end.upperBound
        }
        if html[index...].prefix(9).lowercased() == "<!doctype", let end = html[index...].firstIndex(of: ">") {
            index = html.index(after: end)
        }
        return String(html[..<index]) + tag + String(html[index...])
    }

    /// The `href` of the first real `<base>` element, ignoring comments and the contents of scripts and styles.
    private static func firstBaseHref(in html: String) -> String? {
        var index = html.startIndex
        while let start = html[index...].firstIndex(of: "<") {
            let tail = html[start...]
            if tail.hasPrefix("<!--") {
                guard let end = tail.range(of: "-->") else { return nil }
                index = end.upperBound
                continue
            }
            let closing = tail.hasPrefix("</")
            let name = tail.dropFirst(closing ? 2 : 1).prefix { $0.isLetter || $0.isNumber || "-:".contains($0) }
                .lowercased()
            if (!closing && name == "body") || (closing && name == "head") { return nil }
            var end = html.index(after: start)
            var quote: Character?
            while end < html.endIndex {
                let character = html[end]
                html.formIndex(after: &end)
                if let open = quote {
                    if character == open { quote = nil }
                } else if character == "\"" || character == "'" {
                    quote = character
                } else if character == ">" {
                    break
                }
            }
            index = end
            if closing { continue }
            if name == "base", let href = baseHref(in: String(html[start..<end])) { return href }
            if name == "script" || name == "style" {
                // Raw text can contain a literal '<body>' or '<base>'; resume at its closing tag.
                let closingTag = "</" + name
                while let next = html[index...].firstIndex(of: "<") {
                    let candidate = html[next...].prefix(closingTag.count)
                    index = candidate.endIndex
                    if candidate.lowercased() == closingTag,
                        let boundary = html[index...].first, boundary == ">" || boundary.isWhitespace
                    {
                        index = next
                        break
                    }
                    index = html.index(after: next)
                }
            }
        }
        return nil
    }

    private static func baseHref(in visible: String) -> String? {
        let pattern = #"<base\b[^>]*?\bhref\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
            let match = regex.firstMatch(in: visible, range: NSRange(visible.startIndex..., in: visible))
        else { return nil }
        for group in 1...3 {
            if let range = Range(match.range(at: group), in: visible) {
                return decodingCharacterReferences(String(visible[range]))
            }
        }
        return nil
    }

    /// Decodes the character references that can appear in an attribute value, such as `&amp;` and `&#38;`.
    /// Unknown named references are kept as written.
    static func decodingCharacterReferences(_ value: String) -> String {
        guard value.contains("&") else { return value }
        let named: [String: String] = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'"]
        guard let regex = try? NSRegularExpression(pattern: #"&(#[0-9]+|#[xX][0-9a-fA-F]+|[A-Za-z]+);"#) else {
            return value
        }
        var result = ""
        var last = value.startIndex
        for match in regex.matches(in: value, range: NSRange(value.startIndex..., in: value)) {
            guard let whole = Range(match.range, in: value), let nameRange = Range(match.range(at: 1), in: value)
            else { continue }
            let name = value[nameRange]
            let replacement: String? =
                if name.hasPrefix("#x") || name.hasPrefix("#X") {
                    UInt32(name.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String($0) }
                } else if name.hasPrefix("#") {
                    UInt32(name.dropFirst()).flatMap(Unicode.Scalar.init).map { String($0) }
                } else {
                    named[String(name)]
                }
            result += value[last..<whole.lowerBound]
            result += replacement ?? String(value[whole])
            last = whole.upperBound
        }
        return result + value[last...]
    }
}
