import Foundation
import PDFKit
import SurimonoCore

extension WebPaginator {
    struct HTMLExportRequest {
        let source: Source
        let pageSize: CGSize
        let margins: Margins
        let preparationScript: String
        let title: String
        let richText: Bool
        var generatedOrg = false
        let richTextTypeface: Typeface
        let composition: HTMLComposition?
    }

    struct HTMLExportResult {
        let html: String
        let figures: [RichTextFigure]
        let issues: [PrintIssue]

        /// Preserve the public combined result for existing callers of paginateWithResult.
        @MainActor var paginationResult: Result {
            var result = Result(document: PDFDocument())
            result.issues = issues
            result.exportedHTML = html
            result.richTextFigures = figures
            return result
        }
    }

    /// Keeps page generation and HTML callers separate, while reusing the same session lifetime for now.
    func exportHTML(_ request: HTMLExportRequest) async throws -> HTMLExportResult {
        let result = try await paginateOutput(
            request.source, pageSize: request.pageSize, margins: request.margins, allowsJavaScript: false,
            preparationScript: request.preparationScript, rendersMermaid: true, rendersDiagrams: true,
            exportHTMLTitle: request.title, richText: request.richText, generatedOrg: request.generatedOrg,
            richTextTypeface: request.richTextTypeface,
            htmlComposition: request.composition, composesLaTeXParagraphs: request.composition != nil)
        guard case .html(let html) = result else { throw PaginationError.emptyDocument }
        return html
    }

    struct HTMLExportMode {
        let title: String
        let richText: Bool
        let generatedOrg: Bool
        let typeface: Typeface
        let composition: HTMLComposition?
    }

    /// Serializes the prepared DOM without entering the PDF printing path. The caller owns the shared session.
    func exportPreparedHTML(
        in session: PaginationSession, pageSize: CGSize, margins: Margins, timeout: Duration, printTimeout: Duration,
        mode: HTMLExportMode, composesLatin: Bool
    ) async throws -> HTMLExportResult {
        let adjusted = try await Self.useHorizontalRootForOutput(in: session.webView, timeout: timeout)
        if let htmlComposition = mode.composition {
            if composesLatin {
                try await LaTeXFlowPaginator.installLatinLines(in: session.webView, until: .now + timeout)
            }
            _ = try await LaTeXFlowPaginator.paginate(
                in: session.webView, pageSize: pageSize, margins: margins, timeout: printTimeout,
                htmlComposition: htmlComposition)
            try await Self.waitForResources(in: session.webView, timeout: timeout)
        }
        if mode.richText { try await RichTextGraphics.replace(in: session.webView, until: .now + printTimeout) }
        didStartExporting?(session.webView)
        let exported = try await HTMLExportSerialization.run(
            in: session, title: mode.title, richText: mode.richText, richTextTypeface: mode.typeface,
            composed: mode.composition != nil, generatedOrg: mode.generatedOrg, printTimeout: printTimeout)
        return HTMLExportResult(
            html: exported.html, figures: exported.figures, issues: adjusted ? [Self.verticalWritingIssue] : [])
    }
}
