import Foundation
import PDFKit
import SurimonoCore

/// Assembles prepared children in binder coordinates. Requests, caches and asynchronous work stay in DocumentRenderer.
@MainActor
enum BinderPageAssembler {
    struct Output {
        var boundLinks: ReadingPDFNavigation.PageLinks = [:]
        let document = PDFDocument()
        var hasFormulas = false
        var documents: [URL: PDFDocument] = [:]
        var instructions: [URL: MemberInstructions] = [:]
        var pageStarts: [URL: Int] = [:]
        var pageSizes: [CGSize] = []
        var unreadable: [URL] = []
        var issues: [PrintIssue] = []
        var requiredFolderAccess: URL?
        var blankPages: Set<Int> = []
        var blockMatches = BlockBreakMatches()
        var diagrams: [RenderedDiagram] = []
    }

    /// A copied link can lose its target page on insertion. Resolve it in this occurrence of the child,
    /// even when the binder contains several copies of the same document.
    private static func bindLinks(
        from child: PDFDocument, to pages: [PDFPage], in binder: PDFDocument,
        dictionaries: ReadingPDFNavigation.PageLinks, offset: Int, bound: inout ReadingPDFNavigation.PageLinks
    ) {
        let inheritedLinks = child.boundLinkRecords
        for (index, page) in pages.enumerated() {
            guard let source = child.page(at: index) else { continue }
            // PDFKit may insert a Popup next to a copied Text annotation.
            let originals = source.annotations.enumerated().filter { $0.element.type == "Link" }
            let copies = page.annotations.enumerated().filter { $0.element.type == "Link" }
            let sourceOrigin = source.bounds(for: .mediaBox).origin
            let placedOrigin = page.bounds(for: .mediaBox).origin
            for ((sourceSlot, original), (copySlot, copy)) in zip(originals, copies) {
                let bounds = original.bounds.offsetBy(
                    dx: placedOrigin.x - sourceOrigin.x, dy: placedOrigin.y - sourceOrigin.y)
                guard ReadingPDFNavigation.sameBounds(bounds, copy.bounds) else { continue }
                let action = original.action
                let goTo = action as? PDFActionGoTo
                guard action == nil || goTo != nil else { continue }
                let destination = goTo?.destination ?? original.destination
                let nativeIndex = destination?.page.flatMap { target -> Int? in
                    guard target.document === child else { return nil }
                    let index = child.index(for: target)
                    return pages.indices.contains(index) ? index : nil
                }
                let inherited = inheritedLinks[index]?[sourceSlot]
                let record = inherited ?? dictionaries[index]?[sourceSlot]
                let raw = record.flatMap {
                    ReadingPDFNavigation.sameBounds($0.bounds, original.bounds) ? $0.action.target : nil
                }
                guard let targetIndex = nativeIndex ?? raw?.page, pages.indices.contains(targetIndex) else { continue }
                let targetPage = pages[targetIndex]
                let unspecified = CGFloat(kPDFDestinationUnspecifiedValue)
                var point = destination?.point ?? CGPoint(x: unspecified, y: unspecified)
                var zoom = destination?.zoom ?? unspecified
                guard let originalTarget = child.page(at: targetIndex) else { continue }
                let before = originalTarget.bounds(for: .mediaBox).origin
                let after = targetPage.bounds(for: .mediaBox).origin
                let dx = after.x - before.x
                let dy = after.y - before.y
                if point.x != unspecified { point.x += dx }
                if point.y != unspecified { point.y += dy }
                if let raw, raw.page == targetIndex,
                    nativeIndex == nil || raw.mode != "XYZ" || record?.action == .namedDestination(raw)
                        || inherited != nil
                {
                    // A PDFDestination only exposes a point and zoom. Keep the full array for the verified write.
                    let target = ReadingPDFNavigationWriter.Destination(
                        page: offset + targetIndex, mode: raw.mode, arguments: raw.arguments
                    ).offsetBy(dx: dx, dy: dy)
                    bound[offset + index, default: [:]][copySlot] = .init(
                        page: offset + index, annotation: copySlot, bounds: copy.bounds,
                        action: .internalDestination(target))
                    if raw.mode == "XYZ" {
                        point = CGPoint(x: target.arguments[0] ?? unspecified, y: target.arguments[1] ?? unspecified)
                        // PDF zoom zero, like null, keeps the current zoom; the bound array retains the distinction.
                        zoom = raw.arguments[2] == 0 ? unspecified : raw.arguments[2] ?? unspecified
                    }
                }
                let copiedTarget = (copy.action as? PDFActionGoTo)?.destination ?? copy.destination
                if copiedTarget?.page === targetPage, copiedTarget?.point == point, copiedTarget?.zoom == zoom {
                    continue
                }
                let moved = binder.destination(on: targetPage, at: point)
                moved.zoom = zoom
                if action != nil {
                    copy.action = PDFActionGoTo(destination: moved)
                } else {
                    copy.destination = moved
                }
            }
        }
    }

    /// Insert one prepared occurrence and keep its navigation and metadata in binder coordinates.
    static func append(
        _ prepared: PreparedRender, child: DocumentSource, settings: RenderSettings, offset: Int,
        dictionaries: ReadingPDFNavigation.PageLinks, issuePrefix: String, to output: inout Output
    ) throws {
        let document = prepared.logicalDocument
        // A page copy can synthesize Popup annotations and mutate the backing annotation array.
        // Take linked PDF pages from a private occurrence so the cached child stays intact.
        let hasInternalLinks = dictionaries.values.contains { $0.values.contains(where: \.action.isInternal) }
        let occurrencePDF =
            child.format == .pdf && hasInternalLinks
            ? prepared.sourceBytes.flatMap(PDFDocument.init(data:)) : nil
        let pages = try (0..<document.pageCount).map { index in
            if let page = occurrencePDF?.page(at: index) {
                StandalonePage.retainSources(of: page, on: page)
                return page
            }
            guard let page = document.page(at: index), let copy = StandalonePage.copy(of: page) else {
                throw DocumentRenderer.RenderingError.invalidPDF
            }
            return copy
        }
        if offset > output.document.pageCount {
            let blank = PDFPage()
            blank.setBounds(
                CGRect(origin: .zero, size: settings.logicalPageSize),
                for: .mediaBox)
            output.blankPages.insert(output.document.pageCount)
            output.document.insert(blank, at: output.document.pageCount)
        }
        if prepared.formulaIndex != nil { output.hasFormulas = true }
        output.pageSizes += Self.pageSizes(of: document)
        for page in pages { output.document.insert(page, at: output.document.pageCount) }
        Self.bindLinks(
            from: document, to: pages, in: output.document, dictionaries: dictionaries, offset: offset,
            bound: &output.boundLinks)
        output.document.inheritDisplayFallback(from: document)
        SourcePaperText.include(document, in: output.document, startingAt: offset)
        if let url = child.fileURL {
            output.documents[url] = document
            if document.pageCount > 0 { output.pageStarts[url] = offset }
        }
        output.blockMatches.formUnion(prepared.blockMatches)
        let firstNumber = output.diagrams.last?.number ?? 0
        output.diagrams += prepared.diagrams.map {
            var diagram = $0
            diagram.pageIndex += offset
            diagram.number += firstNumber
            return diagram
        }
        output.issues += prepared.issues.map {
            $0.inBinder(prefix: issuePrefix, pageOffset: offset, documentURL: child.fileURL)
        }
        output.requiredFolderAccess = output.requiredFolderAccess ?? prepared.requiredFolderAccess
    }

    static func pageSizes(of document: PDFDocument) -> [CGSize] {
        (0..<document.pageCount).compactMap { index in
            guard let page = document.page(at: index), let ref = page.pageRef else { return nil }
            let size = ref.getBoxRect(.cropBox).intersection(ref.getBoxRect(.mediaBox)).size
            return page.rotation % 180 == 0 ? size : CGSize(width: size.height, height: size.width)
        }
    }
}
