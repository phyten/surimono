import AppKit
import PDFKit
import SurimonoCore
import SwiftUI

/// The tray (刷り台): one row per physical sheet, front and back side by side, drawn from the imposed PDF. It zooms
/// with the buttons, ⌘+ ⌘− ⌘0, pinches, ⌘-scrolls and double-clicks, and a drag moves the sheets when they do not fit.
struct PrintTrayView: View {
    let model: DocumentViewModel
    let tray: PrintTray
    let document: PDFDocument
    /// Where the tray before this one was, and where this one leaves what it shows.
    let memory: TrayMemory
    @State private var zoomer = TrayZoomer()
    @State private var headerHeight: CGFloat = 80
    @State private var sourceNotesHeight: CGFloat = 1
    @State private var headingHeight: CGFloat = 18
    @State private var currentRow = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let context = TrayGeometry.Context(
                tray: tray, showsCaptions: showsCaptions, width: proxy.size.width, height: proxy.size.height,
                scroller: Self.scrollerWidth, headerHeight: headerHeight, headingHeight: headingHeight,
                sourceNotesHeight: sourceNotesHeight)
            let geometry = TrayGeometry(context: context, zoom: zoomer.zoom)
            VStack(spacing: 0) {
                header
                    .frame(width: geometry.headerWidth, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { headerHeight = $0 }
                    .frame(width: geometry.viewportSize.width)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, TrayGeometry.topPadding)
                    .background(PrintPalette.stage)
                ZStack(alignment: .bottomTrailing) {
                    scrollView(geometry)
                    TrayNavigator(
                        current: min(currentRow, max(tray.rows.count - 1, 0)), rows: tray.rows,
                        sheetCount: tray.sheets.count, zoomPercent: geometry.metrics.zoomPercent,
                        canZoomIn: zoomer.canZoomIn, canZoomOut: zoomer.canZoomOut, go: go(to:), zoomIn: zoomer.zoomIn,
                        zoomOut: zoomer.zoomOut, resetZoom: zoomer.zoomToFit
                    )
                    .padding(.trailing, 14)
                    .padding(.bottom, 16)
                }
            }
            .onChange(of: context, initial: true) { _, context in
                if let kept = memory.kept {
                    memory.kept = nil
                    zoomer.adopt(kept)
                }
                zoomer.context = context
            }
        }
        .onAppear { model.trayZoomer = zoomer }
        .onDisappear {
            memory.kept = zoomer.leave()
            if model.trayZoomer === zoomer { model.trayZoomer = nil }
        }
        .onChange(of: model.requestedTrayRow, initial: true) { _, row in
            guard let row, let index = tray.rows.firstIndex(where: { $0.id == row }) else { return }
            go(to: index)
            model.requestedTrayRow = nil
        }
        .onChange(of: currentRow, initial: true) { _, row in
            guard model.binder != nil, tray.rows.indices.contains(row) else { return }
            let pages = tray.rows[row].sheets.flatMap { $0.sides.flatMap { $0.pages.compactMap { $0 } } }
            let kept = model.binderTrayPageIndex ?? model.currentPageIndex
            model.binderTrayPageIndex = pages.contains(kept + 1) ? kept : pages.min().map { $0 - 1 }
        }
        .onChange(of: tray.layout) { _, _ in zoomer.reset() }
    }

    /// Legacy scroll bars take their width from the visible area; overlay scroll bars take nothing.
    private static var scrollerWidth: CGFloat {
        NSScroller.preferredScrollerStyle == .legacy
            ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
    }

    // Both ways always: turning sideways scrolling on in the same update as a zoom made the scroll view drop the
    // position the zoom asked for.
    private func scrollView(_ geometry: TrayGeometry) -> some View {
        ScrollView([.vertical, .horizontal]) {
            sheets(geometry)
        }
        .scrollPosition($zoomer.position)
        // A scroll view of both ways centers content smaller than itself; the tray starts at its top left.
        .defaultScrollAnchor(.topLeading)
        .scrollIndicators(.automatic)
        .modifier(TrayScrollReport(zoomer: zoomer, geometry: geometry, currentRow: $currentRow))
    }

    private func sheets(_ geometry: TrayGeometry) -> some View {
        VStack(alignment: .leading, spacing: TrayGeometry.headerSpacing) {
            VStack(alignment: .leading, spacing: 0) {
                PrintSourceNotes(model: model)
                Rectangle().fill(PrintPalette.line).frame(height: 1)
            }
            .frame(width: geometry.headerWidth, alignment: .leading)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { sourceNotesHeight = $0 }
            rows(geometry.metrics)
                .frame(width: geometry.blockWidth)
        }
        .padding(.horizontal, TrayMetrics.padding)
        .padding(.bottom, TrayGeometry.bottomPadding)
        // At least as wide as the scroll view shows, so that narrower sheets stay in the middle of it; any wider and
        // an idle horizontal scroll bar would show.
        .frame(minWidth: geometry.viewportSize.width)
        // The sheets do not fit the window, so a drag can move them.
        .modifier(
            TrayPanning(
                zoomer: zoomer,
                canPan: geometry.scrollsSideways || geometry.contentSize.height > geometry.viewportSize.height + 1))
    }

    /// The one form of the front and back tags for the whole tray at this zoom.
    private func faceLimit(_ metrics: TrayMetrics) -> TrayCaptionFit.Face {
        TrayCaptionFit.commonFace(
            tray.sheets.flatMap { sheet in
                let size = TraySheetView.sideSize(of: sheet, layout: tray.layout, metrics: metrics)
                // A side without a front or back tag (one-sided sheets) has nothing to agree on; it is not measured.
                return sheet.sides.filter { PrintModeText.faceLabel($0, language: model.language) != nil }.map { side in
                    TraySideView.captionFit(
                        side: side, size: size, layout: tray.layout, language: model.language,
                        notePages: tray.notePages
                    ).face
                }
            })
    }

    private func rows(_ metrics: TrayMetrics) -> some View {
        let faceLimit = faceLimit(metrics)
        return LazyVStack(alignment: .leading, spacing: TrayGeometry.rowSpacing) {
            ForEach(tray.rows) { row in
                HStack(alignment: .top, spacing: TrayMetrics.twoUpSpacing) {
                    ForEach(row.sheets) { sheet in
                        TraySheetView(
                            sheet: sheet, layout: tray.layout, metrics: metrics, document: document,
                            language: model.language, notePages: tray.notePages, imageNames: imageNames,
                            // The sheets were drawn with the options of their render.
                            options: model.printTraySettings?.options ?? model.effectivePrintOptions,
                            faceLimit: faceLimit,
                            onHeadingHeight: { height in
                                if abs(headingHeight - height) > 0.01 { headingHeight = height }
                            })
                    }
                }
                .id(row.id)
            }
        }
        // A lazy stack fills the offered width; pin it so the sheets stay centered.
        .frame(width: metrics.rowWidth, alignment: .leading)
    }

    /// As `TraySideView` decides it, for every side of the tray.
    private var showsCaptions: Bool {
        tray.layout.kind != .normal || tray.layout.duplex != .none || imageNames != nil
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            Text(instructions)
                .font(.system(size: 13))
                .lineSpacing(3)
                .foregroundStyle(PrintPalette.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if tray.isBooklet {
                Button {
                    model.showFold()
                } label: {
                    Label("See It Folded", systemImage: "book")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(PrintPalette.ai)
                        .padding(.leading, 11)
                        .padding(.trailing, 13)
                        .frame(height: 30)
                        .overlay(CornerRole.control.shape.strokeBorder(PrintPalette.ai, lineWidth: 1))
                        .contentShape(CornerRole.control.shape)
                }
                .buttonStyle(.plain)
                .fixedSize()
                // Not on sheets kept on the tray while newer ones are composed.
                .disabled(!model.canShowFold)
                .help("Fold the sheets into a booklet and turn its pages")
            }
        }
        .padding(.bottom, 14)
    }

    /// The Markdown emphasis of the instructions is drawn in the darker ink, as in the design. Its two lines stay two.
    private var instructions: AttributedString {
        let markdown =
            PrintModeText.mixedNote(tray.sheets.map(\.orientation), language: model.language)
            ?? PrintModeText.instructions(
                tray.layout, sheets: tray.sheets.count, pages: tray.pageCount, language: model.language)
        // The default reading turns the line break between the two lines into a space.
        var text =
            (try? AttributedString(
                markdown: markdown,
                options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(markdown)
        for run in text.runs where run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
            text[run.range].foregroundColor = PrintPalette.ink
        }
        return text
    }

    /// Unreadable images get no page, so they are left out to keep the names in step with the pages; both as the
    /// shown sheets were made, which may be older than the latest reading of the images.
    private var imageNames: [String]? { model.trayImageNames }

    private func go(to index: Int) {
        guard tray.rows.indices.contains(index) else { return }
        zoomer.show(row: index, animated: !reduceMotion)
    }
}

/// One physical sheet: its heading, then the front and the back next to each other.
private struct TraySheetView: View {
    let sheet: PrintTray.Sheet
    let layout: PrintLayout
    let metrics: TrayMetrics
    let document: PDFDocument
    let language: String
    let notePages: Set<Int>
    let imageNames: [String]?
    let options: PrintOptions
    var faceLimit: TrayCaptionFit.Face = .full
    /// The heading's height, which the tray needs to keep a zoom's spot in place (`TrayGeometry`).
    let onHeadingHeight: (CGFloat) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: TrayGeometry.headingSpacing) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(verbatim: PrintModeText.sheetTitle(sheet, language: language))
                    .font(.custom("Hiragino Mincho ProN", size: 13).weight(.semibold))
                    .tracking(0.5)
                    .foregroundStyle(PrintPalette.ink)
                    .fixedSize()
                Text(verbatim: PrintModeText.sheetSubtitle(sheet, layout: layout, language: language))
                    .font(.system(size: 11.5))
                    .foregroundStyle(PrintPalette.ink2)
                    .lineLimit(1)
                Rectangle()
                    .fill(PrintPalette.line)
                    .frame(minWidth: 24, maxWidth: .infinity)
                    .frame(height: 1)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            }
            .frame(width: width, alignment: .leading)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { onHeadingHeight($0) }
            HStack(alignment: .top, spacing: TrayMetrics.sideSpacing) {
                ForEach(sheet.sides, id: \.documentIndex) { side in
                    TraySideView(
                        side: side, page: document.page(at: side.documentIndex), size: sideSize,
                        scale: metrics.scale, layout: layout, language: language, notePages: notePages,
                        imageNames: imageNames,
                        options: options, faceLimit: faceLimit)
                }
            }
        }
    }

    private var sideSize: CGSize { Self.sideSize(of: sheet, layout: layout, metrics: metrics) }

    static func sideSize(of sheet: PrintTray.Sheet, layout: PrintLayout, metrics: TrayMetrics) -> CGSize {
        let size =
            layout.kind == .normal ? layout.oriented(sheet.orientation == .landscape).sheetSize : layout.sheetSize
        return CGSize(width: size.width * metrics.scale, height: size.height * metrics.scale)
    }

    private var width: CGFloat {
        let count = CGFloat(sheet.sides.count)
        return sideSize.width * count + TrayMetrics.sideSpacing * (count - 1)
    }
}

/// A printed side: the white sheet, blank halves tinted, the fold line for booklets, and its page labels.
private struct TraySideView: View {
    let side: PrintTray.Side
    let page: PDFPage?
    let size: CGSize
    let scale: CGFloat
    let layout: PrintLayout
    let language: String
    let notePages: Set<Int>
    let imageNames: [String]?
    let options: PrintOptions
    /// The longest form of the front and back tag any side of the tray can take (`TrayCaptionFit.commonFace`).
    var faceLimit: TrayCaptionFit.Face = .full

    var body: some View {
        VStack(spacing: TrayGeometry.captionSpacing) {
            paper
            if showsCaption { caption }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilityText))
    }

    private var paper: some View {
        SheetPageView(page: page)
            .frame(width: size.width, height: size.height)
            .overlay {
                ZStack(alignment: .topLeading) {
                    ForEach(Array(side.visiblePages.enumerated()), id: \.offset) { index, page in
                        let rect = layout.slotRect(at: index, options: options)
                        if page == nil && layout.kind != .handout3 {
                            ZStack {
                                PrintPalette.blankPaper
                                Text("Blank")
                                    .font(.custom("Hiragino Mincho ProN", size: max(10, 30 * scale)).weight(.semibold))
                                    .tracking(max(2, 9 * scale))
                                    .foregroundStyle(PrintPalette.blankInk)
                            }
                            .frame(width: rect.width * size.width, height: rect.height * size.height)
                            .offset(x: rect.minX * size.width, y: rect.minY * size.height)
                        }
                    }
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
            }
            .overlay {
                if layout.kind == .booklet { FoldLine() }
            }
            .background {
                Rectangle()
                    .fill(PrintPalette.paper)
                    .shadow(color: PrintPalette.paperShadow.opacity(0.5), radius: 1, y: 1)
                    .shadow(color: PrintPalette.paperShadow, radius: 12, y: 10)
            }
            .overlay { Rectangle().strokeBorder(PrintPalette.paperRing, lineWidth: DisplayAccessibility.hairline) }
            .overlay {
                if layout.kind == .booklet { FoldTicks().frame(width: 9, height: size.height + 14) }
            }
    }

    private var showsCaption: Bool {
        layout.kind != .normal || layout.duplex != .none || imageNames != nil
    }

    /// How this side's caption fits its own width, before the tray brings its tag in line with the other sides'.
    static func captionFit(
        side: PrintTray.Side, size: CGSize, layout: PrintLayout, language: String, notePages: Set<Int>
    ) -> TrayCaptionFit {
        let pages = side.visiblePages
        let stacked = layout.hasStackedSlots || layout.kind == .fourUp
        let full = PrintModeText.faceLabel(side, language: language)
        let short = PrintModeText.faceShortLabel(side, language: language)
        return TrayCaptionFit(
            sideWidth: size.width, slotCount: stacked ? 1 : pages.count, faceFull: full.map(Self.tagWidth),
            faceShort: short.map(Self.tagWidth),
            firstLabel: stacked
                ? Self.textWidth(stackedText(pages, layout: layout, language: language), size: 12)
                : firstLabelWidth(
                    pages.first ?? nil, side: side, layout: layout, language: language, notePages: notePages),
            firstIsPage: stacked || pages.first.map { $0 != nil } == true, centered: stacked)
    }

    private static func stackedText(_ pages: [Int?], layout: PrintLayout, language: String) -> String {
        layout.kind == .handout3 || layout.kind == .fourUp
            ? PrintModeText.handoutCaption(pages, language: language)
            : PrintModeText.stackedCaption(pages, language: language)
    }

    private var caption: some View {
        let pages = side.visiblePages
        let stacked = layout.hasStackedSlots || layout.kind == .fourUp
        let stackedText = Self.stackedText(pages, layout: layout, language: language)
        let full = PrintModeText.faceLabel(side, language: language)
        let short = PrintModeText.faceShortLabel(side, language: language)
        let fit = Self.captionFit(side: side, size: size, layout: layout, language: language, notePages: notePages)
            .limited(to: faceLimit, faceShort: short.map(Self.tagWidth))
        let tag: String? =
            switch fit.face {
            case .full: full
            case .short: short
            case .hidden: nil
            }
        return ZStack(alignment: .leading) {
            if stacked {
                Text(verbatim: stackedText)
                    .font(.system(size: 12)).monospacedDigit().lineLimit(1)
                    .padding(.horizontal, fit.tagSpace)
                    .frame(width: size.width)
            } else {
                HStack(spacing: 0) {
                    ForEach(Array(pages.enumerated()), id: \.offset) { index, page in
                        pageLabel(page, slot: index)
                            // The first label stays clear of the front and back tag at the leading edge.
                            .padding(.leading, index == 0 && tag != nil ? fit.tagSpace : TrayCaptionFit.padding)
                            .padding(.trailing, TrayCaptionFit.padding)
                            .frame(width: size.width / CGFloat(max(pages.count, 1)))
                    }
                }
            }
            if let tag { PrintTag(text: tag) }
        }
        .frame(width: size.width, height: TrayGeometry.captionHeight)
    }

    /// What the first slot's label takes, measured as the caption draws it.
    private static func firstLabelWidth(
        _ page: Int?, side: PrintTray.Side, layout: PrintLayout, language: String, notePages: Set<Int>
    ) -> CGFloat {
        guard let page else {
            let blank = layout.kind == .booklet && side.documentIndex == 0 ? "Blank (Back Cover)" : "Blank"
            return Self.textWidth(PrintModeText.string(blank, language: language), size: 11.5)
        }
        let key = notePages.contains(page) ? "Page **%lld** · Note" : "Page **%lld**"
        // The number is drawn bold, a little wider than the measured regular digits.
        return Self.textWidth(
            PrintModeText.format(key, language: language, page).replacingOccurrences(of: "**", with: ""), size: 12)
            + 2
    }

    private static func textWidth(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).width)
    }

    /// The width of a `PrintTag` of its default font: the text and four points either side.
    private static func tagWidth(_ text: String) -> CGFloat {
        textWidth(text, size: 10.5, weight: .semibold) + 8
    }

    @ViewBuilder private func pageLabel(_ page: Int?, slot: Int) -> some View {
        if let page, notePages.contains(page) {
            Text("Page **\(page)** · Note").font(.system(size: 12)).monospacedDigit().lineLimit(1)
        } else if let page {
            // The names follow the images, which the note pages do not count among.
            let image = page - 1 - notePages.filter { $0 < page }.count
            if let imageNames, imageNames.indices.contains(image) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(verbatim: "\(page)").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    Text(verbatim: imageNames[image])
                        .font(.system(size: 10.5))
                        .foregroundStyle(PrintPalette.ink2)
                        .truncationMode(.middle)
                }
                .lineLimit(1)
            } else {
                Text("Page **\(page)**")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .lineLimit(1)
            }
        } else if layout.kind == .booklet, side.documentIndex == 0, slot == 0 {
            Text("Blank (Back Cover)").font(.system(size: 11.5)).foregroundStyle(PrintPalette.ink2).lineLimit(1)
        } else {
            Text("Blank").font(.system(size: 11.5)).foregroundStyle(PrintPalette.ink2).lineLimit(1)
        }
    }

    private var accessibilityText: String {
        let pages = side.visiblePages.map { page in
            page.map { PrintModeText.format("Page %lld", language: language, $0) }
                ?? PrintModeText.string("Blank", language: language)
        }
        return ([PrintModeText.faceLabel(side, language: language)].compactMap { $0 } + pages).joined(separator: ", ")
    }
}

/// The center fold of a booklet sheet.
private struct FoldLine: View {
    var body: some View {
        GeometryReader { geometry in
            Path { path in
                path.move(to: CGPoint(x: geometry.size.width / 2, y: 0))
                path.addLine(to: CGPoint(x: geometry.size.width / 2, y: geometry.size.height))
            }
            .stroke(PrintPalette.foldLine, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
        .allowsHitTesting(false)
    }
}

/// The small marks above and below a booklet sheet where it is folded.
private struct FoldTicks: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: 0, y: 0.5))
            path.addLine(to: CGPoint(x: size.width, y: 0.5))
            path.move(to: CGPoint(x: 0, y: size.height - 0.5))
            path.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
            context.stroke(path, with: .color(PrintPalette.foldMark), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

/// The floating control on the right: the current sheet with up and down, and the zoom.
private struct TrayNavigator: View {
    let current: Int
    let rows: [PrintTray.Row]
    let sheetCount: Int
    let zoomPercent: Int
    let canZoomIn: Bool
    let canZoomOut: Bool
    let go: (Int) -> Void
    let zoomIn: () -> Void
    let zoomOut: () -> Void
    let resetZoom: () -> Void

    var body: some View {
        VStack(spacing: 1) {
            Button {
                go(current - 1)
            } label: {
                Image(systemName: "chevron.up").font(.system(size: 11, weight: .semibold))
            }
            .disabled(current <= 0)
            .help("Previous Sheet")
            .accessibilityLabel(Text("Previous Sheet"))
            Text("Sheet \(sheetNumber)/\(sheetCount)")
                .font(.system(size: 10.5))
                .monospacedDigit()
                .foregroundStyle(PrintPalette.ink2)
                // Let long sheet counts widen the navigator once the type reaches its readable minimum.
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.vertical, 2)
                .accessibilityLabel(Text("Sheet \(sheetNumber) of \(sheetCount)"))
            Button {
                go(current + 1)
            } label: {
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
            }
            .disabled(current >= rows.count - 1)
            .help("Next Sheet")
            .accessibilityLabel(Text("Next Sheet"))
            Rectangle().fill(PrintPalette.line2).frame(width: 20, height: 1).padding(.vertical, 4)
            Button(action: zoomIn) {
                Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
            }
            .disabled(!canZoomIn)
            .accessibilityLabel(Text("Zoom In"))
            Button(action: resetZoom) {
                Text(verbatim: "\(zoomPercent)%").font(.system(size: 10.5)).monospacedDigit()
            }
            .buttonStyle(PrintIconButtonStyle(size: CGSize(width: 36, height: 22)))
            // The zoom of the screen only; told apart from the text size of the style, which changes the print.
            .help("Display zoom. The printed size does not change. Click to fit the sheets to the window.")
            .accessibilityLabel(Text("Fit to Window"))
            .accessibilityValue(Text(verbatim: "\(zoomPercent)%"))
            Button(action: zoomOut) {
                Image(systemName: "minus").font(.system(size: 11, weight: .semibold))
            }
            .disabled(!canZoomOut)
            .accessibilityLabel(Text("Zoom Out"))
        }
        .buttonStyle(PrintIconButtonStyle())
        .padding(3)
        .frame(minWidth: 44)
        .background(CornerRole.tile.shape.fill(PrintPalette.raised))
        .overlay(CornerRole.tile.shape.strokeBorder(PrintPalette.line2, lineWidth: 1))
        .shadow(color: PrintPalette.popShadow, radius: 9, y: 6)
    }

    private var sheetNumber: Int {
        rows.indices.contains(current) ? (rows[current].sheets.first?.number ?? 1) : 1
    }
}

/// Draws a sheet side from the imposed PDF as vectors, so it stays sharp at any size.
struct SheetPageView: NSViewRepresentable {
    let page: PDFPage?

    func makeNSView(context: Context) -> SheetPageNSView { SheetPageNSView() }

    func updateNSView(_ view: SheetPageNSView, context: Context) { view.page = page }
}

final class SheetPageNSView: NSView {
    #if DEBUG
        private weak var drawnPage: PDFPage?
        private var drawnBounds = CGRect.null
        var snapshotDrawn: Bool { page != nil && drawnPage === page && drawnBounds == bounds && !needsDisplay }
    #endif
    var page: PDFPage? {
        didSet { if page !== oldValue { needsDisplay = true } }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        // Redraw from the PDF instead of stretching the old bitmap while the size changes.
        layerContentsRedrawPolicy = .duringViewResize
    }

    required init?(coder: NSCoder) { nil }

    override var isOpaque: Bool { true }

    override func setFrameSize(_ newSize: NSSize) {
        let resized = newSize != frame.size
        super.setFrameSize(newSize)
        // SwiftUI sets the same size again on unrelated updates; redrawing a complex vector page then is wasted.
        if resized { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setFillColor(NSColor.white.cgColor)
        context.fill(bounds)
        guard let page else { return }
        let box = page.bounds(for: .cropBox)
        let size = page.rotation % 180 == 0 ? box.size : CGSize(width: box.height, height: box.width)
        guard size.width > 0, size.height > 0, bounds.width > 0, bounds.height > 0 else { return }
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        context.saveGState()
        context.translateBy(
            x: (bounds.width - size.width * scale) / 2, y: (bounds.height - size.height * scale) / 2)
        context.scaleBy(x: scale, y: scale)
        context.interpolationQuality = .high
        page.draw(with: .cropBox, to: context)
        context.restoreGState()
        #if DEBUG
            if DebugWindowCapture.requested {
                drawnPage = page
                drawnBounds = bounds
            }
        #endif
    }
}
