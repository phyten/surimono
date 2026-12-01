import Foundation
import PDFKit
import SurimonoCore

/// Arranges already laid-out pages while preserving their PDF links.
@MainActor
enum FinishedPageAssembly {
    /// Applies the settled page plan and keeps PDF links, issues, diagram frames, and heading pages in sync.
    static func applying(
        _ plan: FinishedPagePlan, to text: WebPaginator.Result, contents: PDFDocument?,
        links: [Int: [(bounds: CGRect, target: PrintedFragmentLinks.Region)]], facts: DocumentFacts,
        bodyHTML: String, settings: RenderSettings, insertsNotes: Bool
    ) async throws -> WebPaginator.Result {
        var facts = facts
        let document = try await insertingFront(
            text.document, contents: contents,
            links: links,
            plan: plan, settings: settings)
        let mirrored = try await mirroringMargins(
            of: document, settings: settings, plan: insertsNotes ? plan : nil, bindsPrintedLinks: true)
        var finished = WebPaginator.Result(
            document: mirrored,
            preparationResult: text.preparationResult, pageRules: text.pageRules,
            requiredFolderAccess: text.requiredFolderAccess)
        if !text.diagrams.isEmpty {
            // assembled() leaves note pages to noted(); the side of the paper already includes them.
            let beforeNotes = plan.pages.filter { $0 != .note }
            let bodyPlaces = beforeNotes.indices.filter {
                if case .body = beforeNotes[$0] { return true }
                return false
            }
            finished.diagrams = text.diagrams.compactMap {
                guard bodyPlaces.indices.contains($0.pageIndex) else { return nil }
                var diagram = $0
                diagram.pageIndex = bodyPlaces[$0.pageIndex]
                if mirrored !== document {
                    let shift =
                        settings.layout.swapsSides(onPage: plan.bodyPageIndices[$0.pageIndex])
                        ? settings.layout.versoContentShift(options: settings.options) : 0
                    diagram.rect = DiagramGeometry.redrawn(
                        diagram.rect, on: document.page(at: diagram.pageIndex), shift: shift)
                }
                return diagram
            }
        }
        finished.issues = text.issues.map { issue in
            var issue = issue
            issue.pageNumber = issue.pageNumber.flatMap { number in
                plan.bodyPageIndices.indices.contains(number - 1) ? plan.bodyPageIndices[number - 1] + 1 : number
            }
            return issue
        }
        let bodyPages = plan.bodyPageIndices
        facts.headingPages = facts.headingPages.compactMapValues {
            bodyPages.indices.contains($0) ? bodyPages[$0] : nil
        }
        facts.pageRegions = shownRegions(
            text.flowRegions, at: bodyPages, on: mirrored, settings: settings, mirrored: mirrored !== document)
        finished.finishing = FinishedPages(
            latexPages: text.finishing.latexPages, facts: facts, contentsPageCount: contents?.pageCount ?? 0,
            blankPages: plan.blankPages,
            plan: insertsNotes ? plan : nil, pagePlan: plan, bodyHTML: bodyHTML)
        return finished
    }

    /// The column blocks on the finished pages: moved with their pages, and on a page whose margins were turned the
    /// other way shifted with its text, by the side of the page where it ends up.
    static func shownRegions(
        _ regions: [Int: [ReadingRegion]], at bodyPages: [Int], on document: PDFDocument, settings: RenderSettings,
        mirrored: Bool
    ) -> [Int: [ReadingRegion]] {
        let shift = mirrored ? settings.layout.versoContentShift(options: settings.options) : 0
        var shown: [Int: [ReadingRegion]] = [:]
        for (page, blocks) in regions where bodyPages.indices.contains(page) {
            let place = bodyPages[page]
            guard shift != 0, settings.layout.swapsSides(onPage: place),
                let width = document.page(at: place)?.bounds(for: .mediaBox).width, width > 0
            else {
                shown[place] = blocks
                continue
            }
            let offset = shift / Double(width)
            shown[place] = blocks.map {
                ReadingRegion(
                    top: $0.top, bottom: $0.bottom, left: $0.left + offset, right: $0.right + offset,
                    section: $0.section)
            }
        }
        return shown
    }

    /// Adds to the document itself, so that the links between its pages keep pointing at them. The note pages go in
    /// later, in the separate note-page stage.
    static func insertingFront(
        _ body: PDFDocument, contents: PDFDocument?,
        links: [Int: [(bounds: CGRect, target: PrintedFragmentLinks.Region)]], plan: FinishedPagePlan,
        settings: RenderSettings
    ) async throws -> PDFDocument {
        guard !plan.isUnchanged else { return body }
        var frontPages: [Int: (index: Int, offset: CGPoint)] = [:]
        var bodyIndices: [Int] = []
        var index = 0
        for page in plan.pages {
            switch page {
            case .note: continue
            case .body: bodyIndices.append(index)
            case .contents(let number):
                guard let page = contents?.page(at: number), let copy = StandalonePage.independentCopy(of: page) else {
                    throw DocumentRenderer.RenderingError.invalidPDF
                }
                body.insert(copy, at: index)
                let original = page.bounds(for: .mediaBox).origin
                let placed = copy.bounds(for: .mediaBox).origin
                frontPages[number] = (index, CGPoint(x: placed.x - original.x, y: placed.y - original.y))
            case .blank:
                let blank = PDFPage()
                blank.setBounds(
                    CGRect(origin: .zero, size: settings.logicalPageSize),
                    for: .mediaBox)
                body.insert(blank, at: index)
            }
            index += 1
        }
        // Bind on the complete page tree. As with a binder, PDFKit can synthesize an
        // incomplete /Dest for a copied page. Retain the authored operands for the verified write.
        let deadline = ContinuousClock.now + PrintedFragmentLinks.repairBudget
        var bound: ReadingPDFNavigation.PageLinks = [:]
        var added: [PDFAnnotation] = []
        // Only new trailing annotations participate in this transaction. Removing one on
        // timeout never shifts the slot of an annotation from the backing PDF.
        var published = false
        defer {
            if !published {
                for link in added.reversed() { link.page?.removeAnnotation(link) }
            }
        }
        var count = 0
        for (number, rows) in links {
            guard let (index, offset) = frontPages[number], let page = body.page(at: index) else { continue }
            var slot = page.annotations.count
            for row in rows {
                if count.isMultiple(of: 64) {
                    await Task.yield()
                    try Task.checkCancellation()
                }
                count += 1
                guard .now < deadline else { return body }
                guard bodyIndices.indices.contains(row.target.page) else { continue }
                let targetIndex = bodyIndices[row.target.page]
                guard let targetPage = body.page(at: targetIndex) else { continue }
                let point = CGPoint(x: row.target.bounds.minX, y: row.target.bounds.maxY)
                let target = body.destination(on: targetPage, at: point)
                let bounds = row.bounds.offsetBy(dx: offset.x, dy: offset.y)
                let link = PDFAnnotation(bounds: bounds, forType: .link, withProperties: nil)
                link.action = PDFActionGoTo(destination: target)
                let border = PDFBorder()
                border.lineWidth = 0
                link.border = border
                page.addAnnotation(link)
                added.append(link)
                let destination = ReadingPDFNavigationWriter.Destination(
                    page: targetIndex, point: point, zoom: target.zoom)
                bound[index, default: [:]][slot] = .init(
                    page: index, annotation: slot, bounds: bounds,
                    action: .internalDestination(destination))
                slot += 1
            }
        }
        try Task.checkCancellation()
        guard .now < deadline else { return body }
        if !bound.isEmpty { body.binderNavigation = .bound(bound) }
        published = true
        return body
    }

    /// Moves the content of the even pages, which are left-hand pages, so that the side of the binding keeps its
    /// margin. The pages were laid out with the same width, so moving them is all it takes.
    /// - Parameter plan: Where the pages end up once the notes are in, when that is what decides their sides.
    static func mirroringMargins(
        of document: PDFDocument, settings: RenderSettings, plan: FinishedPagePlan? = nil,
        bindsPrintedLinks: Bool = false
    ) async throws -> PDFDocument {
        guard settings.mirrorsLaidOutPages || plan != nil else { return document }
        guard settings.layout.mirrorsMargins(options: settings.options) else { return document }
        let shift = settings.layout.versoContentShift(options: settings.options)
        let places = plan.map { plan in plan.pages.indices.filter { plan.pages[$0] != .note } }
        guard shift != 0, document.pageCount > 1 || places != nil || settings.layout.isRightBound else {
            return document
        }
        return try await PaperComposer.compose(
            document, paper: nil, bindsPrintedLinks: bindsPrintedLinks,
            shift: { index in
                let place = places.flatMap { $0.indices.contains(index) ? $0[index] : nil } ?? index
                return settings.layout.swapsSides(onPage: place) ? shift : 0
            }) ?? document
    }
}
