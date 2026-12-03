import AppKit
import PDFKit
import SurimonoCore
import SurimonoRendering
import SwiftUI

/// The logical pages of the reading view, laid out by `ViewOptions`.
struct PaperView: NSViewRepresentable {
    let document: PDFDocument
    /// The reading position, which the model keeps in step with the page shown (`onPageChange`). A new paper view
    /// opens there, as on returning from the print mode, and so does a new document, such as a theme being tried;
    /// a document too short for it shows its last page, and the reading position stays for the next one.
    let initialPageIndex: Int
    let options: ViewOptions
    let zoom: Double
    var wheelSensitivity: WheelPageTurner.Sensitivity = .normal
    var selectsText = false
    var logicalMargin: CGFloat? = nil
    var textScale: Double = 1
    var showsPageNumbers = false
    var changeMarks: [ChangeMark] = []
    var displayOptions = DisplayAccessibility.shared.options
    var formulaIndex: PaperFormulaIndex?
    var diagrams: [RenderedDiagram] = []
    var onBlockBreak: (RenderedDiagram, BlockBreakChoice?) -> Void = { _, _ in }
    var onTableHeader: (RenderedDiagram, Bool?) -> Void = { _, _ in }
    var onDiagram: (RenderedDiagram, PaperDiagramAction) -> Void = { _, _ in }
    /// The header and footer the sheets draw on a logical page, by its index.
    var furniture: [Int: FurniturePlacement] = [:]
    /// A spread that shows its cover alone shows it one page wide (`LoneCoverWidth.onePage`).
    var narrowsLoneCover = false
    var keepsSpotInPage = false
    var isReadingPreview = false
    /// The words to mark on the paper; nothing takes the marks away.
    var proseSpans: [ProsePaperSpan] = []
    var onPaperPress: () -> Void = {}
    var findQuery = ""
    /// The logical page of every hit, with the words they were found for.
    var onFindHits: ([Int], String) -> Void = { _, _ in }
    let controller: PaperController
    var onZoomChange: (Double) -> Void
    var onPageChange: (Int) -> Void
    var onReadingSpot: (ReadingSpot?) -> Void = { _ in }
    var onTurn: () -> Void
    /// Returns true when the overlay handled a fixed key (Tab or Esc).
    var onKey: (NSEvent) -> Bool
    var onShortcut: (ShortcutOperationID) -> Void = { _ in }
    var allowsShortcutHandling: () -> Bool = { true }

    func makeNSView(context: Context) -> PaperPDFView {
        let view = PaperPDFView()
        guard !controller.isClosed else {
            view.retire()
            return view
        }
        controller.attach(view)
        view.onToast = controller.onToast
        view.onReadingJump = controller.onReadingJump
        return view
    }

    static func dismantleNSView(_ view: PaperPDFView, coordinator: ()) {
        #if DEBUG
            ShownDocumentsProbe.lifetimes[view.probeID]?.dismantled = ProcessInfo.processInfo.systemUptime
        #endif
        view.retire()
    }

    func updateNSView(_ view: PaperPDFView, context: Context) {
        guard !controller.isClosed, !view.isRetired else { return }
        controller.attach(view)
        view.changeController = nil
        defer {
            // Fit and restored zoom must be applied before measuring a newly attached page.
            view.changeController = controller
            controller.revealPendingChange()
        }
        view.onToast = controller.onToast
        view.onReadingJump = controller.onReadingJump
        view.displayOptions = displayOptions
        let spotRadius = AppPreferences.shared.corners.radius(for: .badge, shortestSide: .infinity)
        view.subviews.first { $0 is PaperSpotFrameView }?.layer?.cornerRadius = spotRadius
        view.onZoomChange = onZoomChange
        view.onPageChange = onPageChange
        view.onReadingSpot = onReadingSpot
        view.onFindHits = onFindHits
        view.onTurn = onTurn
        view.onKey = onKey
        view.onShortcut = onShortcut
        view.allowsShortcutHandling = allowsShortcutHandling
        view.formulaIndex = formulaIndex
        view.diagrams = diagrams
        view.onBlockBreak = onBlockBreak
        view.onTableHeader = onTableHeader
        view.onDiagram = onDiagram
        view.narrowsLoneCover = narrowsLoneCover
        view.configure(
            document, at: initialPageIndex, options: options, logicalMargin: logicalMargin,
            textScale: textScale, showsPageNumbers: showsPageNumbers, changeMarks: changeMarks, furniture: furniture,
            keepsSpotInPage: keepsSpotInPage || view.wasReadingPreview)
        view.wasReadingPreview = isReadingPreview
        view.wheelSensitivity = wheelSensitivity
        view.selectsText = selectsText
        view.find(findQuery)
        view.onPaperPress = onPaperPress
        view.drawProse(proseSpans)
        if abs(view.zoom - zoom) > 0.001 {
            // A zoom that comes from the model, as when a document's settings are brought back, has no pointer; it
            // opens at the top of the page rather than in its middle.
            view.setZoom(zoom, anchor: NSPoint(x: view.bounds.midX, y: view.bounds.maxY))
        }
    }
}
