import AppKit
import PDFKit
import SurimonoCore

/// One search of a document for the find bar.
///
/// PDFKit's `beginFindString` returns at once, reads the pages a few at a time between the main run loop's other
/// work and posts each match on the main thread, so a long document never holds the window up and no page is read off
/// the main actor, which PDFDocument does not promise to be safe for. The matches are selections of the document:
/// nothing is added to its pages.
final class PaperFindSearch: NSObject {
    private let document: PDFDocument
    private let onEnd: ([PDFSelection]) -> Void
    private var selections: [PDFSelection] = []
    private var isRunning = false

    init(document: PDFDocument, onEnd: @escaping ([PDFSelection]) -> Void) {
        self.document = document
        self.onEnd = onEnd
    }

    func start(_ query: String) {
        isRunning = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(didFindMatch), name: .PDFDocumentDidFindMatch, object: document)
        center.addObserver(self, selector: #selector(didEndFind), name: .PDFDocumentDidEndFind, object: document)
        // PDFKit honours these two options; it ignores the width-insensitive one.
        document.beginFindString(query, withOptions: [.caseInsensitive, .diacriticInsensitive])
    }

    func cancel() {
        guard isRunning else { return }
        stopObserving()
        document.cancelFindString()
    }

    private func stopObserving() {
        isRunning = false
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func didFindMatch(_ note: Notification) {
        guard isRunning, let selection = note.userInfo?["PDFDocumentFoundSelection"] as? PDFSelection else { return }
        selections.append(selection)
    }

    @objc private func didEndFind(_ note: Notification) {
        guard isRunning else { return }
        stopObserving()
        onEnd(selections)
    }
}

/// Maps PDFKit's selections to the reading order and colors the paper's transient highlights.
enum PaperFindPresentation {
    private static let findHitColor = NSColor.systemYellow.withAlphaComponent(0.55)
    private static let findCurrentHitColor = NSColor.systemOrange

    static func logicalPages(of selections: [PDFSelection], in document: PDFDocument, plan: ViewPageLayout?) -> [Int] {
        selections.map { selection in
            guard let page = selection.pages.first else { return 0 }
            let viewIndex = document.index(for: page)
            return plan?.logicalIndex(at: viewIndex) ?? plan?.readingIndex(at: viewIndex) ?? 0
        }
    }

    static func color(_ hits: [PDFSelection], current: Int?, opaque: Bool) {
        let other = opaque ? NSColor(srgbRed: 1, green: 0.93, blue: 0.55, alpha: 1) : findHitColor
        for (offset, hit) in hits.enumerated() {
            hit.color = offset == current ? findCurrentHitColor : other
        }
    }
}
