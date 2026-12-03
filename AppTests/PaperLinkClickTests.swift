import AppKit
import PDFKit
import SurimonoCore
import SurimonoRendering
import Testing

@testable import Surimono

@MainActor
struct PaperLinkClickTests {
    /// In view coordinates of the 420 x 594 paper showing a 595 x 842 page.
    private static let onLink = NSPoint(x: 210, y: 300)
    private static let offLink = NSPoint(x: 210, y: 100)
    private static let onEdgeLink = NSPoint(x: 400, y: 300)
    private static let site = URL(string: "https://example.com/paper")

    @Test("リンクの上では指差し、それ以外では矢印のカーソルにする", arguments: [false, true])
    func cursor(selectsText: Bool) throws {
        let (view, window, _) = try paper()
        view.selectsText = selectsText
        #expect(view.cursor(at: Self.onLink) == NSCursor.pointingHand)
        #expect(view.cursor(at: Self.offLink) == NSCursor.arrow)
        withExtendedLifetime(window) {}
    }

    @Test("拡大中もリンクの上では指差し、それ以外では手のひらのカーソルにする")
    func cursorWhileZoomed() throws {
        let (view, window, _) = try paper()
        view.setZoom(2, anchor: Self.onLink)
        view.layoutSubtreeIfNeeded()
        // The anchor stays under the pointer, within the whole pixels the scroll position snaps to.
        #expect(view.cursor(at: Self.onLink) == NSCursor.pointingHand)
        #expect(view.cursor(at: NSPoint(x: 210, y: 500)) == NSCursor.openHand)
        withExtendedLifetime(window) {}
    }

    @Test("文書内のリンクをクリックすると、そのページへ移ってページの変化を知らせる")
    func internalLink() throws {
        let (view, window, _) = try paper()
        var reported: [Int] = []
        var turns = 0
        view.onPageChange = { reported.append($0) }
        view.onTurn = { turns += 1 }
        click(view, window, at: Self.onLink)
        #expect(view.currentPageIndex == 1)
        #expect(reported.last == 1)
        #expect(turns == 1)
        withExtendedLifetime(window) {}
    }

    @Test("URLのリンクをクリックすると、そのURLを開いてページは送らない")
    func externalLink() async throws {
        let (view, window, opened) = try paper(external: true)
        click(view, window, at: Self.onLink)
        for _ in 0..<100 where opened.urls.isEmpty { await Task.yield() }
        #expect(opened.urls == [try #require(Self.site)])
        #expect(view.currentPageIndex == 0)
        withExtendedLifetime(window) {}
    }

    @Test("紙の端にあるリンクをクリックしても、端のクリックとしてページを送らない")
    func linkAtTheEdge() async throws {
        let (view, window, opened) = try paper(external: true, linkAtEdge: true)
        var turns = 0
        view.onTurn = { turns += 1 }
        click(view, window, at: Self.onEdgeLink)
        for _ in 0..<100 where opened.urls.isEmpty { await Task.yield() }
        #expect(opened.urls == [try #require(Self.site)])
        #expect(turns == 0)
        #expect(view.currentPageIndex == 0)
        // The same edge still turns the page where there is no link.
        click(view, window, at: NSPoint(x: 400, y: 100))
        #expect(view.currentPageIndex == 1)
        withExtendedLifetime(window) {}
    }

    @Test("リンクの上から始めたドラッグは紙を動かすだけで、リンクをたどらない")
    func dragFromLink() throws {
        let (view, window, _) = try paper()
        view.setZoom(2, anchor: Self.onLink)
        view.layoutSubtreeIfNeeded()
        let clip = try #require(view.documentView?.enclosingScrollView?.contentView)
        let before = clip.bounds.origin
        view.mouseDown(with: event(.leftMouseDown, view, window, at: Self.onLink))
        let end = NSPoint(x: Self.onLink.x + 40, y: Self.onLink.y)
        view.mouseDragged(with: event(.leftMouseDragged, view, window, at: end, dx: 40))
        view.mouseUp(with: event(.leftMouseUp, view, window, at: end))
        #expect(view.currentPageIndex == 0)
        #expect(abs(clip.bounds.origin.x - before.x) > 10)
        withExtendedLifetime(window) {}
    }

    @Test("リンクをたどったクリックに続くダブルクリックでは拡大しない")
    func doubleClickOnLink() throws {
        let (view, window, _) = try paper()
        click(view, window, at: Self.onLink)
        view.mouseDown(with: event(.leftMouseDown, view, window, at: Self.onLink, clicks: 2))
        view.mouseUp(with: event(.leftMouseUp, view, window, at: Self.onLink, clicks: 2))
        #expect(view.currentPageIndex == 1)
        #expect(view.zoom == 1)
        // A double-click of its own, away from a link, still zooms.
        view.mouseDown(with: event(.leftMouseDown, view, window, at: Self.offLink))
        view.mouseUp(with: event(.leftMouseUp, view, window, at: Self.offLink))
        view.mouseDown(with: event(.leftMouseDown, view, window, at: Self.offLink, clicks: 2))
        #expect(view.zoom == 2)
        withExtendedLifetime(window) {}
    }

    @Test("紙の図の上にだけ三つの保存・コピー項目があり、選んだ図を渡す")
    func diagramMenu() throws {
        let (view, window, _) = try paper()
        let diagram = RenderedDiagram(
            number: 1, pageIndex: 0, rect: CGRect(x: 250, y: 400, width: 100, height: 50), svg: "<svg/>")
        view.diagrams = [diagram]
        let titles = PaperDiagramAction.actions(for: diagram).map { $0.title(for: diagram) }
        let outside = view.menu(for: event(.rightMouseDown, view, window, at: Self.offLink))
        #expect(outside?.items.contains { titles.contains($0.title) } != true)
        let inside = try #require(view.menu(for: event(.rightMouseDown, view, window, at: Self.onLink)))
        #expect(inside.items.filter { titles.contains($0.title) }.map(\.title) == titles)
        var chosen: RenderedDiagram?
        view.onDiagram = { selected, action in
            #expect(action == .copyPNG)
            chosen = selected
        }
        let copy = try #require(inside.items.first { $0.title == PaperDiagramAction.copyPNG.title(for: diagram) })
        let action = try #require(copy.action)
        #expect(NSApp.sendAction(action, to: copy.target, from: copy))
        #expect(chosen == diagram)
        withExtendedLifetime(window) {}
    }

    @Test("閲覧中の表はホバーと右クリックで同じPNG操作を示し、余白や別ページには残らない")
    func tableControls() throws {
        let (view, window, _) = try paper()
        let table = RenderedDiagram(
            number: 1, pageIndex: 0, rect: CGRect(x: 250, y: 400, width: 100, height: 50), kind: .table)
        view.diagrams = [table]
        view.updateGraphicHover(at: Self.onLink)
        #expect(view.hoveredGraphic == table)
        let button = try #require(view.subviews.compactMap { $0 as? PaperGraphicButton }.first)
        let page = try #require(view.document?.page(at: 0))
        let box = view.convert(table.rect, from: page)
        #expect(button.frame.minX >= box.maxX + 4)
        #expect(button.toolTip == String(localized: "Save or copy \(table.exportLabel)…"))
        view.updateGraphicHover(at: CGPoint(x: (box.maxX + button.frame.minX) / 2, y: button.frame.midY))
        #expect(view.hoveredGraphic == table)
        view.mouseMoved(with: event(.mouseMoved, view, window, at: CGPoint(x: button.frame.midX, y: button.frame.midY)))
        #expect(view.hoveredGraphic == table)
        let menu = try #require(view.menu(for: event(.rightMouseDown, view, window, at: Self.onLink)))
        #expect(menu.items.map(\.title) == [PaperDiagramAction.savePNG, .copyPNG].map { $0.title(for: table) })
        #expect(view.menu(for: event(.rightMouseDown, view, window, at: Self.offLink)) == nil)
        view.updateGraphicHover(at: Self.offLink)
        #expect(view.hoveredGraphic == nil)
        view.goToPage(index: 1)
        view.updateGraphicHover(at: Self.onLink)
        #expect(view.hoveredGraphic == nil)
        withExtendedLifetime(window) {}
    }

    @Test("表の同じピルと右クリックから改ページを選べ、コードに保存メニューが出ず古い紙面は操作できない")
    func pageBreakMenu() throws {
        let (view, window, _) = try paper()
        let table = RenderedDiagram(
            number: 1, pageIndex: 0, rect: CGRect(x: 250, y: 400, width: 100, height: 50),
            kind: .table, blockID: "test", blockRule: .keep)
        view.diagrams = [table]
        let menu = try #require(view.menu(for: event(.rightMouseDown, view, window, at: Self.onLink)))
        let sub = try #require(menu.items.first?.submenu)
        #expect(sub.items.map(\.title) == PaperBlockBreakMenu.allCases.map(\.title))
        #expect(sub.items.map(\.state) == [.off, .off, .on])
        var hits = 0
        view.onBlockBreak = { graphic, value in
            hits += 1
            #expect(graphic == table && value == .split)
        }
        let split = try #require(sub.items.first { $0.title == PaperBlockBreakMenu.split.title })
        _ = NSApp.sendAction(try #require(split.action), to: split.target, from: split)
        view.diagrams = []
        _ = NSApp.sendAction(try #require(split.action), to: split.target, from: split)
        #expect(hits == 1)
        let code = RenderedDiagram(number: 2, pageIndex: 0, rect: table.rect, kind: .code, blockID: "code")
        #expect(PaperDiagramAction.actions(for: code).isEmpty)
        let codeMenu = try #require(view.graphicMenu(nil, hit: code))
        #expect(codeMenu.items.first?.isSectionHeader == true)
        #expect(codeMenu.items.first?.title == String(localized: "Page Breaks for Printing"))
        #expect(codeMenu.items.dropFirst().map(\.title) == PaperBlockBreakMenu.allCases.map(\.title))
        withExtendedLifetime(window) {}
    }

    @Test("個別の列見出しメニューは文書の実効値を示し、分割を選べない表でも単独で使える")
    func tableHeaderMenu() throws {
        let (view, window, _) = try paper()
        var table = RenderedDiagram(
            number: 1, pageIndex: 0, rect: CGRect(x: 250, y: 400, width: 100, height: 50), kind: .table,
            blockID: "grid", canSetBlockBreak: false, canSetTableHeader: true, inheritedTableHeader: false,
            tableHeaderOverride: true)
        table.canExportGraphic = false
        view.diagrams = [table]
        let menu = try #require(view.menu(for: event(.rightMouseDown, view, window, at: Self.onLink)))
        #expect(menu.items.map(\.title) == [String(localized: "Column Headers")])
        let headers = try #require(menu.item(withTitle: String(localized: "Column Headers"))?.submenu)
        #expect(
            headers.items.map(\.title) == [
                String(localized: "Use Document Setting (Do Not Repeat)"), String(localized: "Repeat"),
                String(localized: "Do Not Repeat"),
            ])
        #expect(headers.items.map(\.state) == [.off, .on, .off])
        var selected: [Bool?] = []
        view.onTableHeader = { graphic, value in
            #expect(graphic.blockID == "grid")
            selected.append(value)
        }
        let inherit = try #require(headers.items.first)
        let action = try #require(inherit.action)
        _ = NSApp.sendAction(action, to: inherit.target, from: inherit)
        view.diagrams = []
        _ = NSApp.sendAction(action, to: inherit.target, from: inherit)
        #expect(selected == [nil])
        withExtendedLifetime(window) {}
    }

    @Test("右余白のない横長の表では本文にボタンを重ねず右クリックで保存できる")
    func fullWidthTable() throws {
        let (view, window, _) = try paper()
        let table = RenderedDiagram(
            number: 1, pageIndex: 0, rect: CGRect(x: 0, y: 400, width: 595, height: 50), kind: .table)
        view.diagrams = [table]
        view.updateGraphicHover(at: Self.onLink)
        #expect(view.hoveredGraphic == nil)
        #expect(!view.subviews.contains { $0 is PaperGraphicButton })
        let menu = try #require(view.menu(for: event(.rightMouseDown, view, window, at: Self.onLink)))
        #expect(menu.items.map(\.title) == [PaperDiagramAction.savePNG, .copyPNG].map { $0.title(for: table) })
        withExtendedLifetime(window) {}
    }

    @Test("保存ボタンと重なるリンクをクリックするとリンク先へ移れる")
    func linkBesideGraphic() throws {
        let (view, window, _) = try paper()
        let page = try #require(view.document?.page(at: 0))
        let table = RenderedDiagram(
            number: 1, pageIndex: 0, rect: CGRect(x: 140, y: 400, width: 100, height: 50), kind: .table)
        view.diagrams = [table]
        let inside = view.convert(CGPoint(x: 190, y: 425), from: page)
        view.updateGraphicHover(at: inside)
        #expect(view.hoveredGraphic == nil)
        #expect(view.menu(for: event(.rightMouseDown, view, window, at: inside))?.items.count == 2)
        let link = view.convert(CGPoint(x: 265, y: 435), from: page)
        #expect(!(view.hitTest(link) is PaperGraphicButton))
        click(view, window, at: link)
        #expect(view.currentPageIndex == 1)
        withExtendedLifetime(window) {}
    }

    @Test("保存ボタンへの隙間に別の図があれば、その図へホバーを移せる")
    func graphicInButtonGap() throws {
        let (view, window, _) = try paper()
        let page = try #require(view.document?.page(at: 0))
        let first = RenderedDiagram(
            number: 1, pageIndex: 0, rect: CGRect(x: 70, y: 400, width: 80, height: 50), kind: .table)
        let next = RenderedDiagram(
            number: 2, pageIndex: 0, rect: CGRect(x: 152, y: 425, width: 4, height: 25), kind: .image)
        view.diagrams = [first, next]
        view.updateGraphicHover(at: view.convert(CGPoint(x: 100, y: 425), from: page))
        #expect(view.hoveredGraphic == nil)
        view.updateGraphicHover(at: view.convert(CGPoint(x: 154, y: 435), from: page))
        #expect(view.hoveredGraphic == next)
        withExtendedLifetime(window) {}
    }

    @Test("保存ボタンの位置に本文があれば文字を覆わない")
    func textBesideGraphic() throws {
        let (view, window, _) = try paper()
        let document = try #require(PDFDocument(data: TestFixtures.textPDF(["Text"])))
        view.show(document, at: 0)
        view.layoutSubtreeIfNeeded()
        let page = try #require(view.document?.page(at: 0))
        let text = try #require(page.selection(for: NSRange(location: 0, length: 4))).bounds(for: page)
        let table = RenderedDiagram(
            number: 1, pageIndex: 0,
            rect: CGRect(x: text.minX - 55, y: text.maxY - 45, width: 40, height: 45), kind: .table)
        view.diagrams = [table]
        view.updateGraphicHover(at: view.convert(CGPoint(x: table.rect.midX, y: table.rect.midY), from: page))
        #expect(view.hoveredGraphic == nil)
        withExtendedLifetime(window) {}
    }

    @Test("同じ座標の表が次の原稿にあっても前のメニューから書き出さない")
    func staleGraphicMenu() throws {
        let (view, window, _) = try paper()
        let table = RenderedDiagram(
            number: 1, pageIndex: 0, rect: CGRect(x: 250, y: 400, width: 100, height: 50), kind: .table)
        view.diagrams = [table]
        let menu = try #require(view.menu(for: event(.rightMouseDown, view, window, at: Self.onLink)))
        let next = try #require(PDFDocument(data: TestFixtures.pdf("another")))
        view.show(next, at: 0)
        var exported = false
        view.onDiagram = { _, _ in exported = true }
        let item = try #require(menu.items.last)
        _ = NSApp.sendAction(try #require(item.action), to: item.target, from: item)
        #expect(!exported)
        withExtendedLifetime(window) {}
    }

    @Test("数式のメニューはリンクの項目を保ち、通常の紙面には追加しない")
    func formulaMenu() throws {
        let (view, window, _) = try paper()
        let link = NSMenu()
        link.addItem(withTitle: "Link", action: nil, keyEquivalent: "")
        #expect(view.graphicMenu(link, hit: nil) === link)
        let formula = RenderedDiagram(number: 1, pageIndex: 0, rect: .zero, svg: "<svg/>", formulaSource: "a+b")
        let menu = try #require(view.graphicMenu(link, hit: formula))
        #expect(
            menu.items.map(\.title) == [
                "Link", "", String(localized: "Save Formula as SVG…"), String(localized: "Save Formula as PNG…"),
                String(localized: "Copy Formula as PNG"), String(localized: "Copy LaTeX Source"),
            ])
        var source: String?
        view.onDiagram = { value, action in
            #expect(action == .copySource)
            source = value.formulaSource
        }
        let item = try #require(menu.items.last)
        #expect(NSApp.sendAction(try #require(item.action), to: item.target, from: item))
        #expect(source == "a+b")
        withExtendedLifetime(window) {}
    }

    @Test("表のセル内では式をSVG・元LaTeXとして扱い、セルの余白では表のPNGと改ページを選べる", .timeLimit(.minutes(1)))
    func formulaInTable() async throws {
        let text = """
            # 円の観察ノート

            | 形 | 面積の式 |
            | --- | --- |
            | 円 | $Q=\\pi r^2$ |
            | 正方形 | 一辺の長さの二乗 |

            | 半径 | 直径 |
            | --- | --- |
            | 1 | 2 |
            | 3 | 6 |
            """
        let settings = RenderSettings(
            layout: .a4Single, theme: try #require(PrintThemeLibrary.load().first { $0.id == "standard" }),
            preset: .init(id: "none", name: "None"))
        let paper = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(text.utf8), format: .markdown), settings: settings)
        let view = PaperPDFView(frame: NSRect(x: 0, y: 0, width: 420, height: 594))
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = view
        view.show(paper.viewDocument, at: 0)
        view.layoutSubtreeIfNeeded()
        let index = try #require(paper.formulaIndex)
        view.formulaIndex = index
        view.diagrams = paper.diagrams
        let table = try #require(view.diagrams.first { $0.kind == .table })
        let page = try #require(view.document?.page(at: table.pageIndex))
        let glyph = try #require(view.document?.findString("Q", withOptions: []).first).bounds(for: page)
        let point = CGPoint(x: glyph.midX, y: glyph.midY)
        try #require(table.rect.contains(point))
        func rightClick(_ point: CGPoint) -> NSMenu? {
            view.menu(for: event(.rightMouseDown, view, window, at: view.convert(point, from: page)))
        }

        #expect(index.entries == nil)
        #expect(rightClick(point) == nil)
        // The hidden window lets the original click resolve the index without opening a tracking menu.
        let deadline = ContinuousClock.now + .seconds(10)
        while index.entries == nil, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        let formula = try #require(index.entries?.first { $0.formulaSource == #"Q=\pi r^2"# })
        try #require(formula.rect.contains(point))
        let menu = try #require(rightClick(point))
        #expect(menu.items.map(\.title) == PaperDiagramAction.allCases.map { $0.title(for: formula) })
        var actions: [PaperDiagramAction] = []
        view.onDiagram = { graphic, action in
            #expect(graphic.formulaSource == #"Q=\pi r^2"#)
            #expect(graphic.svg.contains("<svg"))
            actions.append(action)
        }
        for action in [PaperDiagramAction.saveSVG, .copySource] {
            let item = try #require(menu.items.first { $0.title == action.title(for: formula) })
            #expect(NSApp.sendAction(try #require(item.action), to: item.target, from: item))
        }
        #expect(actions == [.saveSVG, .copySource])

        let blank = CGPoint(x: table.rect.maxX - 2, y: point.y)
        try #require(!formula.rect.contains(blank))
        let tableMenu = try #require(rightClick(blank))
        let headerTitle = String(localized: "Column Headers")
        let breakTitle = String(localized: "Page Breaks for Printing")
        #expect(table.canSetTableHeader && !table.canSetBlockBreak)
        #expect(
            tableMenu.items.filter { !$0.isSeparatorItem }.map(\.title)
                == [headerTitle] + [PaperDiagramAction.savePNG, .copyPNG].map { $0.title(for: table) })
        let headers = try #require(tableMenu.item(withTitle: headerTitle)?.submenu)
        #expect(
            headers.items.map(\.title)
                == PaperTableHeaderMenu.allCases.map { $0.title(inheriting: table.inheritedTableHeader) })

        let splittable = try #require(view.diagrams.first { $0.kind == .table && $0.canSetBlockBreak })
        let splitMenu = try #require(rightClick(CGPoint(x: splittable.rect.midX, y: splittable.rect.midY)))
        let breaks = try #require(splitMenu.item(withTitle: breakTitle)?.submenu)
        #expect(breaks.items.map(\.title) == PaperBlockBreakMenu.allCases.map(\.title))
        #expect(splitMenu.item(withTitle: headerTitle)?.submenu != nil)
    }

    // MARK: - Helpers

    @MainActor
    private final class Opened {
        var urls: [URL] = []
    }

    /// Three pages; the first has one link: to the second page, or to a web site.
    private func paper(external: Bool = false, linkAtEdge: Bool = false) throws -> (PaperPDFView, NSWindow, Opened) {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("links", pages: 3)))
        let first = try #require(source.page(at: 0))
        // The page is shown at 420 / 595 of its size: view (210, 300) is page (297.5, 425), view x 400 is page x 567.
        let bounds =
            linkAtEdge
            ? CGRect(x: 540, y: 400, width: 50, height: 50) : CGRect(x: 250, y: 400, width: 100, height: 50)
        let annotation = PDFAnnotation(bounds: bounds, forType: .link, withProperties: nil)
        if external {
            annotation.action = PDFActionURL(url: try #require(Self.site))
        } else {
            let second = try #require(source.page(at: 1))
            annotation.action = PDFActionGoTo(destination: PDFDestination(page: second, at: CGPoint(x: 0, y: 842)))
        }
        first.addAnnotation(annotation)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 594), styleMask: [.titled], backing: .buffered,
            defer: true)
        let view = PaperPDFView(frame: NSRect(x: 0, y: 0, width: 420, height: 594))
        window.contentView = view
        let opened = Opened()
        view.linkHandler = PaperLinkHandler(openExternal: { url in await MainActor.run { opened.urls.append(url) } })
        view.onToast = { _ in Issue.record("リンクをたどってトーストを出さない") }
        view.show(source, at: 0)
        view.apply(ViewOptions(layout: .single, scrollAxis: .vertical, transition: .instant, showsCoverAlone: false))
        view.layoutSubtreeIfNeeded()
        return (view, window, opened)
    }

    private func click(_ view: PaperPDFView, _ window: NSWindow, at point: NSPoint) {
        view.mouseDown(with: event(.leftMouseDown, view, window, at: point))
        view.mouseUp(with: event(.leftMouseUp, view, window, at: point))
    }

    private func event(
        _ type: NSEvent.EventType, _ view: PaperPDFView, _ window: NSWindow, at point: NSPoint, dx: CGFloat = 0,
        clicks: Int = 1
    ) -> NSEvent {
        let event = PaperClickEvent()
        event.kind = type
        event.target = window
        event.point = view.convert(point, to: nil)
        event.dx = dx
        event.clicks = clicks
        return event
    }
}

/// Synthetic mouse events, so the clicks need no pointing device.
nonisolated private final class PaperClickEvent: NSEvent {
    var kind: NSEvent.EventType = .leftMouseDown
    var target: NSWindow?
    var point = NSPoint.zero
    var dx: CGFloat = 0
    var clicks = 1
    override var type: NSEvent.EventType { kind }
    override var window: NSWindow? { target }
    override var locationInWindow: NSPoint { point }
    override var deltaX: CGFloat { dx }
    override var deltaY: CGFloat { 0 }
    override var clickCount: Int { clicks }
    override var modifierFlags: NSEvent.ModifierFlags { [] }
    override var timestamp: TimeInterval { 0 }
}
