import PDFKit
import SurimonoCore

/// A PDF's own bookmarks as a table of contents.
@MainActor
public enum PDFOutlineReader {
    public static func entries(of document: PDFDocument) -> [OutlineEntry] {
        guard let root = document.outlineRoot else { return [] }
        var entries: [OutlineEntry] = []
        func visit(_ outline: PDFOutline, level: Int) {
            for index in 0..<outline.numberOfChildren {
                guard let child = outline.child(at: index) else { continue }
                let title = child.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !title.isEmpty {
                    let destination = child.destination ?? (child.action as? PDFActionGoTo)?.destination
                    let page = destination?.page.map { document.index(for: $0) }
                    entries.append(
                        OutlineEntry(level: level, title: title, pageIndex: page, topFraction: destination.flatMap(top))
                    )
                }
                visit(child, level: level + 1)
            }
        }
        visit(root, level: 1)
        return entries
    }

    /// How far down its page a bookmark points, when it names a height; a bookmark to the page alone has none.
    private static func top(of destination: PDFDestination) -> Double? {
        guard let page = destination.page else { return nil }
        let y = destination.point.y
        let box = page.bounds(for: .mediaBox)
        // Some producers point at (0, 0) for "the page"; the foot of the page is no place a heading starts.
        guard y != kPDFDestinationUnspecifiedValue, y.isFinite, y > box.minY, box.height > 0 else { return nil }
        return Double(min(max((box.maxY - y) / box.height, 0), 1))
    }
}
