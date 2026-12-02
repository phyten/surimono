import Foundation
import SurimonoCore
import UniformTypeIdentifiers
import WebKit

/// Serializes an already prepared document. Its caller still owns the WebKit session and its lifetime.
@MainActor
enum HTMLExportSerialization {
    struct Output {
        let html: String
        let figures: [RichTextFigure]
    }

    static func run(
        in session: PaginationSession, title: String, richText: Bool, richTextTypeface: Typeface,
        composed: Bool, generatedOrg: Bool, printTimeout: Duration
    ) async throws -> Output {
        let imageURLs =
            try await session.webView.evaluateForPrinting(
                HTMLExporter.imageResourceScript, until: .now + printTimeout) as? [String] ?? []
        var images: [String: String] = [:]
        for address in Set(imageURLs) {
            guard let url = URL(string: address) else { continue }
            let bytes: Data
            let mime: String
            if let handler = session.localHandler, url.scheme == LocalResourceSchemeHandler.scheme {
                let resource = try handler.resource(at: url)
                bytes = resource.data
                mime = resource.mimeType
            } else if url.isFileURL, session.localHandler == nil {
                bytes = try Data(contentsOf: url)
                mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            } else {
                continue
            }
            images[address] = "data:" + mime + ";base64," + bytes.base64EncodedString()
        }
        let copiesTypeface = richText && richTextTypeface == .latex
        let bundledFonts = copiesTypeface ? ThemeFonts.textFamilies : []
        let serialized =
            try await session.webView.evaluateForPrinting(
                HTMLExporter.serializationScript,
                arguments: [
                    "title": title, "embeddedImages": images, "richText": richText,
                    "systemFonts": richText ? RichTextExport.systemFonts + bundledFonts : [],
                    "copiesTypeface": copiesTypeface, "composedHTML": composed, "generatedOrg": generatedOrg,
                    "pasteCSS": RichTextExport.styleSheet + (copiesTypeface ? "\n" + ThemeFonts.textFaces : ""),
                ],
                // Given the print's time: the export takes the place of the print.
                until: .now + printTimeout)
        try session.checkPrintNavigation()
        if richText, let fields = serialized as? [String: Any], let html = fields["html"] as? String,
            let figures = fields["figures"] as? [[String: Any]]
        {
            return .init(html: html, figures: try figures.map { try RichTextFigure(fields: $0) })
        } else if let html = serialized as? String {
            return .init(html: html, figures: [])
        } else {
            throw WebPaginator.PaginationError.emptyDocument
        }
    }
}
