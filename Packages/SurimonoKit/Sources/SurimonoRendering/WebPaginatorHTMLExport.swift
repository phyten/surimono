import Foundation
import SurimonoCore

extension WebPaginator {
    struct HTMLExportRequest {
        let source: Source
        let pageSize: CGSize
        let margins: Margins
        let preparationScript: String
        let title: String
        let richText: Bool
        let richTextTypeface: Typeface
        let composition: HTMLComposition?
    }

    struct HTMLExportResult {
        let html: String
        let figures: [RichTextFigure]
    }

    /// Keeps page generation and HTML callers separate, while reusing the same session lifetime for now.
    func exportHTML(_ request: HTMLExportRequest) async throws -> HTMLExportResult {
        let result = try await paginateWithResult(
            request.source, pageSize: request.pageSize, margins: request.margins, allowsJavaScript: false,
            preparationScript: request.preparationScript, rendersMermaid: true, rendersDiagrams: true,
            exportHTMLTitle: request.title, richText: request.richText, richTextTypeface: request.richTextTypeface,
            htmlComposition: request.composition, composesLaTeXParagraphs: request.composition != nil)
        guard let html = result.exportedHTML else { throw PaginationError.emptyDocument }
        return HTMLExportResult(html: html, figures: result.richTextFigures)
    }
}
