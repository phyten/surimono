import Observation
import PDFKit
import SurimonoCore

/// Keeps persisted panel choices distinct from temporary presentation and cached heading geometry.
@MainActor
@Observable
final class DocumentContentsPresentation {
    var record = DocumentSettings.ContentsPanel()
    var filter = OutlineFilterState()
    @ObservationIgnored private var headingTops: [Int: [Int: Double]] = [:]

    var width: CGFloat { min(400, max(176, record.width ?? SidePanelMetrics.width)) }

    func selectedTab(
        springShowsPages: @autoclosure () -> Bool, offersProse: @autoclosure () -> Bool,
        pageCount: @autoclosure () -> Int, hasOutline: @autoclosure () -> Bool, hasBookmarks: @autoclosure () -> Bool
    ) -> DocumentSettings.ContentsPanel.Tab {
        if springShowsPages() { return .pages }
        if offersProse() {
            return record.tab ?? (hasOutline() || (pageCount() <= 1 && hasBookmarks()) ? .contents : .pages)
        }
        guard pageCount() > 1 else { return .contents }
        guard hasOutline() || hasBookmarks() else { return .pages }
        if let tab = record.tab, tab != .prose { return tab }
        return hasOutline() ? .contents : .pages
    }

    func clearHeadingPositions() { headingTops = [:] }

    /// The headings starting on `page`: where their source placed them (a PDF's bookmark), or else the heading lines
    /// of the page's text, read once for the page. A heading found neither way counts as starting at its top.
    func tops(
        onPage page: Int, entries: @autoclosure () -> [OutlineEntry], document: @autoclosure () -> PDFDocument?
    ) -> [Int: Double] {
        if let known = headingTops[page] { return known }
        let outlineEntries = entries()
        var tops: [Int: Double] = [:]
        let indices = outlineEntries.indices.filter { outlineEntries[$0].pageIndex == page }
        var unplaced: [Int] = []
        for index in indices {
            if let top = outlineEntries[index].topFraction { tops[index] = top } else { unplaced.append(index) }
        }
        if !unplaced.isEmpty, let pdfPage = document()?.page(at: page), let text = pdfPage.string {
            let box = pdfPage.bounds(for: .mediaBox)
            let lines = DocumentOutline.headingLines(of: unplaced.map { outlineEntries[$0].title }, inPageText: text)
            for (index, line) in zip(unplaced, lines) {
                guard box.height > 0, let line, let selection = pdfPage.selection(for: line) else { continue }
                tops[index] = min(max((box.maxY - selection.bounds(for: pdfPage).maxY) / box.height, 0), 1)
            }
        }
        headingTops[page] = tops
        return tops
    }

}
