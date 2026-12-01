import OSLog
import ObjectiveC
import PDFKit

/// Keeps the CoreGraphics document behind a page alive for as long as the page lives, when the page leaves the
/// temporary PDFDocument it was drawn into. A PDFPage keeps its CGPDFPage, but not the CGPDFDocument behind it. Once
/// that temporary document was freed, PDFKit's accessibility (VoiceOver, apps that read the screen) read the page's
/// tagged structure through the freed document and crashed inside CoreGraphics; optimized builds crashed every time.
/// The page holds the CGPDFDocument rather than the PDFDocument, which holds its pages and would never be freed.
@MainActor
public enum StandalonePage {
    // Safe: an immutable address used only as an association key, never dereferenced.
    nonisolated(unsafe) fileprivate static let documentKey = UnsafeRawPointer(
        UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1))

    /// Sequoia can return a PDFSelection with no pages for a range on a page inserted into an
    /// in-memory document. Reopen the finished page tree once, after all links and boxes are installed.
    static func selectableDocument(_ assembled: PDFDocument) -> PDFDocument? {
        if #available(macOS 26, *) { return assembled }
        return reopened(assembled, from: assembled.dataRepresentation())
    }

    static func binderForDisplay(_ assembled: PDFDocument, boundLinks: ReadingPDFNavigation.PageLinks) async throws
        -> PDFDocument
    {
        if assembled.binderNavigation == nil, !boundLinks.isEmpty {
            assembled.binderNavigation = .bound(boundLinks)
        }
        // XYZ can be installed in memory. PDFKit cannot author a Fit view from a point and zoom.
        if #available(macOS 26, *) {
            let needsFitView = assembled.boundLinkRecords.values.contains { links in
                links.values.contains { $0.action.target?.mode != "XYZ" }
            }
            if !needsFitView { return assembled }
        }
        return try await reopenBinder(assembled)
    }

    static func reopenBinder(_ assembled: PDFDocument) async throws -> PDFDocument {
        // PDFKit can move a copied page's origin without adjusting the coordinates of links into it.
        do {
            let data = try await ReadingPDFExporter.data(from: assembled)
            if let copy = reopened(assembled, from: data) { return copy }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Display can still use PDFKit's native result when unrelated navigation is unreadable.
        }
        try Task.checkCancellation()
        Logger(subsystem: "app.surimono.Surimono", category: "Binder")
            .warning("Navigation verification failed while reopening a binder for display. Using the native PDF.")
        let display: PDFDocument
        if let copy = reopened(assembled, from: assembled.dataRepresentation()) {
            display = copy
        } else if #available(macOS 26, *) {
            display = assembled
        } else {
            throw DocumentRenderer.RenderingError.invalidPDF
        }
        display.binderNavigation = .displayFallback
        return display
    }

    private static func reopened(_ assembled: PDFDocument, from data: Data?) -> PDFDocument? {
        guard let data, let copy = PDFDocument(data: data), copy.pageCount == assembled.pageCount else { return nil }
        copy.inheritDisplayFallback(from: assembled)
        SourcePaperText.include(assembled, in: copy, startingAt: 0)
        return copy
    }

    /// A copy of `page` for another document. A page without annotations is copied natively, and that copy shares its
    /// page dictionary with `page`: whatever is set on it (its boxes, say) is saved with `page`'s document too. Such a
    /// copy is never edited; a page to change is taken from a document of its own.
    public static func copy(of page: PDFPage) -> PDFPage? {
        if !page.annotations.isEmpty || hasStoredAnnotations(page) {
            return independentCopy(of: page)
        }
        guard let copy = page.copy() as? PDFPage else { return nil }
        retainSources(of: page, on: copy)
        return copy
    }

    static func hasStoredAnnotations(_ page: PDFPage) -> Bool {
        guard let dict = page.pageRef?.dictionary else { return false }
        var array: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(dict, "Annots", &array), let array else { return false }
        return CGPDFArrayGetCount(array) > 0
    }

    // Never edit a native page copy's annotations: its /Annots can still belong to the source.
    // A single-page serialization can move the media origin. Callers rebind internal targets
    // on their completed page tree; preserve live annotations if the native write omitted any.
    static func independentCopy(of page: PDFPage) -> PDFPage? {
        guard let data = page.dataRepresentation, let copy = first(of: data) else { return nil }
        retainSources(of: page, on: copy)
        let annotations = page.annotations
        if copy.annotations.count != annotations.count {
            let before = page.bounds(for: .mediaBox).origin
            let after = copy.bounds(for: .mediaBox).origin
            for old in copy.annotations { copy.removeAnnotation(old) }
            for original in annotations {
                guard let annotation = original.copy() as? PDFAnnotation else { return nil }
                annotation.bounds = original.bounds.offsetBy(dx: after.x - before.x, dy: after.y - before.y)
                copy.addAnnotation(annotation)
            }
        }
        return copy
    }

    // An annotation's appearance can still refer to the document before the page was redrawn. Keeping only
    // pageRef.document loses that owner on the next copy, so carry the full set through every composition.
    static func retainSources(of source: PDFPage, on target: PDFPage) {
        var documents = objc_getAssociatedObject(target, documentKey) as? [CGPDFDocument] ?? []
        for document in sources(of: source) + [target.pageRef?.document].compactMap({ $0 }) {
            if !documents.contains(where: { $0 === document }) { documents.append(document) }
        }
        objc_setAssociatedObject(target, documentKey, documents, .OBJC_ASSOCIATION_RETAIN)
    }

    /// Every CoreGraphics document drawing `page` can read: its own and the ones it inherited from earlier copies.
    fileprivate static func sources(of page: PDFPage) -> [CGPDFDocument] {
        let inherited = objc_getAssociatedObject(page, documentKey) as? [CGPDFDocument] ?? []
        return inherited + [page.pageRef?.document].compactMap { $0 }
    }

    public static func first(of data: Data) -> PDFPage? {
        guard let document = PDFDocument(data: data) else { return nil }
        return first(of: document)
    }

    public static func first(of document: PDFDocument) -> PDFPage? {
        guard let page = document.page(at: 0) else { return nil }
        retainSources(of: page, on: page)
        return withExtendedLifetime(document) { page }
    }
}

/// Drawing a PDF page into a context that keeps the page's CoreGraphics documents for as long as the context lives.
///
/// A PDF context does not copy a drawn page at once. Some of the page's resources, such as a soft mask inside a
/// tiling pattern, are replayed from the source document when the page is finished: at `endPDFPage`, or at
/// `closePDF` for a page left open. The context does not retain that document, so a source freed earlier is read
/// after it was freed; exporting a paper whose figure had such a pattern crashed in `pdf_softmask_draw_softmask`.
/// Only the replay at the page's end was observed. Nothing shows that every OS and resource is done with the source
/// after `endPDFPage`, so the documents are conservatively kept until the context is released. Every page drawn
/// into a PDF context goes through these methods. A bitmap context draws at once and keeps nothing.
extension CGContext {
    /// `drawPDFPage(_:)`, keeping the page's document until this context is freed.
    func drawPDFPageKeepingSource(_ page: CGPDFPage) {
        keepSources(page.document.map { [$0] } ?? [])
        drawPDFPage(page)
    }

    /// `PDFPage.draw(with:to:)`, keeping the page's documents, inherited ones included, until this context is freed.
    @MainActor func draw(_ page: PDFPage, with box: PDFDisplayBox) {
        keepSources(StandalonePage.sources(of: page))
        page.draw(with: box, to: self)
    }

    private func keepSources(_ documents: [CGPDFDocument]) {
        guard !documents.isEmpty else { return }
        let kept: KeptSources
        if let existing = objc_getAssociatedObject(self, StandalonePage.documentKey) as? KeptSources {
            kept = existing
        } else {
            kept = KeptSources()
            objc_setAssociatedObject(self, StandalonePage.documentKey, kept, .OBJC_ASSOCIATION_RETAIN)
        }
        for document in documents { kept.documents[ObjectIdentifier(document)] = document }
    }
}

/// One context's documents. A context is drawn into by one caller at a time, which is the only one mutating this.
private final class KeptSources {
    var documents: [ObjectIdentifier: CGPDFDocument] = [:]
}
