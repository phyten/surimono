import AppKit
import PDFKit
import SurimonoCore
import SurimonoRendering
import SwiftUI

/// Lets menus and the overlay drive the paper view of one window.
final class PaperController {
    fileprivate(set) weak var view: PaperPDFView?
    private(set) var isClosed = false

    func attach(_ paper: PaperPDFView) { view = paper }

    func disconnect() {
        isClosed = true
        pendingChange = nil
        view?.retire()
        view = nil
    }
    var onManualScroll: (() -> Void)?
    var onReadingJump: ((Int) -> Void)?
    var onToast: ((Toast) -> Void)?

    func zoomIn() { view?.stepZoom(up: true) }
    func zoomOut() { view?.stepZoom(up: false) }
    func zoomToFit() { view?.setZoom(1, anchor: nil) }
    func turnPage(forward: Bool) { view?.turnPage(forward: forward) }
    /// Whether a paper view is on screen to receive turns (observed by tests).
    var isConnected: Bool { view != nil }
    func goToPage(index: Int, in document: PDFDocument? = nil) { view?.goToPage(index: index, in: document) }
    func goToDiffPosition(on index: Int, top: Double) { view?.goToDiffPosition(on: index, top: top) }
    private var pendingChange: (source: PDFDocument, pageIndex: Int, pinnedBandHeight: CGFloat)?

    func followChange(on pageIndex: Int, in source: PDFDocument, pinnedBandHeight: CGFloat) {
        // A save announces its changes before SwiftUI installs the new PDF. Never scroll the outgoing pages.
        guard !isClosed else { return }
        pendingChange = (source, pageIndex, pinnedBandHeight)
        revealPendingChange()
    }

    func revealPendingChange() {
        guard let request = pendingChange, let view, view.isMade(of: request.source),
            view.bounds.width > 1, view.bounds.height > 1, view.documentView?.enclosingScrollView != nil
        else { return }
        // Going to the page can lay the paper out again before the scroll completes.
        pendingChange = nil
        view.revealChange(on: request.pageIndex, pinnedBandHeight: request.pinnedBandHeight)
    }

    func canMarkProse(_ spans: [ProsePaperSpan], in source: PDFDocument) -> Bool {
        guard let view, view.isMade(of: source) else { return false }
        return view.proseSelections(spans) != nil
    }

    func revealProse(_ spans: [ProsePaperSpan]) { view?.revealProse(spans) }

    func isProsePageVisible(_ page: Int) -> Bool { view?.isLogicalPageVisible(page) == true }

    #if DEBUG
        var attachedProbeView: PaperPDFView? { view?.window == nil ? nil : view }

        func probeShows(_ source: PDFDocument?) -> Bool {
            guard let source, let view, view.window != nil else { return false }
            return view.isMade(of: source) && !view.visiblePages.isEmpty
        }

        var showsProseMark: Bool { view?.drawnProseSpans.isEmpty == false }

        func showSnapshotPage(_ index: Int, in source: PDFDocument) -> Bool {
            guard let view, view.isMade(of: source) else { return false }
            return view.showSnapshotPage(index)
        }
    #endif

    func focus() {
        guard let view else { return }
        view.window?.makeFirstResponder(view)
    }
    /// Marks which of the search's hits is the current one and, with `reveals`, turns and scrolls the paper to it.
    func markFindHit(_ index: Int?, reveals: Bool) { view?.markFindHit(index, reveals: reveals) }
}

/// A scroller for a scroll view that must not show one, even when something else turns its scrollers on.
final class InvisibleScroller: NSScroller {
    override class var isCompatibleWithOverlayScrollers: Bool { true }

    override class func scrollerWidth(for controlSize: ControlSize, scrollerStyle: Style) -> CGFloat { 0 }

    // Overlay scrollers fade the knob and the slot apart, so these are what they draw through, not draw(_:).
    override func drawKnob() {}

    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}
}

final class PaperPDFView: PageTextPDFView, ShortcutSurface {
    /// Slows page-turn animations down; development screenshots use it to capture a turn halfway.
    static var animationScale: Double = 1
    #if DEBUG
        /// Holds a page turn still at this share of its length; development screenshots use it to look at a turn
        /// frame by frame.
        static var frozenTurnProgress: Double?
    #endif
    static var maximumZoom: Double { PaperZoomState.maximumZoom }

    var onZoomChange: ((Double) -> Void)?
    var onPageChange: ((Int) -> Void)?
    var onReadingSpot: ((ReadingSpot?) -> Void)?
    private var reportedSpot: ReadingSpot?
    var onTurn: (() -> Void)?
    var onKey: ((NSEvent) -> Bool)?
    var onShortcut: ((ShortcutOperationID) -> Void)?
    var allowsShortcutHandling: () -> Bool = { true }
    var shortcutController: ShortcutController = .shared
    var dispatchKey: (NSEvent) -> Bool = { ShortcutDispatcher.shared.handle($0) }
    var nativeKeyHandler: ((NSEvent) -> Void)?
    var fullKeyboardAccess: () -> Bool = { NSApp.isFullKeyboardAccessEnabled }
    var onReadingJump: ((Int) -> Void)?
    var onToast: ((Toast) -> Void)?
    // PDFView inherits delegate-shaped methods that forward to its delegate, so delegating to self recurses on zoom.
    private let linkDelegate = LinkDelegate()
    /// Opens the URLs of links; tests replace it so that no browser opens.
    var linkHandler = PaperLinkHandler()

    private final class LinkDelegate: NSObject, PDFViewDelegate {
        weak var view: PaperPDFView?

        func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
            // Only URL actions come here; PDFKit still handles destinations inside this document.
            Task { @MainActor [weak view] in
                guard let handler = view?.linkHandler else { return }
                await handler.open(url) { [weak view] toast in view?.onToast?(toast) }
            }
        }
    }
    private var zoomState = PaperZoomState()
    var zoom: Double { zoomState.zoom }
    var displayedZoom: Double { zoomState.displayedZoom }
    var shouldReduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var isReturningToFit: Bool { zoomReturn != nil }
    private var zoomDisplayLink: CADisplayLink?
    private var zoomReturn: ZoomReturn?
    private var isMeasuringFit = false

    private struct ZoomReturn {
        let path: PinchZoom.Return
        let startedAt: Double
        let page: PDFPage
        let pagePoint: NSPoint
        let start: NSPoint
        let end: NSPoint
    }

    // CADisplayLink retains its target; a weak relay lets a closed paper view release its link.
    private final class ZoomDisplayLinkTarget: NSObject {
        weak var view: PaperPDFView?

        init(view: PaperPDFView) { self.view = view }

        @objc func tick(_ link: CADisplayLink) {
            guard let view, let animation = view.zoomReturn else { return }
            view.advanceZoomReturn(elapsed: link.targetTimestamp - animation.startedAt)
        }
    }
    private var options: ViewOptions?
    private var sourceDocument: PDFDocument?
    var wasReadingPreview = false
    private var pagePlan: ViewPageLayout?
    private var documentKey: ViewPageLayout.DocumentKey?
    #if DEBUG
        var probeLayout: ViewOptions.Layout? { options?.layout }
        let probeID = UUID()
        var shownDocumentCount: Int { paperRetention.entries.count }
        var probeSample: ShownDocumentsProbe.ViewSample {
            .init(
                id: probeID, attached: window != nil, shownDocumentCount: shownDocumentCount,
                generations: paperRetention.entries.map {
                    .init(
                        sourcePages: $0.source.pageCount, displayedPages: $0.document.pageCount,
                        sharesSource: $0.source === $0.document, serializedBytes: $0.serializedBytes)
                })
        }
    #endif
    private var paperRetention = PaperDocumentRetention()
    private var displayRevision: UInt = 0
    var tileClock = PaperTileClock()
    private var cancelTileRetirement: PaperTileClock.Action?
    // Core Animation retains its delegate on the installed animation, including a paused page turn.
    private final class PageTurnDocuments: NSObject, CAAnimationDelegate {
        let displayed: PDFDocument
        let source: PDFDocument?
        init(_ displayed: PDFDocument, source: PDFDocument?) {
            self.displayed = displayed
            self.source = source
        }
    }
    private var logicalMargin: CGFloat?
    private var textScale: Double = 1
    private var showsPageNumbers = false
    weak var changeController: PaperController?
    private var changeMarks: [ChangeMark] = []
    private var drawnChangeMarks: [ChangeMark] = []
    private var furniture: [Int: FurniturePlacement] = [:]
    private var drawnFurniture: [Int: FurniturePlacement] = [:]
    private var isUpdatingDocument = false
    private var isSwitchingSpreadMode = false
    var onFindHits: (([Int], String) -> Void)?
    private var findQuery = ""
    private var findSearch: PaperFindSearch?
    private var selectedCodeTask: Task<Void, Never>?
    private(set) var selectedCodeMatches: [PDFSelection] = []
    var displayOptions = DisplayAccessibility.shared.options {
        didSet {
            guard oldValue != displayOptions else { return }
            subviews.compactMap { $0 as? PaperSpotFrameView }.first?.apply(displayOptions)
            if !findHits.isEmpty { markFindHit(currentFindIndex, reveals: false) }
            if !selectedCodeMatches.isEmpty { refreshSelectedCodeMatches() }
        }
    }
    private let proseUnderlines = ProseUnderlines()
    fileprivate private(set) var drawnProseSpans: [ProsePaperSpan] = []
    var onPaperPress: (() -> Void)?
    private var currentFindIndex: Int?
    private(set) var findHits: [PDFSelection] = []
    var narrowsLoneCover = false {
        didSet {
            guard narrowsLoneCover != oldValue, document != nil else { return }
            goToPage(index: currentPageIndex)
        }
    }

    var formulaIndex: PaperFormulaIndex?
    var diagrams: [RenderedDiagram] = [] {
        didSet {
            guard oldValue != diagrams else { return }
            checkedButtonPage = nil
            hideGraphicButton()
            if let point = graphicHoverPoint { updateGraphicHover(at: point) }
        }
    }
    var onTableHeader: ((RenderedDiagram, Bool?) -> Void)?
    var onBlockBreak: ((RenderedDiagram, BlockBreakChoice?) -> Void)?
    var onDiagram: ((RenderedDiagram, PaperDiagramAction) -> Void)?

    private var pendingMenu: Task<Void, Never>?
    private var graphicTracking: NSTrackingArea?
    private var graphicHoverPoint: CGPoint?
    private let graphicButton = PaperGraphicButton()
    private weak var checkedButtonPage: PDFPage?
    private var checkedButtonArea: (rect: CGRect, graphic: RenderedDiagram, scale: CGFloat, isClear: Bool)?
    private(set) var hoveredGraphic: RenderedDiagram?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard graphicTracking == nil else { return }
        let tracking = NSTrackingArea(
            rect: .zero, options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self, userInfo: nil)
        addTrackingArea(tracking)
        graphicTracking = tracking
    }

    override func mouseExited(with event: NSEvent) {
        if event.trackingArea === graphicTracking {
            graphicHoverPoint = nil
            hideGraphicButton()
        }
        super.mouseExited(with: event)
    }

    func updateGraphicHover(at location: NSPoint) {
        graphicHoverPoint = location
        if let hoveredGraphic, !selectsText, !isRetired, let document, let plan = pagePlan,
            let slot = plan.viewIndex(for: hoveredGraphic.pageIndex), let page = document.page(at: slot),
            let frame = graphicButtonFrame(hoveredGraphic, page: page, scale: plan.scale(at: slot)),
            graphicButtonArea(frame).contains(location)
        {
            graphicButton.frame = frame
            return
        }
        guard !selectsText, !isRetired, !diagrams.isEmpty, let document, let plan = pagePlan,
            let page = page(for: location, nearest: false), let index = plan.logicalIndex(at: document.index(for: page))
        else {
            hideGraphicButton()
            return
        }
        let scale = plan.scale(at: document.index(for: page))
        let point = convert(location, to: page).applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
        guard let hit = RenderedDiagram.hitTest(point, pageIndex: index, in: diagrams) else {
            hideGraphicButton()
            return
        }
        showGraphicButton(hit, page: page, scale: scale)
    }

    private func graphicButtonFrame(_ graphic: RenderedDiagram, page: PDFPage, scale: CGFloat) -> CGRect? {
        let paper = convert(page.bounds(for: displayBox), from: page).intersection(visibleRect)
        let box = convert(graphic.rect.applying(CGAffineTransform(scaleX: scale, y: scale)), from: page)
        guard box.intersects(paper) else { return nil }
        let size = graphicButton.frame.size
        let frame = CGRect(
            origin: CGPoint(x: box.maxX + PaperGraphicButton.paperGap, y: min(box.maxY, paper.maxY) - size.height),
            size: size)
        guard paper.contains(frame) else { return nil }
        let area = convert(graphicButtonArea(frame), to: page)
        // Both hits and misses stay valid while the pointer moves over the same immutable paper.
        if checkedButtonPage === page, let checked = checkedButtonArea,
            checked.rect == area, checked.graphic == graphic, checked.scale == scale
        {
            return checked.isClear ? frame : nil
        }
        let logical = area.applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
        let isClear =
            !diagrams.contains {
                $0.pageIndex == graphic.pageIndex && !$0.rect.intersection(logical).isEmpty && $0 != graphic
            }
            && !page.annotations.contains {
                !$0.bounds.intersection(area).isEmpty && ($0.action != nil || $0.url != nil || $0.destination != nil)
            }
            && page.selection(for: area)?.string?.contains { !$0.isWhitespace } != true
        checkedButtonPage = page
        checkedButtonArea = (area, graphic, scale, isClear)
        return isClear ? frame : nil
    }

    private func graphicButtonArea(_ frame: CGRect) -> CGRect {
        frame.union(frame.offsetBy(dx: -PaperGraphicButton.paperGap, dy: 0))
    }

    private func showGraphicButton(_ graphic: RenderedDiagram, page: PDFPage, scale: CGFloat) {
        guard let frame = graphicButtonFrame(graphic, page: page, scale: scale) else {
            hideGraphicButton()
            return
        }
        let appears = hoveredGraphic == nil
        hoveredGraphic = graphic
        var action = graphic.exportLabel
        if graphic.canSetBlockBreak { action = choice(action, PaperBlockBreakMenu.title(for: graphic.blockRule)) }
        if graphic.canSetTableHeader {
            let selection = PaperTableHeaderMenu(when: graphic.tableHeaderOverride).title(
                inheriting: graphic.inheritedTableHeader)
            action = choice(action, choice(String(localized: "Column Headers"), selection))
        }
        if graphic.blockID == nil && graphic.canExportGraphic {
            action = String(localized: "Save or copy \(graphic.exportLabel)…")
        }
        let symbol: String =
            if graphic.blockRule != nil || graphic.tableHeaderOverride != nil {
                "checkmark.circle"
            } else if graphic.kind == .code { "rectangle.split.1x2" } else if !graphic.canExportGraphic {
                "tablecells"
            } else { "square.and.arrow.down" }
        graphicButton.configureSymbol(symbol)
        graphicButton.setAccessibilityLabel(action)
        graphicButton.toolTip = action
        graphicButton.target = self
        graphicButton.action = #selector(openGraphicMenu)
        graphicButton.frame = frame
        if graphicButton.superview == nil { addSubview(graphicButton, positioned: .above, relativeTo: nil) }
        if appears { graphicButton.appear(animated: !shouldReduceMotion()) }
    }

    private func hideGraphicButton() {
        guard hoveredGraphic != nil else { return }
        hoveredGraphic = nil
        graphicButton.removeFromSuperview()
    }

    @objc private func openGraphicMenu() {
        guard let graphic = hoveredGraphic, diagrams.contains(graphic), let menu = graphicMenu(nil, hit: graphic) else {
            return
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: graphicButton.bounds.minY), in: graphicButton)
    }

    #if DEBUG
        func showGraphicForSnapshot(number: Int) {
            guard let graphic = diagrams.first(where: { $0.number == number }),
                let slot = pagePlan?.viewIndex(for: graphic.pageIndex), let page = document?.page(at: slot),
                let scale = pagePlan?.scale(at: slot)
            else { return }
            let rect = convert(graphic.rect.applying(CGAffineTransform(scaleX: scale, y: scale)), from: page)
            updateGraphicHover(at: CGPoint(x: rect.midX, y: rect.midY))
        }
    #endif

    override func menu(for event: NSEvent) -> NSMenu? {
        pendingMenu?.cancel()
        let location = convert(event.locationInWindow, from: nil)
        // PDFKit selects the word under the pointer when its menu opens. Keep its links, services and
        // selection actions in the explicit text-selection mode.
        let ordinary = selectsText ? super.menu(for: event) : nil
        let existing = selectsText ? sourceLocationCopyMenu(ordinary) : ordinary
        guard formulaIndex != nil || !diagrams.isEmpty, let document, let plan = pagePlan,
            let page = page(for: location, nearest: false)
        else { return existing }
        let slot = document.index(for: page)
        guard let index = plan.logicalIndex(at: slot) else { return existing }
        let scale = plan.scale(at: slot)
        let point = convert(location, to: page).applying(CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
        let hit = RenderedDiagram.hitTest(point, pageIndex: index, in: diagrams)
        // Only a table can enclose a formula. All other graphic menus are ready immediately.
        guard let formulaIndex, hit == nil || hit?.kind == .table else { return graphicMenu(existing, hit: hit) }
        func indexedHit(_ entries: [RenderedDiagram]) -> RenderedDiagram? {
            RenderedDiagram.hitTest(point, pageIndex: index, in: entries) ?? hit
        }
        if let entries = formulaIndex.entries {
            return graphicMenu(existing, hit: indexedHit(entries))
        }
        // PDFKit requests a menu synchronously. Present the original event's menu once
        // the first index is ready, provided the same paper and window are still showing.
        pendingMenu = Task { [weak self, weak document] in
            let entries = (try? await formulaIndex.resolve()) ?? []
            guard !Task.isCancelled, let self, let document, self.document === document,
                self.formulaIndex === formulaIndex, let window, window.isVisible, window === event.window,
                let menu = graphicMenu(existing, hit: indexedHit(entries))
            else { return }
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
        return nil
    }

    func graphicMenu(_ existing: NSMenu?, hit diagram: RenderedDiagram?) -> NSMenu? {
        guard let diagram else { return existing }
        let menu = existing?.copy() as? NSMenu ?? NSMenu()
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        if diagram.canSetBlockBreak {
            let inline = diagram.kind == .code && menu.items.isEmpty
            let breaks = inline ? menu : NSMenu()
            if inline { breaks.addItem(.sectionHeader(title: String(localized: "Page Breaks for Printing"))) }
            for option in PaperBlockBreakMenu.allCases {
                let item = NSMenuItem(title: option.title, action: #selector(chooseBlockBreak(_:)), keyEquivalent: "")
                item.target = self
                item.state = option.value == diagram.blockRule ? .on : .off
                item.representedObject = (diagram, option, sourceDocument)
                breaks.addItem(item)
            }
            if !inline {
                let parent = NSMenuItem(
                    title: String(localized: "Page Breaks for Printing"), action: nil, keyEquivalent: "")
                parent.submenu = breaks
                menu.addItem(parent)

            }
        }
        if diagram.canSetTableHeader {
            let headers = NSMenu()
            for option in PaperTableHeaderMenu.allCases {
                let item = NSMenuItem(
                    title: option.title(inheriting: diagram.inheritedTableHeader),
                    action: #selector(chooseTableHeader(_:)), keyEquivalent: "")
                item.target = self
                item.state = option.value == diagram.tableHeaderOverride ? .on : .off
                item.representedObject = (diagram, option, sourceDocument)
                headers.addItem(item)
            }
            let parent = NSMenuItem(title: String(localized: "Column Headers"), action: nil, keyEquivalent: "")
            parent.submenu = headers
            menu.addItem(parent)
        }
        let actions = PaperDiagramAction.actions(for: diagram)
        if !actions.isEmpty && (diagram.canSetBlockBreak || diagram.canSetTableHeader) { menu.addItem(.separator()) }
        for action in actions {
            let item = NSMenuItem(
                title: action.title(for: diagram), action: #selector(chooseDiagramAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = (diagram, action, sourceDocument)
            menu.addItem(item)
        }
        return menu
    }

    @objc private func chooseBlockBreak(_ sender: NSMenuItem) {
        if let (graphic, option, source) = sender.representedObject
            as? (RenderedDiagram, PaperBlockBreakMenu, PDFDocument?),
            source === sourceDocument, !isRetired, diagrams.contains(graphic)
        {
            onBlockBreak?(graphic, option.value)
        }
    }

    @objc private func chooseTableHeader(_ sender: NSMenuItem) {
        if let (graphic, option, source) = sender.representedObject
            as? (RenderedDiagram, PaperTableHeaderMenu, PDFDocument?),
            source === sourceDocument, !isRetired, diagrams.contains(graphic)
        {
            onTableHeader?(graphic, option.value)
        }
    }

    @objc private func chooseDiagramAction(_ sender: NSMenuItem) {
        if let (diagram, action, source) = sender.representedObject
            as? (RenderedDiagram, PaperDiagramAction, PDFDocument?),
            source === sourceDocument, !isRetired
        {
            onDiagram?(diagram, action)
        }
    }

    private struct SourceCopySelection {
        let logicalDocument: PDFDocument
        let displayDocument: PDFDocument
        let ranges: [PageRange]
        let payload: Payload

        enum Payload {
            case text(String)
            case git(URL, SourcePaperText.Citation)
        }

        struct PageRange: Equatable {
            let index: Int
            let ranges: [NSRange]
        }
    }

    private func sourceCopyRanges(
        for selection: PDFSelection, in document: PDFDocument
    ) -> [SourceCopySelection.PageRange]? {
        var result: [SourceCopySelection.PageRange] = []
        for page in selection.pages {
            guard page.document === document else { return nil }
            let count = selection.numberOfTextRanges(on: page)
            result.append(
                .init(
                    index: document.index(for: page),
                    ranges: (0..<count).map { selection.range(at: $0, on: page) }))
        }
        return result.sorted { $0.index < $1.index }
    }

    /// Keep Command-C and PDFKit's selection actions as they are; the citation is explicit.
    func sourceLocationCopyMenu(_ ordinary: NSMenu?) -> NSMenu? {
        guard selectsText, !isRetired, let selection = currentSelection, let document,
            let sourceDocument, let pagePlan, let ranges = sourceCopyRanges(for: selection, in: document)
        else { return ordinary }
        let indexes = ranges.compactMap { pagePlan.logicalIndex(at: $0.index) }
        guard indexes.count == ranges.count else { return ordinary }
        let logicalIndex: (PDFPage) -> Int? = { pagePlan.logicalIndex(at: document.index(for: $0)) }
        var additions: [(String, String, SourceCopySelection.Payload)] = []
        if SourcePaperText.offersCopyWithLocation(in: sourceDocument, on: indexes),
            let citation = SourcePaperText.selectedCitation(selection, in: sourceDocument, logicalIndex: logicalIndex)
        {
            additions += locationCopyEntries(citation)
        }
        if let path = SourcePaperText.selectedJSONPath(selection, in: sourceDocument, logicalIndex: logicalIndex) {
            additions.append((String(localized: "Copy JSON Path"), "surimono.source.copyJSONPath", .text(path)))
        }
        guard !additions.isEmpty else { return ordinary }
        let menu = ordinary?.copy() as? NSMenu ?? NSMenu()
        let copyIndex = menu.items.firstIndex { $0.action == #selector(NSText.copy(_:)) }
        let firstIndex = copyIndex.map { $0 + 1 } ?? 0
        for (offset, addition) in additions.enumerated() {
            let (title, identifier, payload) = addition
            let item = NSMenuItem(title: title, action: #selector(copySourceWithLocation(_:)), keyEquivalent: "")
            item.target = self
            item.identifier = NSUserInterfaceItemIdentifier(identifier)
            item.representedObject = SourceCopySelection(
                logicalDocument: sourceDocument, displayDocument: document, ranges: ranges, payload: payload)
            menu.insertItem(item, at: firstIndex + offset)
        }
        return menu
    }

    private func locationCopyEntries(_ citation: SourcePaperText.Citation)
        -> [(String, String, SourceCopySelection.Payload)]
    {
        var entries: [(String, String, SourceCopySelection.Payload)] = [
            (
                String(localized: "Copy with File and Line Numbers"), "surimono.source.copyLocation",
                .text(citation.formatted())
            )
        ]
        if let url = citation.fileURL, let path = SourceLocationPath.absolute(url) {
            entries.append(
                (
                    String(localized: "Copy with Absolute Path and Line Numbers"),
                    "surimono.source.copyAbsoluteLocation",
                    .text(citation.formatted(path: path))
                ))
            entries.append(
                (
                    String(localized: "Copy with Git-Relative Path and Line Numbers"),
                    "surimono.source.copyGitLocation",
                    .git(url, citation)
                ))
        }
        return entries
    }

    @objc private func copySourceWithLocation(_ sender: NSMenuItem) {
        if let expected = sender.representedObject as? SourceCopySelection, case .git = expected.payload {
            let board = NSPasteboard.general
            let changeCount = board.changeCount
            Task { @MainActor [weak self] in
                _ = await self?.copySourceWithGitLocation(from: sender, to: board, expectedChangeCount: changeCount)
            }
        } else if !copySourceWithLocation(from: sender, to: .general) {
            NSSound.beep()
        }
    }

    private func canCopySource(_ expected: SourceCopySelection) -> Bool {
        guard selectsText, !isRetired, expected.logicalDocument === sourceDocument,
            expected.displayDocument === document, let selection = currentSelection
        else { return false }
        return sourceCopyRanges(for: selection, in: expected.displayDocument) == expected.ranges
    }

    @discardableResult
    func copySourceWithLocation(from sender: NSMenuItem, to board: NSPasteboard) -> Bool {
        guard let expected = sender.representedObject as? SourceCopySelection, canCopySource(expected),
            case .text(let text) = expected.payload
        else { return false }
        board.clearContents()
        return board.setString(text, forType: .string)
    }

    /// Only an explicit Git copy action may inspect parent folders, and it never blocks the menu or the reader.
    @discardableResult
    func copySourceWithGitLocation(
        from sender: NSMenuItem, to board: NSPasteboard, expectedChangeCount: Int? = nil
    ) async -> Bool {
        guard let expected = sender.representedObject as? SourceCopySelection, canCopySource(expected),
            case .git(let url, let citation) = expected.payload
        else { return false }
        let changeCount = expectedChangeCount ?? board.changeCount
        guard board.changeCount == changeCount else { return false }
        let path = await Task.detached(priority: .userInitiated) { SourceLocationPath.gitRelative(url) }.value
        guard canCopySource(expected), board.changeCount == changeCount else { return false }
        guard let path else {
            onToast?(Toast(systemImage: "exclamationmark.triangle", title: String(localized: "Git Root Not Found")))
            return false
        }
        board.clearContents()
        return board.setString(citation.formatted(path: path), forType: .string)
    }

    private func copySourceSelection(_ selection: PDFSelection, from document: PDFDocument, to board: NSPasteboard)
        -> Bool
    {
        guard let sourceDocument, let pagePlan else { return false }
        guard
            let text = SourcePaperText.selected(
                selection, in: sourceDocument,
                logicalIndex: { page in pagePlan.logicalIndex(at: document.index(for: page)) }),
            !text.isEmpty
        else { return false }
        board.clearContents()
        return board.setString(text, forType: .string)
    }

    override func copy(_ sender: Any?) {
        copySelection(currentSelection, to: .general) { super.copy(sender) }
    }

    func copySelection(_ selection: PDFSelection?, to board: NSPasteboard, ordinaryCopy: () -> Void) {
        guard let selection else { return ordinaryCopy() }
        // Only pages belonging to the displayed PDF can be mapped or handed back to PDFKit for ordinary copy.
        guard let document, selection.pages.allSatisfy({ $0.document === document }) else { return }
        if copySourceSelection(selection, from: document, to: board) { return }
        guard !drawnChangeMarks.isEmpty, let sourceDocument, let pagePlan
        else {
            ordinaryCopy()
            return
        }
        // PDFKit can copy the screen's foreground color as rich text. Take the same ranges from the clean pages.
        let clean = PDFSelection(document: sourceDocument)
        for page in selection.pages {
            guard let index = pagePlan.logicalIndex(at: document.index(for: page)),
                let original = sourceDocument.page(at: index)
            else { continue }
            for offset in 0..<selection.numberOfTextRanges(on: page) {
                let range = selection.range(at: offset, on: page)
                if NSMaxRange(range) <= original.numberOfCharacters, let part = original.selection(for: range) {
                    clean.add(part)
                }
            }
        }
        guard let text = selection.string, !text.isEmpty else {
            ordinaryCopy()
            return
        }
        let content = clean.string == text ? clean.attributedString : nil
        board.clearContents()
        if !board.writeObjects([content ?? NSAttributedString(string: text)]) { ordinaryCopy() }
    }

    func configure(
        _ source: PDFDocument, at index: Int, options: ViewOptions, logicalMargin: CGFloat?,
        textScale: Double = 1, showsPageNumbers: Bool,
        changeMarks: [ChangeMark] = [], furniture: [Int: FurniturePlacement] = [:], keepsSpotInPage: Bool = false
    ) {
        guard
            sourceDocument !== source || self.options != options || self.logicalMargin != logicalMargin
                || self.textScale != textScale
                || self.showsPageNumbers != showsPageNumbers || self.changeMarks != changeMarks
                || self.furniture != furniture
        else { return }
        graphicHoverPoint = nil
        hideGraphicButton()
        pendingMenu?.cancel()
        let point = keepsSpotInPage && sourceDocument !== source ? currentDestination?.point : nil
        let position = sourceDocument === source ? currentPageIndex : index
        isUpdatingDocument = true
        self.logicalMargin = logicalMargin
        self.textScale = textScale
        self.showsPageNumbers = showsPageNumbers
        self.changeMarks = changeMarks
        self.furniture = furniture
        let revision = displayRevision
        self.options = options
        configureDisplay(options)
        show(source, at: position, since: revision)
        if let point, let pagePlan,
            let viewIndex = pagePlan.viewIndex(for: min(position, max(source.pageCount - 1, 0))),
            let page = document?.page(at: viewIndex)
        {
            go(to: PDFDestination(page: page, at: point))
        }
        isUpdatingDocument = false
        reportPage()
        scheduleReadingCheck()
    }

    private var backgroundBeforePageBreaks: NSColor?
    private var pageSize = CGSize(width: 595, height: 842)
    private var fittedSize = CGSize.zero
    private var isSettingScale = false
    private var magnifyMonitor: Any?
    private var wheelMonitor: Any?
    private var wheelSequence = WheelSequence()
    private var wheelTurner = WheelPageTurner()
    var wheelSensitivity: WheelPageTurner.Sensitivity = .normal {
        didSet { if oldValue != wheelSensitivity { wheelTurner = WheelPageTurner() } }
    }
    private var mouseDownEvent: NSEvent?
    private var didDrag = false
    /// The first click of this run of clicks followed a link, so the clicks after it are not a zoom or a page turn.
    private var clickFollowedLink = false
    /// Whether the current click or drag belongs to PDFKit's text selection; decided when the button goes down.
    private var dragSelectsText = false
    /// Dragging selects text instead of moving the window or panning the zoomed paper.
    var selectsText = false {
        didSet {
            guard selectsText != oldValue else { return }
            if !selectsText { clearSelection() } else { hideGraphicButton() }
            updateCursor()
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        #if DEBUG
            if ShownDocumentsProbe.path != nil {
                ShownDocumentsProbe.views.add(self)
                ShownDocumentsProbe.lifetimes[probeID] = .init(created: ProcessInfo.processInfo.systemUptime)
            }
        #endif
        linkDelegate.view = self
        delegate = linkDelegate
        pageOverlayViewProvider = proseUnderlines
        acceptsDraggedFiles = false
        autoScales = false
        displaysPageBreaks = false
        pageBreakMargins = NSEdgeInsetsZero
        pageShadowsEnabled = false
        wantsLayer = true
        // Page curl transitions run as Core Image filters on this view's layer.
        layerUsesCoreImageFilters = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(scaleDidChange), name: .PDFViewScaleChanged, object: self)
        center.addObserver(self, selector: #selector(pageDidChange), name: .PDFViewPageChanged, object: self)
        center.addObserver(
            self, selector: #selector(codeSelectionDidChange), name: .PDFViewSelectionChanged, object: self)
    }

    required init?(coder: NSCoder) { nil }

    override func retire() {
        guard !isRetired else { return }
        if let observedScroll {
            NotificationCenter.default.removeObserver(
                self, name: NSScrollView.willStartLiveScrollNotification, object: observedScroll)
        }
        observedScroll = nil
        super.retire()
        if changeController?.view === self { changeController?.view = nil }
        changeController = nil
        onFindHits = nil
        selectedCodeTask?.cancel()
        selectedCodeTask = nil
        selectedCodeMatches = []
        onPaperPress = nil
        onPageChange = nil
        onReadingSpot = nil
        onZoomChange = nil
        onTurn = nil
        onKey = nil
        onShortcut = nil
        allowsShortcutHandling = { false }
        onReadingJump = nil
        onToast = nil
        onDiagram = nil
        hideGraphicButton()
        pendingMenu?.cancel()
        pendingMenu = nil
        cancelTileRetirement?()
        cancelTileRetirement = nil
        findSearch?.cancel()
        findSearch = nil
        stopZoomReturn()
        updateMagnifyMonitor()
        updateWheelMonitor()
        let turning = paperRetention.entries.count > 2 ? turningDocument : nil
        // PDFKit's focused page view still belongs to this paper until its document is detached.
        if let window {
            if let initial = window.initialFirstResponder, initial === self || initial.isDescendant(of: self) {
                window.initialFirstResponder = nil
            }
            if let current = window.firstResponder as? NSView, current === self || current.isDescendant(of: self) {
                window.makeFirstResponder(nil)
            }
        }
        subviews.compactMap { $0 as? PaperSpotFrameView }.first?.dismiss()
        findHits = []
        highlightedSelections = nil
        clearSelection()
        proseUnderlines.show([])
        formulaIndex = nil
        // PDFKit notifies the installed provider and delegate as its page views leave the document.
        document = nil
        pageOverlayViewProvider = nil
        delegate = nil
        sourceDocument = nil
        // A gesture recognizer can retain its closed container. Unhook it from the discarded view.
        gestureRecognizers = []
        layer?.removeAllAnimations()
        nextKeyView = nil
        stopObservingPageLayout()
        holdDocumentsForRetiredTiles(turning: turning)
        paperRetention.removeAll()
    }

    isolated deinit {
        cancelTileRetirement?()
        #if DEBUG
            ShownDocumentsProbe.lifetimes[probeID]?.deinitialized = ProcessInfo.processInfo.systemUptime
        #endif
        if let magnifyMonitor { NSEvent.removeMonitor(magnifyMonitor) }
        if let wheelMonitor { NSEvent.removeMonitor(wheelMonitor) }
        zoomDisplayLink?.invalidate()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard !isRetired else { return }
        updateMagnifyMonitor()
        updateWheelMonitor()
        if window == nil {
            stopZoomReturn()
            if displayedZoom < 1 { setZoom(1, anchor: nil) }
            zoomState.endPinch()
        }
        // Arrow keys and the menu keys should work as soon as the window opens, without clicking the paper first.
        Task { @MainActor [weak self] in
            guard let self, !isRetired, let window, window.firstResponder === window || window.firstResponder == nil
            else { return }
            window.makeFirstResponder(self)
        }
    }

    var currentPageIndex: Int {
        guard let document, let page = readingPage else { return 0 }
        return pagePlan?.readingIndex(at: document.index(for: page)) ?? 0
    }

    /// The page the reader is on. In a continuous view PDFKit names the page filling most of the view, even when the
    /// view sits at the very start of a document whose first page is short (a small diagram before a tall one); the
    /// reader has not left the first page until its top scrolls out of sight, up or, zoomed in, to the side.
    /// Horizontal scrolling shows one page or spread to the window's width, so it keeps PDFKit's choice.
    private var readingPage: PDFPage? {
        guard options?.isContinuous == true, options?.scrollAxis == .vertical, let first = document?.page(at: 0),
            currentPage !== first
        else { return currentPage }
        let rect = convert(first.bounds(for: displayBox), from: first)
        let showsTop = rect.maxY <= bounds.maxY + 1 && rect.maxY > bounds.minY
        let showsAcross = rect.maxX > bounds.minX && rect.minX < bounds.maxX
        return showsTop && showsAcross ? first : currentPage
    }

    private weak var observedClip: NSClipView?
    private weak var observedScroll: NSScrollView?
    /// The page last reported and the document it was of: a check reports only when they change.
    private var reportedIndex: Int?
    private weak var reportedDocument: PDFDocument?
    private var readingCheck = 0
    private weak var readingCheckDocument: PDFDocument?

    /// PDFKit moves its current page while the paper is measured, scaled, switched or replaced; the pages it passes
    /// then are not where the reader is, so no page is reported until it is done.
    private var holdsPageReports: Bool {
        isRetired || isMeasuringFit || isUpdatingDocument || isSettingScale || isSwitchingSpreadMode
    }

    private func observeScrolling() {
        guard let scroll = documentView?.enclosingScrollView else { return }
        let clip = scroll.contentView
        let center = NotificationCenter.default
        if scroll !== observedScroll {
            if let observedScroll {
                center.removeObserver(self, name: NSScrollView.willStartLiveScrollNotification, object: observedScroll)
            }
            observedScroll = scroll
            center.addObserver(
                self, selector: #selector(manualScrollStarted), name: NSScrollView.willStartLiveScrollNotification,
                object: scroll)
        }
        guard clip !== observedClip else { return }
        if let observedClip {
            center.removeObserver(self, name: NSView.boundsDidChangeNotification, object: observedClip)
        }
        observedClip = clip
        clip.postsBoundsChangedNotifications = true
        center.addObserver(
            self, selector: #selector(clipDidScroll), name: NSView.boundsDidChangeNotification, object: clip)
    }

    @objc private func manualScrollStarted() {
        guard !isRetired else { return }
        changeController?.onManualScroll?()
    }

    @objc private func clipDidScroll() {
        if let point = graphicHoverPoint { updateGraphicHover(at: point) }
        if selectsText, currentSelection != nil { scheduleCodeMatches() }
        scheduleReadingCheck()
    }

    /// Looks at the first page's top again once the main loop is free, after a scroll or once a measure, a scale, a
    /// switch or a replacement is done. A scroll may come from inside SwiftUI's update of this view, which must not
    /// write back to the model; a burst of scrolls is looked at once, and a check for a replaced document is dropped.
    private func scheduleReadingCheck() {
        guard !isRetired else { return }
        readingCheck += 1
        let check = readingCheck
        readingCheckDocument = document
        // The run loop, not a task: it also turns while a modal session or a nested run loop is open.
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated { self?.checkReadingPage(check) }
        }
    }

    private func checkReadingPage(_ check: Int) {
        guard check == readingCheck, document === readingCheckDocument, !holdsPageReports else { return }
        reportReadingSpot()
        // PDFKit's own notice may have come, and been held back, while the paper was measured or scaled; it does not
        // come again, so the page is read anew rather than trusting that a notice will follow.
        guard currentPageIndex != reportedIndex || document !== reportedDocument else { return }
        reportPage()
    }

    private func reportPage() {
        let index = currentPageIndex
        reportedIndex = index
        reportedDocument = document
        onPageChange?(index)
        reportReadingSpot()
    }

    /// The point a third down the view, where the eye reads while the paper scrolls; steps of 2 % of a page keep a
    /// scroll from telling the model about every point.
    private func reportReadingSpot() {
        let spot = readingSpot
        guard spot != reportedSpot else { return }
        reportedSpot = spot
        onReadingSpot?(spot)
    }

    private var readingSpot: ReadingSpot? {
        guard options?.isContinuous == true, options?.scrollAxis == .vertical, let document, let plan = pagePlan
        else { return nil }
        let point = NSPoint(x: bounds.midX, y: bounds.maxY - bounds.height / 3)
        guard let page = page(for: point, nearest: true), let index = plan.readingIndex(at: document.index(for: page))
        else { return nil }
        let box = page.bounds(for: .mediaBox)
        guard box.height > 0 else { return nil }
        let onPaper = convert(point, to: page)
        let fraction = min(max((box.maxY - onPaper.y) / box.height, 0), 1)
        // At page fit the probe stands between the columns and means the first one. Only a horizontally cropped view
        // says how far across the reader is; the outline matches it against the page's actual columns.
        var across: Double?
        if convert(bounds, to: page).width < box.width, box.width > 0 {
            let x = Double(min(max((onPaper.x - box.minX) / box.width, 0), 1))
            across = (x * 50).rounded() / 50
        }
        return ReadingSpot(page: index, fraction: (fraction * 50).rounded() / 50, x: across)
    }

    func show(_ source: PDFDocument, at index: Int, since revision: UInt? = nil) {
        let previousRevision = revision ?? displayRevision
        let wasUpdating = isUpdatingDocument
        isUpdatingDocument = true
        defer {
            isUpdatingDocument = wasUpdating
            if !wasUpdating {
                reportPage()
                scheduleReadingCheck()
            }
        }
        let effectiveOptions =
            options
            ?? ViewOptions(
                layout: .single, scrollAxis: .vertical, transition: .instant, showsCoverAlone: false)
        setPageBreaks(
            source.pageCount > 1 && logicalMargin != nil && effectiveOptions.canJoinPages
                && !effectiveOptions.joinsPages)
        let sizes = (0..<source.pageCount).map { index in
            guard let page = source.page(at: index) else { return CGSize.zero }
            return PageSizes.displayed(page.bounds(for: .cropBox).size, rotation: page.rotation)
        }
        pageSize = PageSizes.representative(sizes)
        // Joined pages keep the margins their printed header and footer stand in.
        let keptEdges = furniture.mapValues { placement in
            ViewPageLayout.CropEdges(
                top: placement.lines.top.contains { !$0.isEmpty },
                bottom: placement.lines.bottom.contains { !$0.isEmpty })
        }
        let basePlan = ViewPageLayout(
            pageCount: source.pageCount, options: effectiveOptions, hasLogicalMargins: logicalMargin != nil,
            showsNumbers: showsPageNumbers, pageSizes: sizes, keptEdges: keptEdges, textScale: textScale)
        let trimmable = basePlan.trimmableBottomPages
        let trimmableTops = basePlan.trimmableTopPages
        let plan: ViewPageLayout
        if trimmable.isEmpty && trimmableTops.isEmpty {
            plan = basePlan
        } else {
            let contentBottoms = ViewPageDocument.contentBottoms(
                of: source, pages: trimmable, margin: logicalMargin ?? 0, changeMarks: changeMarks)
            plan = ViewPageLayout(
                pageCount: source.pageCount, options: effectiveOptions, hasLogicalMargins: logicalMargin != nil,
                showsNumbers: showsPageNumbers, pageSizes: sizes, keptEdges: keptEdges,
                contentBottoms: contentBottoms,
                headingStarts: ViewPageDocument.headingStarts(of: source, pages: trimmableTops), textScale: textScale)
        }
        let key = plan.documentKey(margin: Double(logicalMargin ?? 0))
        if sourceDocument === source, documentKey == key, drawnChangeMarks == changeMarks,
            drawnFurniture == furniture, document != nil
        {
            // Layout and navigation may change without touching page content or losing the PDFKit page cache.
            pagePlan = plan
            hideScrollersAndInsets()
            refit()
            goToPage(index: min(index, max(source.pageCount - 1, 0)))
            return
        }
        sourceDocument = source
        let copy: PDFDocument?
        if key.requiresCopy || !changeMarks.isEmpty || !furniture.isEmpty {
            if let retained = paperRetention.copy(for: source, key: key, marks: changeMarks, furniture: furniture) {
                copy = retained
            } else {
                copy = ViewPageDocument.make(
                    source, plan: plan, margin: logicalMargin ?? 0, changeMarks: changeMarks, furniture: furniture)
            }
        } else {
            copy = source
        }
        drawnChangeMarks = changeMarks
        drawnFurniture = furniture
        documentKey = copy != nil ? key : nil
        let document = copy ?? source
        pagePlan =
            copy != nil
            ? plan
            : ViewPageLayout(
                pageCount: source.pageCount,
                options: ViewOptions(
                    layout: .single, scrollAxis: .vertical, transition: effectiveOptions.transition,
                    showsCoverAlone: false), hasLogicalMargins: false, showsNumbers: showsPageNumbers)
        stopZoomReturn()
        // A replacement keeps the user's zoom, but must not inherit transient rubber or old gesture events.
        zoomState.replaceDocument()
        wheelTurner = WheelPageTurner()
        if self.document !== document {
            // Selection ranges and highlights refer to the outgoing PDF even when the new page text is identical.
            clearSelection()
            clearSelectedCodeMatches()
            highlightedSelections = nil
        }
        drawProse([])
        self.document = document
        setDisplay(\.displayBox, to: .cropBox)
        hideScrollersAndInsets()
        refit()
        goToPage(index: min(index, max(source.pageCount - 1, 0)))
        // The marks were selections of the pages just replaced.
        restartFind()
        rememberShownDocument(document, source: source, changesLayout: previousRevision != displayRevision)
    }

    private func rememberShownDocument(_ displayed: PDFDocument, source: PDFDocument, changesLayout: Bool) {
        guard
            paperRetention.remember(
                displayed, source: source, key: documentKey, marks: drawnChangeMarks, furniture: drawnFurniture,
                changesLayout: changesLayout, now: tileClock.now)
        else { return }
        retireUnusedDocuments()
    }

    private var turningDocument: PDFDocument? {
        let transition = layer?.animation(forKey: "transition") ?? layer?.animation(forKey: "pageTurn")
        return (transition?.delegate as? PageTurnDocuments)?.displayed
    }

    private func holdDocumentsForRetiredTiles(turning: PDFDocument?) {
        let batches = paperRetention.batchesForRetiredTiles(now: tileClock.now, turning: turning)
        // Detaching PDFView does not drain PDFKit's tile draws. Only the PDFs cross this boundary,
        // so the window, paper and renderers can go away while each batch waits out its own grace.
        for (deadline, documents) in batches {
            tileClock.schedule(at: deadline) { withExtendedLifetime(documents) {} }
        }
    }

    private func retireUnusedDocuments() {
        cancelTileRetirement?()
        cancelTileRetirement = nil
        guard paperRetention.entries.count > 2 else { return }

        let nextCheck = paperRetention.prune(now: tileClock.now, turning: turningDocument)
        if let nextCheck {
            cancelTileRetirement = tileClock.schedule(at: nextCheck) { [weak self] in
                self?.retireUnusedDocuments()
            }
        }
    }

    func apply(_ options: ViewOptions) {
        guard options != self.options else { return }
        if let sourceDocument {
            configure(
                sourceDocument, at: currentPageIndex, options: options, logicalMargin: logicalMargin,
                textScale: textScale, showsPageNumbers: showsPageNumbers, changeMarks: changeMarks,
                furniture: furniture)
        } else {
            self.options = options
            configureDisplay(options)
        }
    }

    private func configureDisplay(_ options: ViewOptions) {
        wheelTurner = WheelPageTurner()
        let mode: PDFDisplayMode =
            switch options.layout {
            case .single: options.isContinuous ? .singlePageContinuous : .singlePage
            case .spread: options.isContinuous ? .twoUpContinuous : .twoUp
            }
        setDisplay(\.displayMode, to: mode)
        setDisplay(\.displaysAsBook, to: false)
        setDisplay(\.displaysRTL, to: options.direction == .rightToLeft)
        setDisplay(\.displayDirection, to: options.scrollAxis == .vertical ? .vertical : .horizontal)
    }

    private func setPageBreaks(_ separated: Bool) {
        guard separated != displaysPageBreaks else { return }
        setDisplay(\.displaysPageBreaks, to: separated)
        if separated {
            backgroundBeforePageBreaks = backgroundColor
            backgroundColor = PrintPalette.stageColor
            // PDFKit's default breaks also inset the sides and narrow the paper.
            pageBreakMargins = NSEdgeInsets(top: 0, left: 0, bottom: 5, right: 0)
        } else if let backgroundBeforePageBreaks {
            backgroundColor = backgroundBeforePageBreaks
            self.backgroundBeforePageBreaks = nil
        }
    }

    private func setDisplay<Value: Equatable>(_ key: ReferenceWritableKeyPath<PDFView, Value>, to value: Value) {
        guard self[keyPath: key] != value else { return }
        // PDFKit can keep drawing displaced tiles even when the same document stays installed.
        paperRetention.holdDisplayed(document, now: tileClock.now)
        if document != nil { displayRevision &+= 1 }
        self[keyPath: key] = value
    }

    /// One page, or two side by side, at 100 %.
    var unitSize: CGSize {
        guard let options, options.layout != .single else { return pageSize }
        return CGSize(width: pageSize.width * 2, height: pageSize.height)
    }

    private var fittedUnitSize: CGSize {
        guard options?.isContinuous != true, let document, let currentPage else { return unitSize }
        let count = displayMode == .twoUp || displayMode == .twoUpContinuous ? 2 : 1
        let index = document.index(for: currentPage)
        let start = index - index % count
        var size = CGSize.zero
        for index in start..<min(start + count, document.pageCount) {
            guard let page = document.page(at: index) else { continue }
            let displayed = PageSizes.displayed(page.bounds(for: .cropBox).size, rotation: page.rotation)
            size.width += displayed.width
            size.height = max(size.height, displayed.height)
        }
        return size
    }

    private var fitScale: CGFloat {
        let unit = fittedUnitSize
        guard unit.width > 0, unit.height > 0, bounds.width > 0, bounds.height > 0 else { return 1 }
        return min(bounds.width / unit.width, bounds.height / unit.height)
    }

    override func layout() {
        super.layout()
        guard !isRetired else { return }
        hideScrollersAndInsets()
        observeScrolling()
        // Fit again when the window changes size; the zoom the user chose is relative to the fit.
        if bounds.size != fittedSize { refit() }
        changeController?.revealPendingChange()
    }

    /// The paper is the window: scroll bars would narrow it, and scrolling still works without them. PDFKit turns them
    /// back on by itself whenever the scroll view's bounds change, with no layout after it to turn them off again, so
    /// the scroll view keeps scrollers that take no room and draw nothing, whatever PDFKit asks of them.
    private func hideScrollersAndInsets() {
        guard let scrollView = documentView?.enclosingScrollView else { return }
        if !(scrollView.verticalScroller is InvisibleScroller) { scrollView.verticalScroller = InvisibleScroller() }
        if !(scrollView.horizontalScroller is InvisibleScroller) { scrollView.horizontalScroller = InvisibleScroller() }
        if scrollView.scrollerStyle != .overlay { scrollView.scrollerStyle = .overlay }
        // Under the hidden title bar, the scroll view would inset the paper by the title bar's height.
        if scrollView.automaticallyAdjustsContentInsets {
            let index = currentPageIndex
            scrollView.automaticallyAdjustsContentInsets = false
            scrollView.contentInsets = NSEdgeInsetsZero
            goToPage(index: index)
        }
    }

    #if DEBUG
        fileprivate func showSnapshotPage(_ index: Int) -> Bool {
            guard let pagePlan, let slot = pagePlan.viewIndex(for: index),
                let first = pagePlan.readingIndex(at: slot)
            else { return false }
            goToPage(index: index)
            // A sliver of the next page can already be visible in continuous mode.
            return currentPageIndex == first && isLogicalPageVisible(index)
        }

        func alignSnapshotPaper() {
            // Intermediate resize fits can fall inside refit's dead band. Apply the final geometry exactly once.
            let unit = fittedUnitSize
            guard bounds.width > 1, bounds.height > 1, unit.width > 0, unit.height > 0,
                document != nil, let backing = window?.backingScaleFactor, backing > 0
            else { return }
            let fit = min(
                (bounds.width * backing).rounded() / (unit.width * backing),
                (bounds.height * backing).rounded() / (unit.height * backing))
            let target = max(fit * displayedZoom, 0.01)
            if scaleFactor != target {
                isSettingScale = true
                scaleFactor = target
                isSettingScale = false
                scheduleReadingCheck()
            }
            layoutDocumentView()
            guard let clip = documentView?.enclosingScrollView?.contentView else { return }
            let offset = clip.bounds.origin
            let aligned = CGPoint(
                x: (offset.x * backing).rounded() / backing, y: (offset.y * backing).rounded() / backing)
            let origin = clip.constrainBoundsRect(CGRect(origin: aligned, size: clip.bounds.size)).origin
            if clip.bounds.origin != origin { clip.scroll(to: origin) }
        }
    #endif

    private func refit() {
        guard !isSettingScale, bounds.width > 1, bounds.height > 1 else { return }
        fittedSize = bounds.size
        let target = max(fitScale * displayedZoom, 0.01)
        guard abs(scaleFactor - target) > 0.0005 else { return }
        // PDFKit keeps the centre in place when the scale changes; keep the top-left of the view instead, so that
        // fitting a resized window does not scroll the reader away from the start of the page.
        let destination = currentDestination
        isSettingScale = true
        scaleFactor = target
        isSettingScale = false
        scheduleReadingCheck()
        if let destination { go(to: destination) }
        // A new scale can bring PDFKit's scroll bars back over the paper.
        hideScrollersAndInsets()
    }

    override func magnify(with event: NSEvent) {
        magnify(
            by: event.magnification, at: convert(event.locationInWindow, from: nil), phase: event.phase,
            time: event.timestamp)
    }

    override func smartMagnify(with event: NSEvent) {
        setZoom(isZoomed ? 1 : 2, anchor: convert(event.locationInWindow, from: nil))
    }

    /// PDFKit's scroll view takes pinches before this view sees them and rescales by itself, which the fit then undid,
    /// so a pinch snapped back. Taking the gestures before PDFKit makes every zoom this view's own.
    private func updateMagnifyMonitor() {
        guard !isRetired, window != nil else {
            if let magnifyMonitor { NSEvent.removeMonitor(magnifyMonitor) }
            magnifyMonitor = nil
            return
        }
        // Local event monitors run synchronously in AppKit's main-thread event dispatch.
        guard magnifyMonitor == nil else { return }
        magnifyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.magnify, .smartMagnify]) { [weak self] event in
            let handled = MainActor.assumeIsolated { self?.handleZoomGesture(event) ?? false }
            return handled ? nil : event
        }
    }

    /// Zooms for a pinch or a smart zoom over the paper and reports whether it did.
    private func handleZoomGesture(_ event: NSEvent) -> Bool {
        guard event.window === window else { return false }
        // Keep the rest of an accepted pinch, including its end, even when the pointer crosses a panel.
        let continuingPinch = event.type == .magnify && zoomState.isPinching && !event.phase.contains(.began)
        guard continuingPinch || isPaper(atWindowPoint: event.locationInWindow) else { return false }
        let point = convert(event.locationInWindow, from: nil)
        if event.type == .magnify {
            magnify(by: event.magnification, at: point, phase: event.phase, time: event.timestamp)
        } else {
            setZoom(isZoomed ? 1 : 2, anchor: point)
        }
        return true
    }

    /// Whether this point of the window shows the paper itself, not the band or a panel laid over it: the monitor sees
    /// every gesture of the window, and those over the panels are theirs.
    func isPaper(atWindowPoint point: NSPoint) -> Bool {
        guard let content = window?.contentView, !isHiddenOrHasHiddenAncestor else { return false }
        let location = content.superview?.convert(point, from: nil) ?? point
        guard let hit = content.hitTest(location) else { return false }
        return hit === self || hit.isDescendant(of: self)
    }

    /// Follows the fingers: each step of a pinch scales the zoom around the pointer, and the zoom stays where the
    /// fingers leave it.
    func magnify(by magnification: CGFloat, at anchor: NSPoint) {
        setZoom(zoom * (1 + Double(magnification)), anchor: anchor)
    }

    func magnify(by magnification: CGFloat, at anchor: NSPoint, phase: NSEvent.Phase, time: Double) {
        if phase.isEmpty {
            guard !zoomState.ignoresPinchRemainder else { return }
            magnify(by: magnification, at: anchor)
            return
        }
        if phase.contains(.began) {
            stopZoomReturn()
            zoomState.beginPinch(at: time)
        }
        guard zoomState.isPinching else { return }
        let ended = phase.contains(.ended) || phase.contains(.cancelled)
        defer { if ended { zoomState.endPinch() } }
        guard !zoomState.ignoresPinchRemainder else { return }
        let detectorPhase: PinchFlickDetector.Phase =
            phase.contains(.cancelled) ? .cancelled : ended ? .ended : .changed
        let step = zoomState.advancePinch(by: Double(magnification), phase: detectorPhase, at: time)
        setDisplayedZoom(step.displayedZoom, anchor: anchor)
        if zoomState.shouldReturnToFit(flicked: step.flicked, ended: ended) {
            zoomState.ignoreRemainingPinch()
            returnToFit()
        }
    }

    @objc private func scaleDidChange() {
        hideGraphicButton()
        // PDFKit also rescales on its own, for example when the display mode changes; the zoom stays the user's.
        guard !isRetired, !isSettingScale, fitScale > 0 else { return }
        refit()
    }

    @objc private func pageDidChange() {
        hideGraphicButton()
        guard !holdsPageReports else { return }
        if selectsText, currentSelection != nil { scheduleCodeMatches() }
        // PDFKit may turn pages itself, such as onto the blank before the cover or past the cover while showing one
        // page; show what the reader expects there.
        if let document, let page = currentPage, options?.layout == .spread, options?.isContinuous != true {
            let index = document.index(for: page)
            let narrow = isNarrowCover(at: index)
            if narrow != (displayMode == .singlePage) || (narrow && index == 0) {
                goToPage(index: pagePlan?.readingIndex(at: index) ?? 0)
                // Going to the page PDFKit already shows may post no notification of its own.
                reportPage()
                return
            }
        }
        if options?.isContinuous != true { refit() }
        reportPage()
    }

    // MARK: - Zoom

    func stepZoom(up: Bool) {
        setZoom(zoomState.step(up: up), anchor: nil)
    }

    /// Changes the zoom while keeping the point under `anchor` (view coordinates) in place.
    func setZoom(_ value: Double, anchor: NSPoint?) {
        stopZoomReturn()
        zoomState.interruptPinch()
        setDisplayedZoom(PaperZoomState.clamp(value), anchor: anchor)
    }

    private func setDisplayedZoom(_ value: Double, anchor: NSPoint?, notify: Bool = true) {
        let previousZoom = zoom
        zoomState.setDisplayed(value)
        defer {
            // Rubber-band values are presentation only; the model must never persist a zoom below fit.
            if notify && previousZoom != zoom { onZoomChange?(zoom) }
        }
        guard let documentView, let scrollView = documentView.enclosingScrollView else {
            refit()
            return
        }
        let clip = scrollView.contentView
        let anchorInView = anchor ?? NSPoint(x: bounds.midX, y: bounds.midY)
        // Remember the anchor as a point of its page: the document view's own coordinates do not scale with the zoom
        // by a plain ratio (the pages are centred and padded), so scaling them moved the paper under the pointer.
        guard let page = page(for: anchorInView, nearest: true) else {
            refit()
            return
        }
        let anchorOnPage = convert(anchorInView, to: page)
        refit()
        let actual = clip.convert(convert(anchorOnPage, from: page), from: self)
        let target = clip.convert(anchorInView, from: self)
        let origin = NSPoint(x: clip.bounds.minX + actual.x - target.x, y: clip.bounds.minY + actual.y - target.y)
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin)
        scrollView.reflectScrolledClipView(clip)
    }

    private func stopZoomReturn() {
        zoomDisplayLink?.invalidate()
        zoomDisplayLink = nil
        zoomReturn = nil
    }

    private func returnToFit() {
        stopZoomReturn()
        guard !shouldReduceMotion(), displayedZoom != 1,
            let page = currentPage, let clip = documentView?.enclosingScrollView?.contentView
        else {
            setDisplayedZoom(1, anchor: nil)
            return
        }
        let startZoom = displayedZoom
        let startOrigin = clip.bounds.origin
        let pagePoint = page.bounds(for: displayBox).origin
        let start = convert(pagePoint, from: page)
        // Ask PDFKit for the exact fitted destination (also valid in continuous and facing-page modes),
        // then restore before drawing. No transient fitted state is sent to the document model.
        isMeasuringFit = true
        setDisplayedZoom(1, anchor: nil, notify: false)
        let end = convert(pagePoint, from: page)
        setDisplayedZoom(startZoom, anchor: nil, notify: false)
        clip.scroll(to: startOrigin)
        documentView?.enclosingScrollView?.reflectScrolledClipView(clip)
        isMeasuringFit = false
        scheduleReadingCheck()
        zoomReturn = ZoomReturn(
            path: PinchZoom.Return(startZoom: startZoom), startedAt: CACurrentMediaTime(), page: page,
            pagePoint: pagePoint, start: start, end: end)
        let link = displayLink(
            target: ZoomDisplayLinkTarget(view: self), selector: #selector(ZoomDisplayLinkTarget.tick(_:)))
        zoomDisplayLink = link
        link.add(to: .main, forMode: .common)
    }

    /// Shared by the display-link callback and deterministic tests, with elapsed time in seconds.
    func advanceZoomReturn(elapsed: Double) {
        guard let animation = zoomReturn else { return }
        let value = animation.path.zoom(elapsed: elapsed)
        setDisplayedZoom(value, anchor: nil)
        if let scrollView = documentView?.enclosingScrollView {
            let clip = scrollView.contentView
            let desired = NSPoint(
                x: animation.path.position(start: animation.start.x, end: animation.end.x, zoom: value),
                y: animation.path.position(start: animation.start.y, end: animation.end.y, zoom: value))
            let actual = clip.convert(convert(animation.pagePoint, from: animation.page), from: self)
            let target = clip.convert(desired, from: self)
            let origin = NSPoint(x: clip.bounds.minX + actual.x - target.x, y: clip.bounds.minY + actual.y - target.y)
            clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin)
            scrollView.reflectScrolledClipView(clip)
        }
        if elapsed >= PinchZoom.Return.duration { stopZoomReturn() }
    }

    private var isZoomed: Bool { zoomState.isZoomed }

    // MARK: - Turning pages

    func goToPage(index: Int, in source: PDFDocument? = nil) {
        guard source == nil || sourceDocument === source else { return }
        guard let document, let pagePlan, let requested = pagePlan.viewIndex(for: index),
            let first = pagePlan.readingIndex(at: requested), let viewIndex = pagePlan.viewIndex(for: first),
            let page = document.page(at: viewIndex)
        else { return }
        finishZoomReturnForNavigation()
        applySpreadMode(narrow: isNarrowCover(at: viewIndex))
        go(to: page)
        if options?.isContinuous != true { refit() }
    }

    fileprivate func goToDiffPosition(on index: Int, top: Double) {
        guard top.isFinite, let slot = pagePlan?.viewIndex(for: index), let page = document?.page(at: slot) else {
            return
        }
        let crop = page.bounds(for: displayBox)
        go(to: PDFDestination(page: page, at: CGPoint(x: crop.minX, y: crop.maxY - min(1, max(0, top)) * crop.height)))
    }

    fileprivate func revealChange(on index: Int, pinnedBandHeight: CGFloat) {
        goToPage(index: index)
        guard isZoomed || pinnedBandHeight > 0, let pagePlan, let slot = pagePlan.viewIndex(for: index),
            let page = document?.page(at: slot), let original = sourceDocument?.page(at: index),
            let scroll = documentView?.enclosingScrollView
        else { return }
        layoutDocumentView()
        let scale = pagePlan.scale(at: slot)
        let transform = CGAffineTransform(scaleX: scale, y: scale)
        let crop = original.bounds(for: .cropBox)
        // Deletion marks can be appended after later paragraphs. Follow the first visible mark in reading order.
        let visibleBox = page.bounds(for: .cropBox)
        let frames = changeMarks.lazy.filter { $0.pageIndex == index }.map {
            $0.highlight(in: crop).applying(transform).intersection(visibleBox)
        }
        guard
            let first = frames.filter({ !$0.isEmpty }).min(by: {
                $0.maxY == $1.maxY ? $0.minX < $1.minX : $0.maxY > $1.maxY
            })
        else { return }

        let clip = scroll.contentView
        let viewport = convert(clip.bounds, from: clip)
        let frame = convert(first, from: page)
        let mark = CGRect(
            x: frame.minX - viewport.minX, y: isFlipped ? frame.minY - viewport.minY : viewport.maxY - frame.maxY,
            width: frame.width, height: frame.height)
        let target = ChangeNavigation.targetViewport(
            for: mark, size: viewport.size, zoomed: isZoomed, pinnedBandHeight: pinnedBandHeight)
        guard target.origin != .zero else { return }
        let moved = viewport.offsetBy(dx: target.minX, dy: isFlipped ? target.minY : -target.minY)
        clip.scroll(to: clip.constrainBoundsRect(clip.convert(moved, from: self)).origin)
        scroll.reflectScrolledClipView(clip)
    }

    override func go(to page: PDFPage) {
        super.go(to: page)
        alignHorizontalScroll(to: page)
    }

    override func go(to destination: PDFDestination) {
        if isTrackingSelectionLink, let page = destination.page, let document, page.document === document,
            let target = pagePlan?.readingIndex(at: document.index(for: page))
        {
            onReadingJump?(target)
        }
        super.go(to: destination)
        if let page = destination.page { alignHorizontalScroll(to: page) }
    }

    /// In one page after another across the window, PDFKit moves its current page but not the paper.
    private func alignHorizontalScroll(to page: PDFPage) {
        guard let options, options.isSinglePageContinuous, options.scrollAxis == .horizontal,
            let scrollView = documentView?.enclosingScrollView
        else { return }
        layoutDocumentView()
        let clip = scrollView.contentView
        var origin = clip.convert(convert(page.bounds(for: displayBox), from: page).origin, from: self)
        origin.y = clip.bounds.minY
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin)
        scrollView.reflectScrolledClipView(clip)
    }

    /// The cover of a paged spread, shown alone: the view copy puts a blank page before it (view index 0), and the
    /// cover itself is view index 1.
    private func isNarrowCover(at viewIndex: Int) -> Bool {
        guard narrowsLoneCover, let options, let pagePlan,
            options.layout == .spread, options.showsCoverAlone, !options.isContinuous,
            pagePlan.logicalIndex(at: 0) == nil
        else { return false }
        return viewIndex < 2
    }

    /// PDFKit shows two pages side by side or one; the lone cover takes one so that the window can be one page wide
    /// instead of showing a blank page beside it.
    private func applySpreadMode(narrow: Bool) {
        guard let options, options.layout == .spread, !options.isContinuous else { return }
        let mode: PDFDisplayMode = narrow ? .singlePage : .twoUp
        guard displayMode != mode else { return }
        isSwitchingSpreadMode = true
        setDisplay(\.displayMode, to: mode)
        isSwitchingSpreadMode = false
        scheduleReadingCheck()
    }

    func turnPage(forward: Bool) {
        guard let options else { return }
        // The turn starts from the page shown when it was asked for: ending a zoom return changes the view, and with
        // it which page reads as current.
        let next = readingPage.flatMap { page in
            document.flatMap { pagePlan?.adjacentReadingIndex(at: $0.index(for: page), forward: forward) }
        }
        finishZoomReturnForNavigation()
        guard let next else { return }
        addTransition(forward: forward, options: options)
        goToPage(index: next)
        onTurn?()
    }

    private func finishZoomReturnForNavigation() {
        guard isReturningToFit else { return }
        // Only explicit navigation settles the return; PDFKit's scale-driven page notifications must not. The page
        // kept is the one the band shows, so that a turn starts from it rather than from PDFKit's choice.
        let page = readingPage
        setZoom(1, anchor: nil)
        // Fitting a continuous document may change currentPage; a relative turn must still start at the old page.
        if let page { go(to: page) }
    }

    private func addTransition(forward: Bool, options: ViewOptions) {
        guard !options.isContinuous, !shouldReduceMotion(), let layer else {
            return
        }
        let transition = CATransition()
        transition.duration = 0.28 * Self.animationScale
        transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        // The next page comes from the side the book opens towards.
        let nextFromRight = options.direction == .leftToRight
        switch options.transition {
        case .scroll, .instant:
            return
        case .slide, .cover, .reveal:
            transition.type = options.transition == .cover ? .moveIn : options.transition == .reveal ? .reveal : .push
            transition.subtype =
                switch options.slideEdge(forward: forward) {
                case .left: .fromLeft
                case .right: .fromRight
                case .top: .fromTop
                case .bottom: .fromBottom
                }
        case .fade:
            transition.type = .fade
        case .wipe:
            guard let filter = CIFilter(name: "CISwipeTransition") else {
                transition.type = .fade
                break
            }
            filter.setDefaults()
            let angle: Double =
                switch options.slideEdge(forward: forward) {
                case .right: .pi
                case .left: 0
                case .bottom: .pi / 2
                case .top: -.pi / 2
                }
            filter.setValue(angle, forKey: kCIInputAngleKey)
            filter.setValue(CIVector(cgRect: bounds), forKey: kCIInputExtentKey)
            filter.setValue(24, forKey: "inputWidth")
            transition.filter = filter
        case .zoom:
            transition.type = .fade
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = forward ? 0.96 : 1.04
            scale.toValue = 1
            scale.duration = transition.duration
            scale.timingFunction = transition.timingFunction
            layer.add(scale, forKey: "pageTurnScale")
        case .pageCurl:
            let curl = PageCurl(forward: forward, nextFromRight: nextFromRight)
            guard let filter = curl.filter(extent: layer.bounds) else {
                transition.type = .fade
                break
            }
            transition.filter = filter
            transition.duration = PageCurl.duration * Self.animationScale
            transition.timingFunction = PageCurl.timing
        }
        #if DEBUG
            if let progress = Self.frozenTurnProgress {
                transition.speed = 0
                transition.timeOffset = progress * transition.duration
            }
        #endif
        if let document { transition.delegate = PageTurnDocuments(document, source: sourceDocument) }
        layer.add(transition, forKey: "pageTurn")
    }

    // MARK: - Events

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }

    private func updateWheelMonitor() {
        guard !isRetired, window != nil else {
            if let wheelMonitor { NSEvent.removeMonitor(wheelMonitor) }
            wheelMonitor = nil
            wheelSequence = WheelSequence()
            wheelTurner = WheelPageTurner()
            return
        }
        // The return value consumes the event during the same main-thread dispatch.
        guard wheelMonitor == nil else { return }
        // PDFKit's inner scroll view can consume wheel events before the PDFView override.
        wheelMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            let handled = MainActor.assumeIsolated { self?.handleWheelEvent(event) ?? false }
            return handled ? nil : event
        }
    }

    /// Shared by the local monitor and responder fallback; hit testing excludes overlay controls.
    func handleWheelEvent(_ event: NSEvent) -> Bool {
        let phase: WheelPageTurner.Phase
        if event.momentumPhase.contains(.ended) || event.momentumPhase.contains(.cancelled) {
            phase = .momentumEnded
        } else if !event.momentumPhase.isEmpty {
            phase = .momentum
        } else if event.phase.contains(.cancelled) {
            phase = .cancelled
        } else if event.phase.contains(.ended) {
            phase = .ended
        } else if event.phase.contains(.began) {
            phase = .began
        } else if !event.phase.isEmpty {
            phase = .changed
        } else {
            phase = .discrete
        }
        let canTurn = options?.isContinuous == false && !isZoomed && !zoomState.isPinching && !isReturningToFit
        let command = event.modifierFlags.contains(.command)
        // Observe starts and ends even outside the paper. Current pointer position cannot steal momentum.
        let ownership = wheelSequence.update(
            phase: phase, timestamp: event.timestamp,
            startsOnPaper: event.window === window && isPaper(atWindowPoint: event.locationInWindow)
                && (command || canTurn))
        if ownership.startsSequence { wheelTurner.beginSequence() }
        guard ownership.owns, event.window === window else { return false }
        if phase == .momentum || phase == .momentumEnded { return true }
        if command {
            let anchor = convert(event.locationInWindow, from: nil)
            setZoom(zoom * exp(Double(event.scrollingDeltaY) * 0.01), anchor: anchor)
            return true
        }
        guard canTurn, let options else { return true }
        let horizontal = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
        // Discrete mice report lines; trackpads report precise point travel.
        let delta =
            phase == .discrete
            ? (horizontal ? event.deltaX : event.deltaY)
            : (horizontal ? event.scrollingDeltaX : event.scrollingDeltaY)
        let sign: Double = horizontal && options.direction == .rightToLeft ? 1 : -1
        if let forward = wheelTurner.update(
            delta: Double(delta) * sign, phase: phase, timestamp: event.timestamp, sensitivity: wheelSensitivity)
        {
            turnPage(forward: forward)
        }
        return true
    }

    override func scrollWheel(with event: NSEvent) {
        pendingMenu?.cancel()
        if !handleWheelEvent(event) { super.scrollWheel(with: event) }
    }

    var shortcutRegion: ShortcutRegion { selectsText ? .paperSelection : .paperReading }

    /// Both the application monitor and the responder fallback use this same operation adapter.
    func performShortcut(_ operation: ShortcutOperationID, event: NSEvent) {
        guard let options else { return }
        switch operation {
        case .readingLeft: turnPage(forward: options.direction == .rightToLeft)
        case .readingRight: turnPage(forward: options.direction != .rightToLeft)
        case .readingPrevious, .readingNext:
            if options.isContinuous || isZoomed {
                // Keep PDFKit's scrolling for the default vertical arrows and Space. A replacement key has
                // the same meaning, so use the responder's scroll action rather than interpreting its letter.
                if let key = ShortcutDispatcher.combination(event, allowsBareKeys: true),
                    ShortcutDefaults.keys(for: operation).contains(key)
                {
                    passKeyToPDFKit(event)
                } else if operation == .readingNext {
                    scrollPageDown(nil)
                } else {
                    scrollPageUp(nil)
                }
            } else {
                turnPage(forward: operation == .readingNext)
            }
        case .readingPageUp: performNativeNavigation(.pageUp, code: 116, event: event)
        case .readingPageDown: performNativeNavigation(.pageDown, code: 121, event: event)
        case .readingFirst: performNativeNavigation(.home, code: 115, event: event)
        case .readingLast: performNativeNavigation(.end, code: 119, event: event)
        default: onShortcut?(operation)
        }
    }

    /// Invoke PDFKit's existing navigation without posting a key to the application or its menus. Default events
    /// go through unchanged; a replacement key asks PDFKit for the same named navigation, never for its new letter.
    private func performNativeNavigation(_ key: ShortcutNamedKey, code: UInt16, event: NSEvent) {
        if ShortcutDispatcher.combination(event, allowsBareKeys: true) == ShortcutCombination(key: .named(key)) {
            passKeyToPDFKit(event)
            return
        }
        guard let text = ShortcutMenuKey.character(.named(key)),
            let native = NSEvent.keyEvent(
                with: .keyDown, location: event.locationInWindow, modifierFlags: [], timestamp: event.timestamp,
                windowNumber: event.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
                isARepeat: event.isARepeat, keyCode: code)
        else { return }
        passKeyToPDFKit(native)
    }

    override func keyDown(with event: NSEvent) {
        pendingMenu?.cancel()
        if dispatchKey(event) { return }
        guard !shortcutController.hotKeys.isRecording, window?.attachedSheet == nil, NSApp.modalWindow == nil,
            allowsShortcutHandling(), ShortcutSurfaceKeys.owner(of: window?.firstResponder) === self
        else {
            passKeyToPDFKit(event)
            return
        }
        // Tab remains a fixed contextual alias; keyboard-access navigation takes precedence.
        if event.specialKey != .tab || !fullKeyboardAccess() {
            if onKey?(event) == true { return }
        }
        if let operation = ShortcutSurfaceKeys.match(event, region: shortcutRegion, controller: shortcutController) {
            performShortcut(operation, event: event)
            return
        }
        // A moved/cleared reading or zoom key must not revive PDFKit's internal binding. Selection navigation
        // remains native; its region excludes unmodified navigation bindings.
        if let key = ShortcutDispatcher.combination(event, allowsBareKeys: true),
            ShortcutDispatcher.blocksNativePaperKey(key, region: shortcutRegion)
        {
            return
        }
        passKeyToPDFKit(event)
    }

    private func passKeyToPDFKit(_ event: NSEvent) {
        if event.specialKey == .home { onReadingJump?(0) }
        if event.specialKey == .end, let sourceDocument { onReadingJump?(sourceDocument.pageCount - 1) }
        if let nativeKeyHandler { nativeKeyHandler(event) } else { super.keyDown(with: event) }
    }

    /// Option swaps the two drags for as long as it is held, so a word can be copied without switching modes.
    func selectsText(for event: NSEvent) -> Bool {
        selectsText != event.modifierFlags.contains(.option)
    }

    /// With Option held PDFKit would select a rectangle; here Option only means "select text for now".
    static func withoutOption(_ event: NSEvent) -> NSEvent {
        guard event.modifierFlags.contains(.option) else { return event }
        return NSEvent.mouseEvent(
            with: event.type, location: event.locationInWindow, modifierFlags: event.modifierFlags.subtracting(.option),
            timestamp: event.timestamp, windowNumber: event.windowNumber, context: nil, eventNumber: event.eventNumber,
            clickCount: event.clickCount, pressure: event.pressure) ?? event
    }

    private var isTrackingSelectionLink = false

    override func mouseDown(with event: NSEvent) {
        onPaperPress?()
        pendingMenu?.cancel()
        window?.makeFirstResponder(self)
        dragSelectsText = selectsText(for: event)
        if dragSelectsText {
            // Record only a destination actually followed, not a drag or a cancelled link click.
            isTrackingSelectionLink = link(at: convert(event.locationInWindow, from: nil)) != nil
            defer { isTrackingSelectionLink = false }
            // PDFKit selects by drag, words by double-click and lines by triple-click; no page turns or zoom here. It
            // tracks the drag in a loop of its own and returns when the button goes up.
            mouseDownEvent = nil
            super.mouseDown(with: Self.withoutOption(event))
            return
        }
        if event.clickCount > 1, clickFollowedLink {
            mouseDownEvent = nil
            return
        }
        clickFollowedLink = false
        if event.clickCount == 2 {
            setZoom(isZoomed ? 1 : 2, anchor: convert(event.locationInWindow, from: nil))
            mouseDownEvent = nil
            return
        }
        mouseDownEvent = event
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        if dragSelectsText {
            super.mouseDragged(with: event)
            return
        }
        guard let start = mouseDownEvent else { return }
        let distance = hypot(
            event.locationInWindow.x - start.locationInWindow.x, event.locationInWindow.y - start.locationInWindow.y)
        if !didDrag, distance < 3 { return }
        if !isZoomed {
            // The paper is the window: dragging it moves the window, as in QuickTime Player.
            mouseDownEvent = nil
            window?.performDrag(with: start)
            return
        }
        didDrag = true
        guard let clip = documentView?.enclosingScrollView?.contentView else { return }
        var origin = clip.bounds.origin
        // The deltas are points of the window, and a magnified paper's own points are smaller: taken as they are,
        // the paper ran ahead of the pointer by the zoom.
        let scale = clip.convert(NSSize(width: 1, height: 1), from: nil)
        origin.x -= event.deltaX * scale.width
        origin.y += (clip.isFlipped ? -event.deltaY : event.deltaY) * scale.height
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin)
        documentView?.enclosingScrollView?.reflectScrolledClipView(clip)
    }

    override func mouseUp(with event: NSEvent) {
        if dragSelectsText {
            dragSelectsText = false
            super.mouseUp(with: event)
            return
        }
        defer { mouseDownEvent = nil }
        guard let start = mouseDownEvent, !didDrag else { return }
        // A link wins over the edge it may lie on: the reader aimed at the link, not at the margin.
        if let link = link(at: convert(start.locationInWindow, from: nil)) {
            clickFollowedLink = true
            follow(link)
            return
        }
        guard let options, !options.isContinuous, !isZoomed else { return }
        // Clicking near the left or right edge turns the page towards that side.
        let x = convert(event.locationInWindow, from: nil).x
        let edge = bounds.width * 0.15
        let rightToLeft = options.direction == .rightToLeft
        if x < edge {
            turnPage(forward: rightToLeft)
        } else if x > bounds.width - edge {
            turnPage(forward: !rightToLeft)
        }
    }

    // MARK: - Links

    /// The link under a point of this view. PDFKit follows links only while it tracks the mouse itself, which is
    /// the text selection; an ordinary click is handled here, so the link has to be found here too.
    func link(at point: NSPoint) -> PDFAnnotation? {
        guard let page = page(for: point, nearest: false),
            let annotation = page.annotation(at: convert(point, to: page)), annotation.type == "Link",
            annotation.action != nil || annotation.destination != nil || annotation.url != nil
        else { return nil }
        return annotation
    }

    private func follow(_ link: PDFAnnotation) {
        let destination = link.destination ?? (link.action as? PDFActionGoTo)?.destination
        if let destination, let page = destination.page, let document, page.document === document {
            if let target = pagePlan?.readingIndex(at: document.index(for: page)) { onReadingJump?(target) }
            if let options, !options.isContinuous, !isZoomed,
                let target = pagePlan?.readingIndex(at: document.index(for: page))
            {
                // Whole pages are turned the way the keys turn them, so a spread and its lone cover stay right.
                guard target != currentPageIndex else { return }
                addTransition(forward: target > currentPageIndex, options: options)
                goToPage(index: target)
                onTurn?()
            } else {
                go(to: destination)
            }
        } else if let action = link.action {
            // PDFKit hands a URL to the delegate, the same way as for a click while selecting text.
            perform(action)
        } else if let url = link.url {
            perform(PDFActionURL(url: url))
        }
    }

    // MARK: - Cursor

    /// PDFKit shows an I-beam over text; without the selection mode a drag moves the window, so the paper shows the
    /// arrow instead, or the open hand while a drag pans the zoomed paper.
    private var paperCursor: NSCursor { isZoomed ? .openHand : .arrow }

    /// The cursor over a point of the paper when a drag does not select text: a click follows a link, so a link
    /// shows the pointing hand in every mode.
    func cursor(at point: NSPoint) -> NSCursor {
        link(at: point) != nil ? .pointingHand : paperCursor
    }

    override func mouseMoved(with event: NSEvent) {
        if isPaper(atWindowPoint: event.locationInWindow) {
            let point = convert(event.locationInWindow, from: nil)
            updateGraphicHover(at: point)
        } else {
            graphicHoverPoint = nil
            hideGraphicButton()
        }
        setCursor(for: event) { super.mouseMoved(with: event) }
    }

    override func cursorUpdate(with event: NSEvent) {
        setCursor(for: event) { super.cursorUpdate(with: event) }
    }

    private func setCursor(for event: NSEvent, selecting: () -> Void) {
        let point = convert(event.locationInWindow, from: nil)
        if link(at: point) != nil {
            NSCursor.pointingHand.set()
        } else if selectsText(for: event) {
            selecting()
        } else {
            paperCursor.set()
        }
    }

    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        updateCursor(modifierFlags: event.modifierFlags)
    }

    private func updateCursor(modifierFlags: NSEvent.ModifierFlags = NSEvent.modifierFlags) {
        guard let window, window.isKeyWindow else { return }
        // The band and the panels lie over the paper; the cursor over them is theirs.
        let location = window.mouseLocationOutsideOfEventStream
        guard isPaper(atWindowPoint: location) else { return }
        let point = convert(location, from: nil)
        if link(at: point) == nil, selectsText != modifierFlags.contains(.option) {
            setCursorFor(areaOfInterest(for: point))
        } else {
            cursor(at: point).set()
        }
    }

    override func selectAll(_ sender: Any?) {
        // Select All would highlight every word while a drag still moves the window.
        guard selectsText else { return }
        super.selectAll(sender)
    }
}

extension PaperPDFView {
    fileprivate func isLogicalPageVisible(_ index: Int) -> Bool {
        guard let slot = pagePlan?.viewIndex(for: index), let page = document?.page(at: slot) else { return false }
        return visiblePages.contains(page)
    }

    fileprivate func proseSelections(_ spans: [ProsePaperSpan]) -> [PDFSelection]? {
        guard !spans.isEmpty else { return nil }
        var selections: [PDFSelection] = []
        for span in spans {
            guard let slot = pagePlan?.viewIndex(for: span.page), let page = document?.page(at: slot),
                let original = sourceDocument?.page(at: span.page),
                page === original || page.string == original.string,
                NSMaxRange(span.range) <= page.numberOfCharacters, let selection = page.selection(for: span.range),
                selection.string == span.text
            else { return nil }
            selections.append(selection)
        }
        return selections
    }

    func revealProse(_ spans: [ProsePaperSpan]) {
        guard let document, let selections = proseSelections(spans) else { return }
        layoutDocumentView()
        guard let documentView else { return }
        let visible = documentView.visibleRect
        guard !visible.isEmpty else { return }
        var nearest: NSRect?
        var leastDistance = CGFloat.infinity
        let onScreen = visiblePages
        let readingPage = currentPageIndex
        for selection in selections {
            guard let page = selection.pages.first,
                onScreen.contains(page) || pagePlan?.readingIndex(at: document.index(for: page)) == readingPage
            else { continue }
            func frame(of selection: PDFSelection) -> CGRect {
                documentView.convert(convert(selection.bounds(for: page), from: page), from: self)
            }
            let whole = frame(of: selection)
            let fits = whole.width <= visible.width && whole.height <= visible.height
            let boxes = fits ? [whole] : selection.selectionsByLine().map { frame(of: $0) }
            for box in boxes {
                guard !box.isEmpty else { continue }
                let width = min(box.width, visible.width)
                let height = min(box.height, visible.height)
                // A line wider than the viewport can already be readable at the current scroll position.
                let target = NSRect(
                    x: max(box.minX, min(visible.minX, box.maxX - width)),
                    y: max(box.minY, min(visible.minY, box.maxY - height)), width: width, height: height)
                if visible.contains(target) { return }
                let dx = max(0, visible.minX - target.minX, target.maxX - visible.maxX)
                let dy = max(0, visible.minY - target.minY, target.maxY - visible.maxY)
                let distance = dx * dx + dy * dy
                if distance < leastDistance {
                    nearest = target
                    leastDistance = distance
                }
            }
        }
        if let nearest { documentView.scrollToVisible(nearest) }
    }

    func drawProse(_ spans: [ProsePaperSpan]) {
        guard spans != drawnProseSpans else { return }
        if !spans.isEmpty { clearSelectedCodeMatches() }
        drawnProseSpans = []
        proseUnderlines.show([])
        guard findQuery.isEmpty else { return }
        highlightedSelections = nil
        guard let selections = proseSelections(spans) else { return }
        for selection in selections { selection.color = NSColor(PrintPalette.paperAi).withAlphaComponent(0.50) }
        proseUnderlines.show(selections)
        highlightedSelections = selections
        drawnProseSpans = spans
    }
}

// MARK: - Selected code identifier

extension PaperPDFView {
    @objc private func codeSelectionDidChange() {
        clearSelectedCodeMatches()
        scheduleCodeMatches()
    }

    private func clearSelectedCodeMatches() {
        selectedCodeTask?.cancel()
        selectedCodeTask = nil
        guard !selectedCodeMatches.isEmpty else { return }
        selectedCodeMatches = []
        if findQuery.isEmpty, drawnProseSpans.isEmpty { highlightedSelections = nil }
    }

    private func scheduleCodeMatches() {
        selectedCodeTask?.cancel()
        guard !isRetired, selectsText, findQuery.isEmpty, currentSelection != nil else { return }
        selectedCodeTask = Task { @MainActor [weak self] in
            // Do not re-extract PDF text for each event during a drag or fast scroll.
            try? await Task.sleep(for: .milliseconds(110))
            guard !Task.isCancelled else { return }
            self?.refreshSelectedCodeMatches()
        }
    }

    func refreshSelectedCodeMatches() {
        clearSelectedCodeMatches()
        guard !isRetired, selectsText, findQuery.isEmpty, drawnProseSpans.isEmpty,
            let document, let sourceDocument, let pagePlan, let selected = currentSelection,
            selected.pages.count == 1, let page = selected.pages.first, page.document === document,
            selected.numberOfTextRanges(on: page) == 1,
            let sourceIndex = pagePlan.logicalIndex(at: document.index(for: page)),
            let section = SourcePaperText.sectionStart(in: sourceDocument, on: sourceIndex),
            let pageText = page.string
        else { return }
        let range = selected.range(at: 0, on: page)
        guard let word = CodeIdentifierMatches.selectedToken(in: pageText, range: range),
            selected.string?.utf8.elementsEqual(word.utf8) == true
        else { return }

        // Only the visible sheets of the same source, never the rest of a large binder or the exported PDF.
        let maximumMatches = 256
        var matches: [PDFSelection] = []
        for candidate in visiblePages {
            guard matches.count < maximumMatches else { break }
            guard let index = pagePlan.logicalIndex(at: document.index(for: candidate)),
                SourcePaperText.sectionStart(in: sourceDocument, on: index) == section,
                let text = candidate === page ? pageText : candidate.string
            else { continue }
            let remaining = maximumMatches - matches.count
            for hit in CodeIdentifierMatches.ranges(of: word, in: text, limit: remaining) {
                guard candidate !== page || hit != range, let match = candidate.selection(for: hit),
                    match.string?.utf8.elementsEqual(word.utf8) == true
                else { continue }
                match.color =
                    displayOptions.reduceTransparency || displayOptions.increasedContrast
                    ? NSColor(srgbRed: 0.44, green: 0.84, blue: 0.80, alpha: 1)
                    : NSColor.systemTeal.withAlphaComponent(0.28)
                matches.append(match)
            }
        }
        selectedCodeMatches = matches
        if !matches.isEmpty { highlightedSelections = matches }
    }
}

// MARK: - Find

extension PaperPDFView {
    /// Marks every place the pages hold `query`, and takes the marks away for no words. The marks are the view's own
    /// highlights, not annotations, so the pages that are printed and exported never carry them.
    func find(_ query: String) {
        guard query != findQuery else { return }
        if !query.isEmpty {
            clearSelectedCodeMatches()
            drawProse([])
        }
        findQuery = query
        restartFind()
        if query.isEmpty { scheduleCodeMatches() }
    }

    /// Searches the pages now shown for the words of the bar, dropping a search still under way.
    private func restartFind() {
        findSearch?.cancel()
        findSearch = nil
        currentFindIndex = nil
        guard !findHits.isEmpty || !findQuery.isEmpty else { return }
        findHits = []
        highlightedSelections = nil
        guard !findQuery.isEmpty, let document else { return }
        let query = findQuery
        let search = PaperFindSearch(document: document) { [weak self] selections in
            self?.finishFind(selections, for: query, in: document)
        }
        findSearch = search
        search.start(query)
    }

    private func finishFind(_ selections: [PDFSelection], for query: String, in searched: PDFDocument) {
        guard query == findQuery, document === searched else { return }
        findSearch = nil
        findHits = selections
        let pages = PaperFindPresentation.logicalPages(of: selections, in: searched, plan: pagePlan)
        markFindHit(nil, reveals: false)
        onFindHits?(pages, query)
    }

    /// Colours the current hit apart from the others and, with `reveals`, turns to its page the way the outline does
    /// and scrolls a paper that does not fit until the hit is in sight.
    func markFindHit(_ index: Int?, reveals: Bool) {
        currentFindIndex = index
        PaperFindPresentation.color(
            findHits, current: index,
            opaque: displayOptions.reduceTransparency || displayOptions.increasedContrast)
        // PDFKit draws the highlights again only when it is given others than it has, so the same selections in new
        // colours go in after none.
        highlightedSelections = nil
        if !findHits.isEmpty { highlightedSelections = findHits }
        guard reveals, let index, findHits.indices.contains(index), let page = findHits[index].pages.first,
            let document, let pagePlan
        else { return }
        let viewIndex = document.index(for: page)
        if !visiblePages.contains(page),
            let logical = pagePlan.logicalIndex(at: viewIndex) ?? pagePlan.readingIndex(at: viewIndex)
        {
            goToPage(index: logical)
        }
        layoutDocumentView()
        _ = scrollIntoSight(convert(findHits[index].bounds(for: page), from: page))
    }
}

// MARK: - A frame around a spot

extension PaperController {
    /// Frames `spot` for a moment, once the paper is made of the spot's document. It reports false while no such paper
    /// is on screen, so that a caller that has just changed the window can ask again.
    @discardableResult
    func showSpot(_ spot: PaperSpot) -> Bool {
        view?.showSpot(spot) ?? false
    }
}

extension PaperPDFView {
    /// Frames `spot` once the paper has held still on it, and takes the frame away after `lifetime`.
    @discardableResult
    func showSpot(_ spot: PaperSpot, lifetime: Duration = PaperSpotFrameView.defaultLifetime) -> Bool {
        guard window != nil, !isHiddenOrHasHiddenAncestor, isMade(of: spot.document), viewRect(for: spot) != nil
        else { return false }
        let frame: PaperSpotFrameView
        if let existing = subviews.compactMap({ $0 as? PaperSpotFrameView }).first {
            frame = existing
        } else {
            frame = PaperSpotFrameView()
            addSubview(frame)
        }
        frame.show(spot, lifetime: lifetime)
        return true
    }

    /// Whether these are the pages `document` stands for. Showing it another way (spread, single page) is still the
    /// same pages; being given another document is not.
    func isMade(of document: PDFDocument) -> Bool { sourceDocument === document }

    /// Where `spot` lies in this view, or nil when the paper has no such page or does not show it now. A page that is
    /// not shown is no place to draw: PDFKit still converts a rectangle on it, to wherever it would lie.
    func viewRect(for spot: PaperSpot) -> NSRect? {
        guard isMade(of: spot.document), let document, let pagePlan,
            let viewIndex = pagePlan.viewIndex(for: spot.pageIndex),
            let page = document.page(at: viewIndex), visiblePages.contains(page)
        else { return nil }
        // A page that the continuous layout scales carries its marks with it.
        let scale = pagePlan.scale(at: viewIndex)
        let anchor = spot.anchor.applying(CGAffineTransform(scaleX: scale, y: scale))
        let box = page.bounds(for: .cropBox)
        let frame =
            spot.framesLine
            ? anchor.insetBy(dx: -2, dy: 0).intersection(box) : PrintIssue.spotFrame(around: anchor, in: box)
        return convert(frame, from: page)
    }

    /// Scrolls a magnified paper, when the frame would lie out of sight, until the frame's whole height and the end
    /// where it starts are in view. The other end may run past the window, as it does on a paper that fits. It reports
    /// whether the paper moved.
    func scrollIntoSight(_ frame: NSRect) -> Bool {
        let focus = NSRect(x: frame.minX, y: frame.minY, width: min(frame.width, 24), height: frame.height)
        guard !bounds.contains(focus), let scrollView = documentView?.enclosingScrollView else { return false }
        let clip = scrollView.contentView
        let visible = clip.bounds
        let wanted = clip.convert(focus, from: self)
        var origin = visible.origin
        if focus.minY < bounds.minY || focus.maxY > bounds.maxY {
            origin.y = wanted.midY - visible.height / 2
        }
        if focus.minX < bounds.minX || focus.maxX > bounds.maxX {
            // 16 points in from the window's edge, in the clip view's own units.
            origin.x = wanted.minX - 16 * visible.width / max(bounds.width, 1)
        }
        let moved = clip.constrainBoundsRect(NSRect(origin: origin, size: visible.size)).origin
        guard moved != visible.origin else { return false }
        clip.scroll(to: moved)
        scrollView.reflectScrolledClipView(clip)
        return true
    }
}
