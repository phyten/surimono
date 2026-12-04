import AppKit
import PDFKit
import SurimonoCore
import SurimonoRendering
import SwiftUI
import Testing

@testable import Surimono

@MainActor
struct PaperViewTests {
    @Test("合本の差し替えだけは移動先ページ内の読んでいた点を保つ", arguments: [false, true])
    func keepsSpotInPage(keep: Bool) throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("before", pages: 4)))
        let replacement = try #require(PDFDocument(data: TestFixtures.pdf("after", pages: 4)))
        let (view, window) = try makeSinglePagePaper(document: source)
        view.setZoom(2, anchor: nil)
        let page = try #require(view.document?.page(at: 0))
        view.go(to: PDFDestination(page: page, at: CGPoint(x: 0, y: 500)))
        let point = try #require(view.currentDestination?.point)
        view.configure(
            replacement, at: 2,
            options: ViewOptions(layout: .single, scrollAxis: .vertical, transition: .instant, showsCoverAlone: false),
            logicalMargin: nil, showsPageNumbers: false, keepsSpotInPage: keep)
        #expect(view.currentPageIndex == 2)
        let after = try #require(view.currentDestination?.point)
        if keep { #expect(abs(after.y - point.y) < 1) } else { #expect(abs(after.y - point.y) > 10) }
        withExtendedLifetime(window) {}
    }

    @Test(
        "拡大してもポインタの下の紙の点は動かない",
        arguments: [NSPoint(x: 120, y: 150), NSPoint(x: 300, y: 520), NSPoint(x: 80, y: 40)])
    func zoomKeepsThePointUnderThePointer(anchor: NSPoint) throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("anchor", pages: 3)))
        let (view, window) = try makeSinglePagePaper(document: source)
        view.layoutSubtreeIfNeeded()
        let page = try #require(view.page(for: anchor, nearest: false))
        let onPage = view.convert(anchor, to: page)
        // The scroll position snaps to whole pixels, which on a display that is not Retina are whole points, once
        // for each zoom; the paper used to move by hundreds of points.
        view.setZoom(2, anchor: anchor)
        let after = view.convert(onPage, from: page)
        #expect(abs(after.x - anchor.x) < 3)
        #expect(abs(after.y - anchor.y) < 3)
        view.setZoom(3, anchor: anchor)
        let again = view.convert(onPage, from: page)
        #expect(abs(again.x - anchor.x) < 3)
        #expect(abs(again.y - anchor.y) < 3)
        withExtendedLifetime(window) {}
    }

    @Test("拡大した紙をドラッグすると、紙はポインタと同じだけ動く", arguments: [2.0, 4.0])
    func dragFollowsThePointer(zoom: Double) throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("drag", pages: 2)))
        let (view, window) = try makeSinglePagePaper(document: source)
        let start = NSPoint(x: 210, y: 300)
        view.setZoom(zoom, anchor: start)
        view.layoutSubtreeIfNeeded()
        let page = try #require(view.page(for: start, nearest: false))
        let onPage = view.convert(start, to: page)
        func event(_ type: NSEvent.EventType, at point: NSPoint, dx: CGFloat = 0, dy: CGFloat = 0) -> NSEvent {
            let event = PaperDragEvent()
            event.kind = type
            event.target = window
            event.point = view.convert(point, to: nil)
            event.dx = dx
            event.dy = dy
            return event
        }
        view.mouseDown(with: event(.leftMouseDown, at: start))
        // 40 points to the right and 30 up; AppKit's deltaY grows downwards.
        let end = NSPoint(x: start.x + 40, y: start.y + 30)
        view.mouseDragged(with: event(.leftMouseDragged, at: end, dx: 40, dy: -30))
        let moved = view.convert(onPage, from: page)
        // Whole pixels, which are whole points on a display that is not Retina.
        #expect(abs(moved.x - end.x) < 3)
        #expect(abs(moved.y - end.y) < 3)
        withExtendedLifetime(window) {}
    }

    @Test("PDFKit がスクロールバーを出し直しても紙の幅を取らず何も見せない", arguments: [NSScroller.Style.legacy, .overlay])
    func scrollersStayInvisible(style: NSScroller.Style) throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("scrollers", pages: 1)))
        let (view, window) = try makeSinglePagePaper(document: source)
        view.layoutSubtreeIfNeeded()
        let scrollView = try #require(view.documentView?.enclosingScrollView)
        // PDFKit does this on its own when the scroll view's bounds change, with no layout of the paper after it.
        scrollView.scrollerStyle = style
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.tile()
        #expect(scrollView.scrollerStyle == style)
        #expect(scrollView.verticalScroller is InvisibleScroller)
        #expect(scrollView.horizontalScroller is InvisibleScroller)
        #expect(scrollView.contentView.frame.width == scrollView.bounds.width)
        #expect(scrollView.contentView.frame.height == scrollView.bounds.height)
        #expect(scrollView.verticalScroller?.frame.width == 0)
        #expect(scrollView.horizontalScroller?.frame.height == 0)
        let edge = view.convert(NSPoint(x: view.bounds.maxX - 1, y: view.bounds.midY), to: view.superview)
        #expect(!(view.hitTest(edge) is NSScroller))
        withExtendedLifetime(window) {}
    }

    @Test("文書と表示の型を切り替えても見えないスクロールバーのまま")
    func scrollersSurviveDocumentAndLayoutChanges() throws {
        let (view, window) = try makeSinglePagePaper()
        let source = try #require(PDFDocument(data: TestFixtures.pdf("swap", pages: 4)))
        let spread = ViewOptions(layout: .spread, scrollAxis: .horizontal, transition: .instant, showsCoverAlone: false)
        view.configure(source, at: 0, options: spread, logicalMargin: nil, showsPageNumbers: true)
        view.layoutSubtreeIfNeeded()
        let scrollView = try #require(view.documentView?.enclosingScrollView)
        #expect(scrollView.verticalScroller is InvisibleScroller)
        #expect(scrollView.horizontalScroller is InvisibleScroller)
        withExtendedLifetime(window) {}
    }

    @Test("拡大中は見えないスクロールバーのままホイールで紙が動く")
    func zoomedPaperScrollsWithInvisibleScrollers() throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("wheel", pages: 1)))
        let (view, window) = try makeSinglePagePaper(document: source)
        view.setZoom(3, anchor: NSPoint(x: view.bounds.midX, y: view.bounds.midY))
        view.layoutSubtreeIfNeeded()
        let scrollView = try #require(view.documentView?.enclosingScrollView)
        scrollView.hasVerticalScroller = true
        scrollView.tile()
        let before = scrollView.contentView.bounds.origin
        let wheel = try #require(
            CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -80, wheel2: 0, wheel3: 0))
        scrollView.scrollWheel(with: try #require(NSEvent(cgEvent: wheel)))
        #expect(scrollView.contentView.bounds.origin != before)
        withExtendedLifetime(window) {}
    }

    @Test("組版結果を指定したページ移動は別のPDFが表示中なら送らない")
    func navigationRequiresMatchingDocument() throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("source", pages: 3)))
        let replacement = try #require(PDFDocument(data: TestFixtures.pdf("replacement", pages: 3)))
        let (view, window) = try makeSinglePagePaper(document: source)
        view.goToPage(index: 2, in: replacement)
        #expect(view.currentPageIndex == 0)
        view.goToPage(index: 2, in: source)
        #expect(view.currentPageIndex == 2)
        withExtendedLifetime(window) {}
    }

    @Test("縦横混在でも基準は縦のままで横ページと見開き全体が窓に収まる", arguments: [false, true])
    func mixedPagesFit(spread: Bool) throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("mixed", pages: 4)))
        source.page(at: 2)?.rotation = 90
        let (view, window) = try makeSinglePagePaper(document: source)
        view.apply(
            ViewOptions(
                layout: spread ? .spread : .single, scrollAxis: .vertical, transition: .instant, showsCoverAlone: false)
        )
        #expect(view.unitSize == CGSize(width: spread ? 1190 : 595, height: 842))
        view.goToPage(index: 2)
        view.layoutSubtreeIfNeeded()
        let page = try #require(view.document?.page(at: 2))
        let rect = view.convert(page.bounds(for: .cropBox), from: page)
        #expect(rect.width <= view.bounds.width + 0.1)
        #expect(rect.height <= view.bounds.height + 0.1)
        if spread {
            let neighbor = try #require(view.document?.page(at: 3))
            let pair = rect.union(view.convert(neighbor.bounds(for: .cropBox), from: neighbor))
            #expect(pair.width <= view.bounds.width + 0.1)
            #expect(pair.height <= view.bounds.height + 0.1)
        }
        view.goToPage(index: 0)
        #expect(abs(view.scaleFactor - min(420.0 / (spread ? 1190 : 595), 594.0 / 842)) < 0.001)
        #expect(view.zoom == 1)
        withExtendedLifetime(window) {}
    }

    @Test("横スクロールの単ページと見開きは混在PDFでも余計な横幅やページ間の空きを作らない", arguments: ViewOptions.Layout.allCases)
    func horizontalMixedPagesFit(layout: ViewOptions.Layout) throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("horizontal-mixed", pages: 4)))
        source.page(at: 2)?.rotation = 90
        let (view, window) = try makeSinglePagePaper(document: source)
        view.configure(
            source, at: 0,
            options: ViewOptions(layout: layout, scrollAxis: .horizontal, transition: .scroll, showsCoverAlone: false),
            logicalMargin: nil, showsPageNumbers: false)
        for index in [0, 2] {
            view.goToPage(index: index)
            view.layoutSubtreeIfNeeded()
            let first = try #require(view.document?.page(at: index))
            var rect = view.convert(first.bounds(for: .cropBox), from: first)
            if layout == .spread {
                let second = try #require(view.document?.page(at: index + 1))
                let next = view.convert(second.bounds(for: .cropBox), from: second)
                #expect(abs(next.minX - rect.maxX) < 1)
                rect = rect.union(next)
            }
            #expect(rect.width <= view.bounds.width + 0.1)
            #expect(rect.height <= view.bounds.height + 0.1)
            #expect(abs(rect.width - view.bounds.width) < 1)
        }
        #expect(source.page(at: 2)?.bounds(for: .cropBox).size == CGSize(width: 595, height: 842))
        withExtendedLifetime(window) {}
    }

    @Test("混在PDFの連続表示はコピーを作り縦横切替では適したコピーへ戻る")
    func continuousMixedPages() throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("mixed", pages: 4)))
        source.page(at: 2)?.rotation = 90
        source.page(at: 3)?.setBounds(CGRect(x: 0, y: 0, width: 595, height: 1684), for: .mediaBox)
        source.page(at: 3)?.setBounds(CGRect(x: 0, y: 0, width: 595, height: 1684), for: .cropBox)
        let (view, window) = try makeSinglePagePaper(document: source)
        var options = ViewOptions(layout: .single, scrollAxis: .vertical, transition: .scroll, showsCoverAlone: false)
        view.apply(options)
        let vertical = try #require(view.document)
        #expect(vertical !== source)
        let wide = try #require(vertical.page(at: 2))
        #expect(abs(wide.bounds(for: .cropBox).height - 595) < 0.01)
        #expect(view.unitSize == CGSize(width: 595, height: 842))
        let portrait = try #require(vertical.page(at: 0))
        let portraitRect = view.convert(portrait.bounds(for: .cropBox), from: portrait)
        #expect(abs(portraitRect.width - view.bounds.width) < 1)
        #expect(view.convert(wide.bounds(for: .cropBox), from: wide).width <= view.bounds.width + 0.1)
        options.scrollAxis = .horizontal
        view.apply(options)
        #expect(view.document !== vertical)
        #expect(abs(try #require(view.document?.page(at: 2)).bounds(for: .cropBox).height - 595) < 0.01)
        #expect(view.document?.page(at: 3)?.bounds(for: .cropBox).height == 842)
        options.scrollAxis = .vertical
        view.apply(options)
        #expect(view.document === vertical)
        withExtendedLifetime(window) {}
    }

    @Test(
        "見開きの表紙と最終ページは左右に収まり白紙の番号を通知しない",
        arguments: ViewOptions.Direction.allCases, [false, true])
    func paddedSpreads(direction: ViewOptions.Direction, cover: Bool) throws {
        let count = cover ? 4 : 3
        let source = try #require(PDFDocument(data: TestFixtures.pdf("spread", pages: count)))
        let (view, window) = try makeSinglePagePaper(document: source)
        var reported: [Int] = []
        view.onPageChange = { reported.append($0) }
        view.apply(
            ViewOptions(
                layout: .spread, direction: direction, scrollAxis: .horizontal, transition: .instant,
                showsCoverAlone: cover))
        view.layoutSubtreeIfNeeded()
        #expect(view.document?.pageCount == (cover ? 6 : 4))
        #expect(!view.displaysAsBook)
        #expect(view.currentPageIndex == 0)
        view.turnPage(forward: true)
        #expect(view.currentPageIndex == (cover ? 1 : 2))
        view.turnPage(forward: true)
        #expect(view.currentPageIndex == count - 1)
        let document = try #require(view.document)
        let last = try #require(document.page(at: document.pageCount - 2))
        let blank = try #require(document.page(at: document.pageCount - 1))
        let lastRect = view.convert(last.bounds(for: .cropBox), from: last)
        let blankRect = view.convert(blank.bounds(for: .cropBox), from: blank)
        #expect(direction == .leftToRight ? lastRect.midX < blankRect.midX : lastRect.midX > blankRect.midX)
        view.goToPage(index: 0)
        #expect(view.currentPageIndex == 0)
        #expect(reported.allSatisfy { (0..<count).contains($0) })
        #expect(source.pageCount == count)
        withExtendedLifetime(window) {}
    }

    @Test("見開きの前後移動と後半ページへの移動と復元は先頭の論理ページを報告する", arguments: ViewOptions.Direction.allCases, [false, true])
    func spreadReadingPosition(direction: ViewOptions.Direction, cover: Bool) throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("reading-position", pages: cover ? 4 : 5)))
        let (view, window) = try makeSinglePagePaper(document: source)
        let options = ViewOptions(
            layout: .spread, direction: direction, scrollAxis: .horizontal, transition: .instant,
            showsCoverAlone: cover)
        var reported: [Int] = []
        view.onPageChange = { reported.append($0) }
        view.apply(options)
        let middle = cover ? 1 : 2
        let last = cover ? 3 : 4
        view.turnPage(forward: true)
        #expect(view.currentPageIndex == middle)
        view.turnPage(forward: true)
        #expect(view.currentPageIndex == last)
        view.turnPage(forward: true)
        #expect(view.currentPageIndex == last)
        view.turnPage(forward: false)
        #expect(view.currentPageIndex == middle)
        view.turnPage(forward: false)
        #expect(view.currentPageIndex == 0)
        view.turnPage(forward: false)
        #expect(view.currentPageIndex == 0)
        view.goToPage(index: middle + 1)
        #expect(view.currentPageIndex == middle)
        #expect(reported.last == middle)
        // Internal links may still land on the second half. Reporting and the next turn must normalize it too.
        let document = try #require(view.document)
        let secondHalf = try #require(document.page(at: 3))
        view.go(to: secondHalf)
        #expect(view.currentPageIndex == middle)
        view.turnPage(forward: false)
        #expect(view.currentPageIndex == 0)
        #expect(reported.allSatisfy { [0, middle, last].contains($0) })
        // Returning from the tray creates a new view; an older saved setting may name the second half.
        let restored = PaperPDFView(frame: view.frame)
        window.contentView = restored
        restored.configure(source, at: middle + 1, options: options, logicalMargin: nil, showsPageNumbers: false)
        #expect(restored.currentPageIndex == middle)
        restored.turnPage(forward: true)
        #expect(restored.currentPageIndex == last)
        withExtendedLifetime(window) {}
    }

    @Test("表紙を 1 ページ幅にする設定では、表紙だけを 1 ページで出し、めくると見開きに戻る", arguments: ViewOptions.Direction.allCases)
    func narrowCover(direction: ViewOptions.Direction) throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("narrow-cover", pages: 5)))
        let (view, window) = try makeSinglePagePaper(document: source)
        view.narrowsLoneCover = true
        var reported: [Int] = []
        view.onPageChange = { reported.append($0) }
        view.apply(
            ViewOptions(
                layout: .spread, direction: direction, scrollAxis: .horizontal, transition: .instant,
                showsCoverAlone: true))
        #expect(view.currentPageIndex == 0)
        #expect(view.displayMode == .singlePage)
        // The cover itself is shown, not the blank page put before it in the view copy.
        let document = try #require(view.document)
        #expect(view.currentPage.map { document.index(for: $0) } == 1)
        view.turnPage(forward: true)
        #expect(view.currentPageIndex == 1)
        #expect(view.displayMode == .twoUp)
        view.turnPage(forward: false)
        #expect(view.currentPageIndex == 0)
        #expect(view.displayMode == .singlePage)
        #expect(reported.last == 0)
        withExtendedLifetime(window) {}
    }

    @Test("表紙を 2 ページ幅にする設定・スクロール・表紙を単独にしない見開きでは、表紙でも見開きのまま")
    func coverKeepsSpread() throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("wide-cover", pages: 5)))
        let (view, window) = try makeSinglePagePaper(document: source)
        let book = ViewOptions(layout: .spread, scrollAxis: .horizontal, transition: .instant, showsCoverAlone: true)
        view.apply(book)
        #expect(view.displayMode == .twoUp)
        view.narrowsLoneCover = true
        #expect(view.displayMode == .singlePage)
        var scrolling = book
        scrolling.transition = .scroll
        view.apply(scrolling)
        #expect(view.displayMode == .twoUpContinuous)
        var withoutCover = book
        withoutCover.showsCoverAlone = false
        view.apply(withoutCover)
        #expect(view.displayMode == .twoUp)
        withExtendedLifetime(window) {}
    }

    @Test("PDFKit が自分で表紙の先へ送ったときも見開きに戻して報告する")
    func pdfKitTurnPastNarrowCover() throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("pdfkit-turn", pages: 5)))
        let (view, window) = try makeSinglePagePaper(document: source)
        view.narrowsLoneCover = true
        var reported: [Int] = []
        view.onPageChange = { reported.append($0) }
        view.apply(ViewOptions(layout: .spread, scrollAxis: .horizontal, transition: .instant, showsCoverAlone: true))
        let document = try #require(view.document)
        view.go(to: try #require(document.page(at: 2)))
        #expect(view.displayMode == .twoUp)
        #expect(view.currentPageIndex == 1)
        #expect(reported.last == 1)
        withExtendedLifetime(window) {}
    }

    @Test("送り方や向きだけの変更では番号入り表示PDFを作り直さない")
    func reusesViewDocument() throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("reuse", pages: 4)))
        let (view, window) = try makeSinglePagePaper(document: source)
        var options = ViewOptions(layout: .spread, scrollAxis: .vertical, transition: .slide, showsCoverAlone: true)
        view.configure(source, at: 0, options: options, logicalMargin: 42, showsPageNumbers: true)
        let original = try #require(view.document)
        options.transition = .fade
        view.configure(source, at: 0, options: options, logicalMargin: 42, showsPageNumbers: true)
        #expect(view.document === original)
        options.direction = .rightToLeft
        options.scrollAxis = .horizontal
        view.configure(source, at: 0, options: options, logicalMargin: 42, showsPageNumbers: true)
        #expect(view.document === original)
        view.configure(source, at: 0, options: options, logicalMargin: 20, showsPageNumbers: true)
        #expect(view.document !== original)
        let changedMargin = try #require(view.document)
        options.showsCoverAlone = false
        view.configure(source, at: 0, options: options, logicalMargin: 20, showsPageNumbers: true)
        #expect(view.document !== changedMargin)
        let changedPadding = try #require(view.document)
        view.configure(source, at: 0, options: options, logicalMargin: 20, showsPageNumbers: false)
        #expect(view.document !== changedPadding)
        let unnumbered = try #require(view.document)
        let replacement = try #require(PDFDocument(data: TestFixtures.pdf("replacement-reuse", pages: 4)))
        view.configure(replacement, at: 0, options: options, logicalMargin: 20, showsPageNumbers: false)
        #expect(view.document !== unnumbered)
        withExtendedLifetime(window) {}
    }

    @Test(
        "横スクロールでページへ移ると、そのページか見開きが窓の左端に来る",
        arguments: ViewOptions.Layout.allCases, ViewOptions.Direction.allCases)
    func horizontalScrollMovesToPage(layout: ViewOptions.Layout, direction: ViewOptions.Direction) throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("horizontal-move", pages: 6)))
        let (view, window) = try makeSinglePagePaper(document: source)
        view.configure(
            source, at: 0,
            options: ViewOptions(
                layout: layout, direction: direction, scrollAxis: .horizontal, transition: .scroll,
                showsCoverAlone: false),
            logicalMargin: nil, showsPageNumbers: false)
        view.layoutSubtreeIfNeeded()
        for index in [2, 4, 2, 0] {
            view.goToPage(index: index)
            view.layoutSubtreeIfNeeded()
            #expect(view.currentPageIndex == index)
            #expect(abs(try leftEdge(of: index, layout: layout, in: view)) < 1)
        }
        withExtendedLifetime(window) {}
    }

    @Test("横スクロールはホイールでも紙が横へ動く")
    func horizontalScrollFollowsWheel() throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("horizontal-wheel", pages: 4)))
        let (view, window) = try makeSinglePagePaper(document: source)
        view.configure(
            source, at: 0,
            options: ViewOptions(layout: .single, scrollAxis: .horizontal, transition: .scroll, showsCoverAlone: false),
            logicalMargin: nil, showsPageNumbers: false)
        view.layoutSubtreeIfNeeded()
        let scrollView = try #require(view.documentView?.enclosingScrollView)
        let before = scrollView.contentView.bounds.minX
        let wheel = try #require(
            CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: -120, wheel3: 0))
        scrollView.scrollWheel(with: try #require(NSEvent(cgEvent: wheel)))
        view.layoutSubtreeIfNeeded()
        #expect(scrollView.contentView.bounds.minX > before)
        withExtendedLifetime(window) {}
    }

    @Test("縦から横へ切り替えても読んでいたページのまま窓の左端に来る")
    func switchingToHorizontalKeepsPage() throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("axis-switch", pages: 6)))
        let (view, window) = try makeSinglePagePaper(document: source)
        var options = ViewOptions(layout: .single, scrollAxis: .vertical, transition: .scroll, showsCoverAlone: false)
        view.configure(source, at: 0, options: options, logicalMargin: 42, showsPageNumbers: false)
        view.layoutSubtreeIfNeeded()
        view.goToPage(index: 3)
        view.layoutSubtreeIfNeeded()
        options.scrollAxis = .horizontal
        view.configure(source, at: 0, options: options, logicalMargin: 42, showsPageNumbers: false)
        view.layoutSubtreeIfNeeded()
        #expect(view.currentPageIndex == 3)
        #expect(abs(try leftEdge(of: 3, layout: .single, in: view)) < 1)
        withExtendedLifetime(window) {}
    }

    @Test("縦の連続スクロールで開いた直後は、短い 1 ページ目より次のページが大きく見えても 1 ページ目と報告する")
    func shortFirstPageIsCurrentAtTheStart() throws {
        let (view, window, reports) = try shortFirstPaper()
        #expect(view.currentPageIndex == 0)
        #expect(reports.values.allSatisfy { $0 == 0 })
        // Once the first page's top leaves the view, the reader is on the page PDFKit names, and the band hears it.
        try scroll(view, byHalfOf: 0)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        #expect(view.currentPageIndex == 1)
        #expect(reports.values.last == 1)
        withExtendedLifetime(window) {}
    }

    @Test("先頭ページの上端が出入りしたことは、スクロールの最中に同期で知らせず、次のメインループで 1 回知らせる")
    func edgeReportWaitsForTheMainLoop() throws {
        let (view, window, reports) = try shortFirstPaper()
        let before = reports.values.count
        try scroll(view, byHalfOf: 0)
        // A scroll can come from SwiftUI's own update of the view; the model must not be written back from inside it.
        #expect(reports.values.count == before)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        #expect(reports.values.count == before + 1)
        #expect(reports.values.last == 1)
        withExtendedLifetime(window) {}
    }

    @Test("知らせを待つ間に文書が替わったら、前の文書のページは知らせない")
    func pendingEdgeReportDropsAReplacedDocument() throws {
        let (view, window, reports) = try shortFirstPaper()
        try scroll(view, byHalfOf: 0)
        let replacement = try #require(PDFDocument(data: TestFixtures.pdf("replacement", pages: 3)))
        view.show(replacement, at: 0)
        view.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        #expect(view.currentPageIndex == 0)
        #expect(reports.values.last == 0)
        withExtendedLifetime(window) {}
    }

    @Test("窓の大きさが変わって紙のページが替わったら、PDFKit が知らせ直さなくても帯のページを合わせる", .timeLimit(.minutes(1)))
    func pageChangedWhileScalingIsReported() throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("rescale", pages: 8)))
        let (view, window) = try makeSinglePagePaper(document: source)
        let reports = Reports()
        view.onPageChange = { reports.values.append($0) }
        view.configure(
            source, at: 3,
            options: ViewOptions(layout: .single, scrollAxis: .vertical, transition: .scroll, showsCoverAlone: false),
            logicalMargin: 0, showsPageNumbers: false)
        view.layoutSubtreeIfNeeded()
        view.goToPage(index: 3)
        view.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        #expect(view.currentPageIndex == 3)
        // Half of the fourth page and half of the fifth are in view.
        try scroll(view, byHalfOf: 3)
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        for size in [NSSize(width: 300, height: 420), NSSize(width: 520, height: 740), NSSize(width: 260, height: 900)]
        {
            window.setContentSize(size)
            view.setFrameSize(size)
            view.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            #expect(reports.values.last == view.currentPageIndex, "\(size)")
        }
        withExtendedLifetime(window) {}
    }

    @Test("拡大から戻る途中の「次へ」は、戻ったあとに 1 ページ目の上端が見えても、押したときのページから送る", .timeLimit(.minutes(1)))
    func turnDuringZoomReturnStartsFromThePageBeforeTheReturn() throws {
        // The document scrolls so little that, back at fit, the first page's top shows whatever page is gone to.
        let (view, window, _) = try shortFirstPaper(heights: [175, 552, 107, 60])
        view.shouldReduceMotion = { false }
        let center = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
        view.setZoom(1.6, anchor: center)
        view.layoutSubtreeIfNeeded()
        view.magnify(by: 0, at: center, phase: .began, time: 1)
        view.magnify(by: -0.2, at: center, phase: .changed, time: 1.04)
        #expect(view.isReturningToFit)
        let pressed = view.currentPageIndex
        view.turnPage(forward: true)
        view.layoutSubtreeIfNeeded()
        #expect(view.currentPage.flatMap { view.document?.index(for: $0) } == pressed + 1)
        view.magnify(by: 0, at: center, phase: .began, time: 2)
        view.setZoom(1.6, anchor: center)
        view.magnify(by: -0.2, at: center, phase: .changed, time: 2.04)
        let back = view.currentPageIndex
        view.turnPage(forward: false)
        view.layoutSubtreeIfNeeded()
        #expect(view.currentPageIndex == max(back - 1, 0))
        withExtendedLifetime(window) {}
    }

    @Test("拡大から戻る途中の「次へ」は、帯が示す 1 ページ目から 2 ページ目へ送る", .timeLimit(.minutes(1)))
    func turnDuringZoomReturnStartsFromTheShownPage() throws {
        let (view, window, _) = try shortFirstPaper()
        view.shouldReduceMotion = { false }
        #expect(view.currentPageIndex == 0)
        // Zoomed a little at the top, the first page's top is still in view and the tall second page fills the rest.
        let top = NSPoint(x: view.bounds.midX, y: view.bounds.maxY - 10)
        view.setZoom(1.3, anchor: top)
        view.layoutSubtreeIfNeeded()
        view.magnify(by: 0, at: top, phase: .began, time: 1)
        view.magnify(by: -0.2, at: top, phase: .changed, time: 1.04)
        #expect(view.isReturningToFit)
        #expect(view.currentPageIndex == 0)
        view.turnPage(forward: true)
        view.layoutSubtreeIfNeeded()
        #expect(view.currentPageIndex == 1)
        withExtendedLifetime(window) {}
    }

    /// Keeps the reports a closure appends to, so a test can read them after the view's callbacks ran.
    private final class Reports {
        var values: [Int] = []
    }

    /// A continuous vertical paper at the top of diagram-like pages: a short first page, a tall second one and short
    /// ones after it, shown the way SwiftUI does, before the paper has a size.
    private func shortFirstPaper(heights: [CGFloat] = [175, 552, 107, 300]) throws -> (PaperPDFView, NSWindow, Reports)
    {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("short-first", pages: heights.count)))
        for (index, height) in heights.enumerated() {
            let box = CGRect(x: 0, y: 0, width: 595, height: height)
            source.page(at: index)?.setBounds(box, for: .mediaBox)
            source.page(at: index)?.setBounds(box, for: .cropBox)
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 659, height: 932), styleMask: [.titled], backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 659, height: 932))
        window.contentView = container
        let view = PaperPDFView(frame: .zero)
        container.addSubview(view)
        view.configure(
            source, at: 0,
            options: ViewOptions(layout: .single, scrollAxis: .vertical, transition: .scroll, showsCoverAlone: false),
            logicalMargin: 0, showsPageNumbers: false)
        let reports = Reports()
        view.onPageChange = { reports.values.append($0) }
        view.frame = container.bounds
        view.layoutSubtreeIfNeeded()
        view.goToPage(index: 0)
        view.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        return (view, window, reports)
    }

    /// Scrolls the paper down by half the height of the page at `index`.
    private func scroll(_ view: PaperPDFView, byHalfOf index: Int) throws {
        let clip = try #require(view.documentView?.enclosingScrollView?.contentView)
        let page = try #require(view.document?.page(at: index))
        let start = clip.bounds.origin
        let down = view.convert(page.bounds(for: .cropBox), from: page).height / 2
        clip.scroll(to: NSPoint(x: start.x, y: clip.isFlipped ? start.y + down : start.y - down))
        view.documentView?.enclosingScrollView?.reflectScrolledClipView(clip)
    }

    @Test("横スクロールでは 1 ページが窓の幅いっぱいで、隣のページがのぞかない")
    func horizontalPageFillsWindow() throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("axis-fill", pages: 4)))
        let (view, window) = try makeSinglePagePaper(document: source)
        view.configure(
            source, at: 1,
            options: ViewOptions(layout: .single, scrollAxis: .horizontal, transition: .scroll, showsCoverAlone: false),
            logicalMargin: 42, showsPageNumbers: false)
        view.layoutSubtreeIfNeeded()
        let page = try #require(view.document?.page(at: 1))
        #expect(abs(view.convert(page.bounds(for: .cropBox), from: page).width - view.bounds.width) < 1)
        withExtendedLifetime(window) {}
    }

    @Test("結合中は実際の切り取りが同じ向き変更で表示PDFを再利用し辺が変われば作り直す")
    func cropCache() throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("crop-cache", pages: 3)))
        let (view, window) = try makeSinglePagePaper(document: source)
        var options = ViewOptions(layout: .single, scrollAxis: .vertical, transition: .scroll, showsCoverAlone: false)
        view.configure(source, at: 0, options: options, logicalMargin: 42, showsPageNumbers: true)
        let vertical = try #require(view.document)
        options.direction = .rightToLeft
        view.configure(source, at: 0, options: options, logicalMargin: 42, showsPageNumbers: true)
        #expect(view.document === vertical)
        view.configure(source, at: 0, options: options, logicalMargin: 42, showsPageNumbers: false)
        #expect(view.document === vertical)
        options.scrollAxis = .horizontal
        view.configure(source, at: 0, options: options, logicalMargin: 42, showsPageNumbers: false)
        #expect(view.document !== vertical)
        withExtendedLifetime(window) {}
    }

    @Test("単ページの縦スクロールでページをつなぐ設定をオフにしたときだけ紙間を空ける")
    func separatedPageEdges() throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("edges", pages: 3)))
        let (view, window) = try makeSinglePagePaper(document: source)
        let originalBackground = view.backgroundColor
        var options = ViewOptions(layout: .single, scrollAxis: .vertical, transition: .scroll, showsCoverAlone: false)
        func configure(margin: CGFloat? = 42) {
            view.configure(source, at: 0, options: options, logicalMargin: margin, showsPageNumbers: false)
            view.layoutDocumentView()
        }
        func pageRect(_ index: Int) throws -> CGRect {
            let page = try #require(view.document?.page(at: index))
            return view.convert(page.bounds(for: .cropBox), from: page)
        }
        options.joinsPages = false
        configure()
        let first = try pageRect(0)
        let second = try pageRect(1)
        let gap = first.minY - second.maxY
        #expect(gap > 1 && gap < 10)
        #expect(abs(first.minX - view.bounds.minX) < 1)
        #expect(abs(first.maxX - view.bounds.maxX) < 1)

        configure(margin: nil)
        #expect(view.backgroundColor == originalBackground)
        #expect(abs(try pageRect(0).minY - pageRect(1).maxY) < 1)
        options.joinsPages = true
        configure()
        #expect(abs(try pageRect(0).minY - pageRect(1).maxY) < 1)

        options.joinsPages = false
        options.scrollAxis = .horizontal
        configure()
        #expect(abs(try pageRect(0).maxX - pageRect(1).minX) < 1)
        options.scrollAxis = .vertical
        options.layout = .spread
        configure()
        #expect(!view.displaysPageBreaks)
        options.layout = .single
        options.transition = .instant
        configure()
        #expect(!view.displaysPageBreaks)

        options.transition = .scroll
        configure()
        let single = try #require(PDFDocument(data: TestFixtures.pdf("alone", pages: 1)))
        view.configure(single, at: 0, options: options, logicalMargin: 42, showsPageNumbers: false)
        #expect(!view.displaysPageBreaks)
        withExtendedLifetime(window) {}
    }

    @Test("結合と番号の切り替えは読み位置と倍率を保ち原本を変更しない")
    func presentationChanges() throws {
        let source = try #require(PDFDocument(data: TestFixtures.pdf("joined", pages: 4)))
        let (view, window) = try makeSinglePagePaper(document: source)
        var options = ViewOptions(layout: .single, scrollAxis: .vertical, transition: .scroll, showsCoverAlone: false)
        view.configure(source, at: 0, options: options, logicalMargin: 42, showsPageNumbers: true)
        // Establish the zoom before navigating; zooming around the viewport centre can itself change
        // PDFKit's current page in continuous mode. This test measures the following reconfiguration.
        view.setZoom(2, anchor: nil)
        view.layoutDocumentView()
        view.goToPage(index: 2)
        func position() -> String {
            let clip = view.documentView?.enclosingScrollView?.contentView.bounds ?? .zero
            let pages = view.visiblePages.compactMap { view.document?.index(for: $0) }
            return
                "page=\(view.currentPageIndex) visible=\(pages) clip=\(clip) zoom=\(view.scaleFactor) screen=\(window.backingScaleFactor)"
        }
        let before = position()
        try #require(view.currentPageIndex == 2, "切り替え前 \(before)")
        let originalBox = try #require(source.page(at: 2)?.bounds(for: .cropBox))
        #expect(view.document?.page(at: 2)?.bounds(for: .cropBox).height == originalBox.height - 84)
        options.joinsPages = false
        view.configure(source, at: 0, options: options, logicalMargin: 42, showsPageNumbers: false)
        #expect(view.currentPageIndex == 2, "切り替え前 \(before)、後 \(position())")
        #expect(view.zoom == 2)
        #expect(view.document?.page(at: 2)?.bounds(for: .cropBox) == originalBox)
        #expect(source.page(at: 2)?.bounds(for: .cropBox) == originalBox)
        withExtendedLifetime(window) {}
    }

    #if !APP_STORE
        @Test(
            "方眼系の用紙は実際の縦スクロールで改ページ後に空白を残さない",
            .serialized, arguments: ["grid", "dotgrid", "blueprint"])
        func patternedThemeScrollSeams(themeID: String) async throws {
            try #require(WebPaginator.drawsClearPages, "This seam check requires the direct distribution renderer.")
            let theme = try #require(PrintThemeLibrary.load().first { $0.id == themeID })
            let source = DocumentSource(
                data: Data(
                    """
                    # Page A — seam test

                    A quiet river runs past the observation hut.

                    **END OF PAGE A**

                    <!-- pagebreak -->

                    # Page B — seam test

                    **START OF PAGE B**

                    A second sheet.

                    <!-- pagebreak -->

                    # Page C — seam control
                    """.utf8), format: .markdown)
            let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
            let prepared = try await DocumentRenderer().prepare(source, settings: settings)
            let pdf = prepared.viewDocument
            try #require(pdf.pageCount == 3)
            let first = try #require(pdf.page(at: 0))
            let end = try #require(pdf.findString("END OF PAGE A", withOptions: []).first)
            let (view, window) = try makeSinglePagePaper(document: pdf)
            defer { withExtendedLifetime(window) {} }
            let scroll = ViewOptions(
                layout: .single, scrollAxis: .vertical, transition: .scroll, showsCoverAlone: false)
            let margins = prepared.layout.logicalMargins(options: settings.options)
            view.configure(
                pdf, at: 0, options: scroll, logicalMargin: CGFloat(margins.smallest * 72 / 25.4),
                showsPageNumbers: false)
            let visible = try #require(view.document?.page(at: 0)?.bounds(for: .cropBox))
            let marker = end.bounds(for: first).minY
            #expect(visible.minY > marker - 30, "Marker at \(marker); visible page starts at \(visible.minY)")
            #expect(visible.contains(end.bounds(for: first)))
        }

    #endif

    @Test("縦スクロール結合の短・長・短の実文字PDFで移動・内部リンク・変更マーク・スクロール往復が保たれる")
    func scrollSeamShortLongShortTextPages() throws {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let consumer = try #require(CGDataConsumer(data: data as CFMutableData))
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        let font = NSFont.systemFont(ofSize: 12)
        func drawLine(_ text: String, y: CGFloat) {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
            context.textPosition = CGPoint(x: 72, y: y)
            CTLineDraw(line, context)
        }
        // Page 0 (short): two lines near the top so a large blank band would appear without trimming.
        context.beginPDFPage(nil)
        drawLine("Short opening heading", y: 760)
        drawLine("Jump to ending", y: 740)
        context.endPDFPage()
        // Page 1 (long): lines filling the full text area down to the 42 pt bottom margin.
        context.beginPDFPage(nil)
        for row in 0..<37 {
            drawLine(String(format: "Long body line %02d", row + 1), y: 770 - CGFloat(row) * 20)
        }
        context.endPDFPage()
        // Page 2 (short last page): keeps its full bottom.
        context.beginPDFPage(nil)
        drawLine("Short ending heading", y: 760)
        drawLine("Final paragraph line", y: 740)
        context.endPDFPage()
        context.closePDF()

        let source = try #require(PDFDocument(data: data as Data))
        let sourcePage0 = try #require(source.page(at: 0))
        let sourcePage2 = try #require(source.page(at: 2))
        let link = PDFAnnotation(
            bounds: CGRect(x: 72, y: 736, width: 120, height: 18), forType: .link, withProperties: nil)
        link.action = PDFActionGoTo(destination: PDFDestination(page: sourcePage2, at: CGPoint(x: 72, y: 760)))
        sourcePage0.addAnnotation(link)

        let mark = ChangeMark(pageIndex: 0, rect: CGRect(x: 72, y: 736, width: 160, height: 18))
        let (view, window) = try makeSinglePagePaper(document: source)
        let scroll = ViewOptions(layout: .single, scrollAxis: .vertical, transition: .scroll, showsCoverAlone: false)
        view.configure(
            source, at: 0, options: scroll, logicalMargin: 42, showsPageNumbers: false, changeMarks: [mark])
        view.layoutSubtreeIfNeeded()

        let copy = try #require(view.document)
        #expect(copy !== source)
        let page0 = try #require(copy.page(at: 0))
        let page1 = try #require(copy.page(at: 1))
        let page2 = try #require(copy.page(at: 2))
        let box0 = page0.bounds(for: .cropBox)
        let box1 = page1.bounds(for: .cropBox)
        let box2 = page2.bounds(for: .cropBox)
        // Page 0 trimmed well below full height, while Page 1 (full) and Page 2 (last) keep their expected boxes.
        #expect(box0.height < 200 && box0.minY > 650)
        #expect(box1 == CGRect(x: 0, y: 42, width: 595, height: 758))
        #expect(box2 == CGRect(x: 0, y: 0, width: 595, height: 800))
        #expect(page0.string?.contains("Short opening heading") == true)
        #expect(page1.string?.contains("Long body line 37") == true)
        #expect(page2.string?.contains("Short ending heading") == true)

        // The change mark survives inside the trimmed crop box and is painted onto the view copy.
        #expect(box0.contains(mark.highlight(in: CGRect(x: 0, y: 0, width: 595, height: 842))))
        let width = Int(box0.width.rounded(.up))
        let height = Int(box0.height.rounded(.up))
        let bitmap = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        bitmap.setFillColor(CGColor(gray: 1, alpha: 1))
        bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
        page0.draw(with: .cropBox, to: bitmap)
        let pixels = try #require(bitmap.data).assumingMemoryBound(to: UInt8.self)
        let sampleX = 210
        let sampleY = Int(745 - box0.minY)
        let offset = ((height - 1 - sampleY) * width + sampleX) * 4
        #expect(pixels[offset] > 240 && pixels[offset + 1] > 225 && pixels[offset + 2] < 200)

        // Navigation across long and last pages updates currentPageIndex; going to the short first page brings it into view.
        view.goToPage(index: 1)
        view.layoutSubtreeIfNeeded()
        #expect(view.currentPageIndex == 1)
        view.goToPage(index: 2)
        view.layoutSubtreeIfNeeded()
        #expect(view.currentPageIndex == 2)
        view.goToPage(index: 0)
        view.layoutSubtreeIfNeeded()
        // PDFKit updates visiblePages after it draws, so right after a jump it can still name the pages of the last
        // place. Where the page is drawn and what the scroll view shows are settled at once, and say more: the whole
        // short page is in view.
        let jumped = try shownPlace(of: page0, in: view)
        #expect(jumped.isWhollyShown, Comment(rawValue: jumped.detail))

        // Internal link on the trimmed page targets the view copy's last page and jumps there.
        let action = try #require(page0.annotations.first?.action as? PDFActionGoTo)
        #expect(action.destination.page === page2)
        view.perform(action)
        view.layoutSubtreeIfNeeded()
        #expect(view.currentPageIndex == 2)

        // Leaving Scroll and re-entering Scroll preserves the reading page.
        view.goToPage(index: 1)
        view.layoutSubtreeIfNeeded()
        #expect(view.currentPageIndex == 1)
        let paged = ViewOptions(layout: .single, scrollAxis: .vertical, transition: .instant, showsCoverAlone: false)
        view.configure(
            source, at: 0, options: paged, logicalMargin: 42, showsPageNumbers: false, changeMarks: [mark])
        view.layoutSubtreeIfNeeded()
        #expect(view.currentPageIndex == 1)
        view.configure(
            source, at: 0, options: scroll, logicalMargin: 42, showsPageNumbers: false, changeMarks: [mark])
        view.layoutSubtreeIfNeeded()
        #expect(view.currentPageIndex == 1)

        // From the short first page too. PDFKit's current page is the one across the middle of the view, which here
        // is the next page, so it is asked only after PDFKit has handled the jump as it does while reading.
        view.goToPage(index: 0)
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        let reading = try shownPlace(of: #require(view.document?.page(at: 0)), in: view)
        #expect(view.currentPageIndex == 0, Comment(rawValue: reading.detail))
        view.configure(
            source, at: 0, options: paged, logicalMargin: 42, showsPageNumbers: false, changeMarks: [mark])
        view.layoutSubtreeIfNeeded()
        #expect(view.currentPageIndex == 0)
        view.configure(
            source, at: 0, options: scroll, logicalMargin: 42, showsPageNumbers: false, changeMarks: [mark])
        view.layoutSubtreeIfNeeded()
        let returned = try shownPlace(of: #require(view.document?.page(at: 0)), in: view)
        #expect(view.currentPageIndex == 0, Comment(rawValue: returned.detail))
        #expect(returned.isWhollyShown, Comment(rawValue: returned.detail))
        withExtendedLifetime(window) {}
    }

    /// Where a page is drawn and what the scroll view shows, both in the paper view's coordinates.
    private struct ShownPlace {
        let page: CGRect
        let visible: CGRect
        let detail: String
        /// A pixel of slack for rounding to the display.
        var isWhollyShown: Bool { visible.insetBy(dx: -1, dy: -1).contains(page) }
    }

    private func shownPlace(of page: PDFPage, in view: PaperPDFView) throws -> ShownPlace {
        let clip = try #require(view.documentView?.enclosingScrollView?.contentView)
        let frame = view.convert(page.bounds(for: view.displayBox), from: page)
        let visible = view.convert(clip.bounds, from: clip)
        let index = view.document.map { $0.index(for: page) } ?? -1
        let detail =
            "page \(index) crop \(page.bounds(for: .cropBox)) at \(frame), view shows \(visible), "
            + "reading page \(view.currentPageIndex), on \(ProcessInfo.processInfo.operatingSystemVersionString)"
        return ShownPlace(page: frame, visible: visible, detail: detail)
    }

    @Test("表示のページ番号は初期状態で無効で印刷の保存キーと独立して覚える")
    func pageNumberPreferences() {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        suite.defaults.set(true, forKey: "pageNumbers")
        let preferences = AppPreferences(defaults: suite.defaults)
        #expect(preferences.defaultFurniture == .pageNumber)
        #expect(!preferences.viewPageNumbers)
        preferences.viewPageNumbers = true
        preferences.defaultFurniture = PageFurniture()
        let restored = AppPreferences(defaults: suite.defaults)
        #expect(restored.viewPageNumbers)
        #expect(!restored.printOptions.showsPageNumbers)
    }

    @Test(
        "表示モードに戻って紙を作り直すと、覚えているページから表示する", .timeLimit(.minutes(1)),
        arguments: [ViewOptions.Transition.scroll, .instant])
    func recreatedPaperOpensAtTheRememberedPage(transition: ViewOptions.Transition) async throws {
        let document = try #require(PDFDocument(data: TestFixtures.pdf("paper", pages: 6)))
        var reported: [Int] = []
        let options = ViewOptions(
            layout: .single, scrollAxis: .vertical, transition: transition, showsCoverAlone: false)
        let paper = PaperView(
            document: document, initialPageIndex: 3, options: options, zoom: 1, controller: PaperController(),
            onZoomChange: { _ in }, onPageChange: { reported.append($0) }, onTurn: {}, onKey: { _ in false })
        // As in the document window: SwiftUI makes the paper view without a size and sizes it when laying out.
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 594), styleMask: [.titled], backing: .buffered,
            defer: true)
        let host = NSHostingView(rootView: paper)
        window.contentView = host
        for _ in 0..<10 {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
        let view = try #require(host.paperView)
        #expect(view.currentPageIndex == 3)
        #expect(reported.last == 3)
        withExtendedLifetime(window) {}
    }

    @Test("ピンチで拡大した倍率は、指を離したあとに PDFKit が倍率を変えても保つ", .timeLimit(.minutes(1)))
    func pinchedZoomStays() async throws {
        let (view, window) = try makeSinglePagePaper()
        var reported: [Double] = []
        view.onZoomChange = { reported.append($0) }
        let fitted = view.scaleFactor
        view.magnify(by: 0.5, at: NSPoint(x: view.bounds.midX, y: view.bounds.midY))
        #expect(abs(view.zoom - 1.5) < 0.001)
        #expect(abs(view.scaleFactor - fitted * 1.5) < 0.01)
        #expect(abs((reported.last ?? 0) - 1.5) < 0.001)
        // As PDFKit's scroll view did at the end of a pinch, rescale behind the view's back.
        view.scaleFactor = fitted
        try await Task.sleep(for: .milliseconds(50))
        #expect(abs(view.zoom - 1.5) < 0.001)
        #expect(abs(view.scaleFactor - fitted * 1.5) < 0.01)
        withExtendedLifetime(window) {}
    }

    @Test("素早く閉じると指を離す前に戻り始め280msで100%になる", .timeLimit(.minutes(1)))
    func fastPinchReturnsToFit() async throws {
        let (view, window) = try makeSinglePagePaper()
        view.shouldReduceMotion = { false }
        let center = NSPoint(x: 100, y: 400)
        view.setZoom(3, anchor: center)
        view.magnify(by: 0, at: center, phase: .began, time: 1)
        view.magnify(by: -0.2, at: center, phase: .changed, time: 1.04)
        #expect(view.isReturningToFit)
        let start = view.zoom
        view.magnify(by: 0.5, at: center, phase: .changed, time: 1.05)
        #expect(view.zoom == start)
        view.advanceZoomReturn(elapsed: 0.14)
        #expect(view.zoom > 1 && view.zoom < start)
        view.advanceZoomReturn(elapsed: 0.28)
        #expect(view.zoom == 1)
        #expect(!view.isReturningToFit)
        view.magnify(by: 0.5, at: center, phase: .changed, time: 1.4)
        #expect(view.zoom == 1)
        view.magnify(by: 0, at: center, phase: .began, time: 2)
        view.magnify(by: 0.5, at: center, phase: .changed, time: 2.1)
        #expect(abs(view.zoom - 1.5) < 0.001)
        withExtendedLifetime(window) {}
    }

    @Test("ゆっくり300%から200%へ縮めて離すと200%を保つ", .timeLimit(.minutes(1)))
    func slowPinchKeepsZoom() async throws {
        let (view, window) = try makeSinglePagePaper()
        let center = NSPoint(x: 200, y: 300)
        view.setZoom(3, anchor: center)
        view.magnify(by: 0, at: center, phase: .began, time: 0)
        for frame in 1...60 {
            view.magnify(by: pow(2.0 / 3, 1.0 / 60) - 1, at: center, phase: .changed, time: Double(frame) / 60)
        }
        view.magnify(by: 0, at: center, phase: .ended, time: 1)
        #expect(abs(view.zoom - 2) < 0.001)
        #expect(!view.isReturningToFit)
        withExtendedLifetime(window) {}
    }

    @Test(
        "100%未満はゴムになり離すかキャンセルすると100%へ戻り保存値は1以上", .timeLimit(.minutes(1)),
        arguments: [NSEvent.Phase.ended, .cancelled])
    func rubberReturnsToFit(phase: NSEvent.Phase) async throws {
        let (view, window) = try makeSinglePagePaper()
        view.shouldReduceMotion = { false }
        var reported: [Double] = []
        view.onZoomChange = { reported.append($0) }
        let fitted = view.scaleFactor
        let center = NSPoint(x: view.bounds.midX, y: view.bounds.midY)
        view.magnify(by: 0, at: center, phase: .began, time: 0)
        view.magnify(by: -0.5, at: center, phase: .changed, time: 0.5)
        #expect(view.zoom == 1)
        #expect(view.displayedZoom >= 0.8 && view.displayedZoom < 1)
        #expect(view.scaleFactor < fitted)
        #expect(reported.isEmpty)
        view.magnify(by: 0, at: center, phase: phase, time: 0.6)
        #expect(view.isReturningToFit)
        view.advanceZoomReturn(elapsed: 0.28)
        #expect(view.zoom == 1 && view.displayedZoom == 1)
        #expect(abs(view.scaleFactor - fitted) < 0.01)
        #expect(reported.allSatisfy { $0 >= 1 })
        withExtendedLifetime(window) {}
    }

    @Test("視差効果を減らす場合は素早いピンチから即時に100%へ戻る", .timeLimit(.minutes(1)))
    func reducedMotionReturnsImmediately() async throws {
        let (view, window) = try makeSinglePagePaper()
        view.shouldReduceMotion = { true }
        let center = NSPoint(x: 200, y: 300)
        view.setZoom(3, anchor: center)
        view.magnify(by: 0, at: center, phase: .began, time: 0)
        view.magnify(by: -0.2, at: center, phase: .changed, time: 0.04)
        #expect(view.zoom == 1 && view.displayedZoom == 1)
        #expect(!view.isReturningToFit)
        withExtendedLifetime(window) {}
    }

    @Test(
        "戻る途中の拡大操作と新しいピンチはアニメーションを止める", .timeLimit(.minutes(1)),
        arguments: ["pinch", "in", "out", "fit", "doubleClick"])
    func newZoomInterruptsReturn(operation: String) async throws {
        let (view, window) = try makeSinglePagePaper()
        view.shouldReduceMotion = { false }
        let center = NSPoint(x: 200, y: 300)
        view.setZoom(3, anchor: center)
        view.magnify(by: 0, at: center, phase: .began, time: 0)
        view.magnify(by: -0.2, at: center, phase: .changed, time: 0.04)
        view.advanceZoomReturn(elapsed: 0.1)
        switch operation {
        case "pinch":
            view.magnify(by: 0, at: center, phase: .began, time: 0.2)
            view.magnify(by: 0.1, at: center, phase: .changed, time: 0.25)
        case "in": view.stepZoom(up: true)
        case "out": view.stepZoom(up: false)
        case "fit": view.setZoom(1, anchor: nil)
        default:
            let event = try #require(
                NSEvent.mouseEvent(
                    with: .leftMouseDown, location: center, modifierFlags: [], timestamp: 0.2,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 2, pressure: 1))
            view.mouseDown(with: event)
        }
        let interrupted = view.zoom
        #expect(interrupted >= 1)
        if operation == "fit" || operation == "doubleClick" { #expect(interrupted == 1) }
        #expect(!view.isReturningToFit)
        view.advanceZoomReturn(elapsed: 0.28)
        #expect(view.zoom == interrupted)
        withExtendedLifetime(window) {}
    }

    @Test("ゴムから戻る途中の新しいピンチは同じ見た目の倍率から続く", .timeLimit(.minutes(1)))
    func pinchInterruptsRubberWithoutJumping() async throws {
        let (view, window) = try makeSinglePagePaper()
        view.shouldReduceMotion = { false }
        let center = NSPoint(x: 200, y: 300)
        view.magnify(by: 0, at: center, phase: .began, time: 0)
        view.magnify(by: -0.5, at: center, phase: .changed, time: 0.5)
        view.magnify(by: 0, at: center, phase: .ended, time: 0.6)
        view.advanceZoomReturn(elapsed: 0.1)
        let interrupted = view.displayedZoom
        view.magnify(by: 0, at: center, phase: .began, time: 0.7)
        #expect(!view.isReturningToFit)
        #expect(abs(view.displayedZoom - interrupted) < 0.000001)
        view.magnify(by: 0.1, at: center, phase: .changed, time: 0.8)
        #expect(view.displayedZoom > interrupted)
        withExtendedLifetime(window) {}
    }

    @Test("ピンチの拡大は600%で止まり指を閉じればすぐ縮む", .timeLimit(.minutes(1)))
    func pinchStopsAtMaximum() async throws {
        let (view, window) = try makeSinglePagePaper()
        let center = NSPoint(x: 200, y: 300)
        view.magnify(by: 0, at: center, phase: .began, time: 0)
        view.magnify(by: 10, at: center, phase: .changed, time: 1)
        #expect(view.zoom == 6)
        view.magnify(by: -0.1, at: center, phase: .changed, time: 2)
        #expect(abs(view.zoom - 5.4) < 0.001)
        withExtendedLifetime(window) {}
    }

    @Test(
        "戻りの途中で紙の外縁を露出せず通常の100%と同じ位置に着く", .timeLimit(.minutes(1)),
        arguments: [ViewOptions.Transition.instant, .scroll])
    func returnLandsAtFitPosition(transition: ViewOptions.Transition) async throws {
        let (view, window) = try makeSinglePagePaper()
        let (reference, referenceWindow) = try makeSinglePagePaper()
        let options = ViewOptions(
            layout: .single, scrollAxis: .vertical, transition: transition, showsCoverAlone: false)
        let center = NSPoint(x: 100, y: 400)
        for paper in [view, reference] {
            paper.apply(options)
            paper.goToPage(index: 3)
            paper.setZoom(3, anchor: center)
        }
        view.shouldReduceMotion = { false }
        let page = try #require(view.document?.page(at: 3))
        let referencePage = try #require(reference.document?.page(at: 3))
        reference.setZoom(2.4, anchor: center)
        reference.setZoom(1, anchor: nil)
        let fitted = reference.convert(referencePage.bounds(for: .cropBox), from: referencePage)
        view.magnify(by: 0, at: center, phase: .began, time: 0)
        view.magnify(by: -0.2, at: center, phase: .changed, time: 0.04)
        for frame in 0...28 {
            view.advanceZoomReturn(elapsed: Double(frame) / 100)
            var rect = view.convert(page.bounds(for: .cropBox), from: page)
            if options.isContinuous, let document = view.document {
                for index in 0..<document.pageCount {
                    let other = try #require(document.page(at: index))
                    rect = rect.union(view.convert(other.bounds(for: .cropBox), from: other))
                }
            }
            #expect(rect.minX <= 1 && rect.minY <= 1, "frame \(frame): \(rect)")
            #expect(rect.maxX >= view.bounds.maxX - 1 && rect.maxY >= view.bounds.maxY - 1, "frame \(frame): \(rect)")
        }
        let landed = view.convert(page.bounds(for: .cropBox), from: page)
        #expect(abs(landed.minX - fitted.minX) < 1, "landed \(landed), fitted \(fitted)")
        #expect(abs(landed.minY - fitted.minY) < 1, "landed \(landed), fitted \(fitted)")
        withExtendedLifetime((window, referenceWindow)) {}
    }

    @Test(
        "ゴムの途中で文書を差し替えると表示とモデルが100%にそろい残りのピンチを無視する",
        .timeLimit(.minutes(1)), arguments: [false, true])
    func replacementClearsRubber(isReturning: Bool) async throws {
        let (view, window) = try makeSinglePagePaper()
        view.shouldReduceMotion = { false }
        let fitted = view.scaleFactor
        var modelZoom = 1.0
        view.onZoomChange = { modelZoom = $0 }
        let center = NSPoint(x: 200, y: 300)
        view.magnify(by: 0, at: center, phase: .began, time: 0)
        view.magnify(by: -0.5, at: center, phase: .changed, time: 0.5)
        if isReturning {
            view.magnify(by: 0, at: center, phase: .ended, time: 0.6)
            view.advanceZoomReturn(elapsed: 0.1)
            #expect(view.isReturningToFit)
        }
        #expect(view.displayedZoom < 1)
        let replacement = try #require(PDFDocument(data: TestFixtures.pdf("replacement", pages: 3)))
        view.show(replacement, at: 1)
        #expect(view.document === replacement)
        #expect(view.zoom == 1 && view.displayedZoom == 1 && modelZoom == 1)
        #expect(abs(view.scaleFactor - fitted) < 0.001)
        #expect(!view.isReturningToFit)
        view.advanceZoomReturn(elapsed: 0.28)
        view.magnify(by: 0.5, at: center, phase: .changed, time: 0.7)
        view.magnify(by: 0, at: center, phase: .ended, time: 0.8)
        #expect(view.zoom == 1 && view.displayedZoom == 1)
        view.magnify(by: 0, at: center, phase: .began, time: 1)
        view.magnify(by: 0.5, at: center, phase: .changed, time: 1.1)
        #expect(abs(view.zoom - 1.5) < 0.001)
        withExtendedLifetime(window) {}
    }

    @Test("文書の差し替えでも利用者が選んだ100%以上の倍率は保つ", .timeLimit(.minutes(1)))
    func replacementKeepsChosenZoom() async throws {
        let (view, window) = try makeSinglePagePaper()
        view.setZoom(2, anchor: nil)
        let replacement = try #require(PDFDocument(data: TestFixtures.pdf("replacement", pages: 3)))
        view.show(replacement, at: 1)
        #expect(view.zoom == 2 && view.displayedZoom == 2)
        withExtendedLifetime(window) {}
    }

    @Test(
        "連続表示の戻り途中でページを移動すると100%になり後続フレームでも移動先を保つ",
        .timeLimit(.minutes(1)), arguments: [false, true])
    func pageNavigationFinishesReturn(turn: Bool) async throws {
        let (view, window) = try makeSinglePagePaper()
        view.apply(ViewOptions(layout: .single, scrollAxis: .vertical, transition: .scroll, showsCoverAlone: false))
        view.shouldReduceMotion = { false }
        let center = NSPoint(x: 200, y: 300)
        view.setZoom(3, anchor: center)
        view.magnify(by: 0, at: center, phase: .began, time: 0)
        view.magnify(by: -0.2, at: center, phase: .changed, time: 0.04)
        view.advanceZoomReturn(elapsed: 0.1)
        #expect(view.isReturningToFit)
        let targetPage = turn ? view.currentPageIndex + 1 : 4
        if turn { view.turnPage(forward: true) } else { view.goToPage(index: targetPage) }
        #expect(view.currentPageIndex == targetPage)
        let destination = try #require(view.documentView?.enclosingScrollView?.contentView.bounds.origin)
        #expect(!view.isReturningToFit)
        #expect(view.zoom == 1 && view.displayedZoom == 1)
        for elapsed in [0.14, 0.28] {
            view.advanceZoomReturn(elapsed: elapsed)
            #expect(view.currentPageIndex == targetPage)
            #expect(view.documentView?.enclosingScrollView?.contentView.bounds.origin == destination)
        }
        withExtendedLifetime(window) {}
    }

    @Test("SwiftUIへ倍率を往復しても戻りが途中で止まらずモデルと表示が100%にそろう", .timeLimit(.minutes(1)))
    func returnSurvivesSwiftUIFeedback() async throws {
        let document = try #require(PDFDocument(data: TestFixtures.pdf("feedback", pages: 6)))
        let model = ZoomFeedbackModel()
        let host = NSHostingView(rootView: ZoomFeedbackPaper(document: document, model: model))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 594), styleMask: [.titled], backing: .buffered,
            defer: true)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let view = try #require(host.paperView)
        view.shouldReduceMotion = { false }
        let center = NSPoint(x: 200, y: 300)
        view.setZoom(3, anchor: center)
        host.layout()
        #expect(model.renderedZoom == 3)
        view.magnify(by: 0, at: center, phase: .began, time: 0)
        view.magnify(by: -0.2, at: center, phase: .changed, time: 0.04)
        for elapsed in [0.04, 0.1, 0.18, 0.24] {
            view.advanceZoomReturn(elapsed: elapsed)
            let reported = model.zoom
            // Force the hosting view to process its pending graph update, without waiting on wall-clock frames.
            host.layout()
            #expect(host.paperView === view)
            #expect(model.renderedZoom == reported)
            #expect(view.zoom == reported)
            #expect(view.isReturningToFit)
        }
        view.advanceZoomReturn(elapsed: 0.28)
        host.layout()
        #expect(model.renderedZoom == 1)
        #expect(model.zoom == 1 && view.zoom == 1 && view.displayedZoom == 1)
        #expect(!view.isReturningToFit)
        withExtendedLifetime(window) {}
    }

    @Test("紙に重なるパネルの上のピンチは、紙の拡大に使わない", .timeLimit(.minutes(1)))
    func pinchOverAPanelIsNotThePapers() async throws {
        let document = try #require(PDFDocument(data: TestFixtures.pdf("overlay", pages: 2)))
        let options = ViewOptions(layout: .single, scrollAxis: .vertical, transition: .instant, showsCoverAlone: false)
        let paper = PaperView(
            document: document, initialPageIndex: 0, options: options, zoom: 1, controller: PaperController(),
            onZoomChange: { _ in }, onPageChange: { _ in }, onTurn: {}, onKey: { _ in false })
        // As the thumbnails and the Smart Removal panel do, a panel covers the right side of the paper.
        let root = ZStack(alignment: .trailing) {
            paper
            Color.gray.frame(width: 120)
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 594), styleMask: [.titled], backing: .buffered,
            defer: true)
        let host = NSHostingView(rootView: root)
        window.contentView = host
        for _ in 0..<10 {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
        let view = try #require(host.paperView)
        #expect(view.isPaper(atWindowPoint: NSPoint(x: 100, y: 300)))
        #expect(!view.isPaper(atWindowPoint: NSPoint(x: 380, y: 300)))
        withExtendedLifetime(window) {}
    }

    @Test("文字を選択のときは紙の端をクリックしてもページを送らず、やめると端のクリックで送る", .timeLimit(.minutes(1)))
    func clickWhileSelectingTextKeepsThePage() async throws {
        let (view, window) = try makeSinglePagePaper()
        let edge = NSPoint(x: 410, y: 300)
        view.selectsText = true
        try clickThroughPDFKit(view, in: window, at: edge)
        #expect(view.currentPageIndex == 0)
        view.selectsText = false
        try click(view, in: window, at: edge)
        #expect(view.currentPageIndex == 1)
        withExtendedLifetime(window) {}
    }

    @Test(
        "⌥ を押している間は、文字の選択と窓の移動が入れ替わる",
        arguments: [(false, false, false), (false, true, true), (true, false, true), (true, true, false)])
    func optionSwapsTheDrag(selecting: Bool, option: Bool, selects: Bool) throws {
        let view = PaperPDFView(frame: NSRect(x: 0, y: 0, width: 420, height: 594))
        view.selectsText = selecting
        let event = try mouseEvent(.leftMouseDown, at: NSPoint(x: 100, y: 100), option: option, windowNumber: 0)
        #expect(view.selectsText(for: event) == selects)
    }

    @Test("⌥ で一時的に文字を選ぶときは、⌥ を外して PDFKit に渡し、矩形の選択にしない")
    func optionDragSelectsTextNotARectangle() throws {
        let pressed = try mouseEvent(.leftMouseDown, at: NSPoint(x: 100, y: 100), option: true, windowNumber: 0)
        let passed = PaperPDFView.withoutOption(pressed)
        #expect(!passed.modifierFlags.contains(.option))
        #expect(passed.type == .leftMouseDown)
        #expect(passed.locationInWindow == pressed.locationInWindow)
        #expect(passed.clickCount == pressed.clickCount)
    }

    @Test("⌥ を押したドラッグは、矩形ではなく行をまたいで続く文字を選ぶ", .timeLimit(.minutes(1)))
    func optionDragSelectsContinuousText() async throws {
        let (view, window) = try makeSinglePagePaper(
            document: Self.textDocument(lines: ["alpha bravo charlie delta", "echo foxtrot golf hotel"]))
        let page = try #require(view.document?.page(at: 0))
        let text = page.string ?? ""
        // From the start of "bravo" on the first line to the end of "foxtrot" on the second: a rectangle between
        // them would leave out "delta" at the end of the first line and "echo" at the start of the second.
        let start = try windowPoint(of: "bravo", at: .start, in: text, page: page, view: view)
        let end = try windowPoint(of: "foxtrot", at: .end, in: text, page: page, view: view)
        let number = window.windowNumber
        window.postEvent(try mouseEvent(.leftMouseDragged, at: end, option: true, windowNumber: number), atStart: false)
        window.postEvent(try mouseEvent(.leftMouseUp, at: end, option: true, windowNumber: number), atStart: false)
        view.mouseDown(with: try mouseEvent(.leftMouseDown, at: start, option: true, windowNumber: number))
        let selected = view.currentSelection?.string ?? ""
        #expect(selected.contains("delta"))
        #expect(selected.contains("echo"))
        #expect(!selected.contains("alpha"))
        #expect(!selected.contains("hotel"))
        withExtendedLifetime(window) {}
    }

    @Test("本文の右クリック・Controlクリックは文字選択モードでだけ単語を選ぶ", arguments: [false, true], [false, true])
    func contextClickFollowsSelectionMode(selecting: Bool, controlClick: Bool) throws {
        let (view, window) = try makeSinglePagePaper(document: Self.textDocument())
        view.selectsText = selecting
        let page = try #require(view.document?.page(at: 0))
        let text = try #require(page.string)
        let location = try windowPoint(of: "selection", at: .start, in: text, page: page, view: view)
        let event = try #require(
            NSEvent.mouseEvent(
                with: controlClick ? .leftMouseDown : .rightMouseDown, location: location,
                modifierFlags: controlClick ? [.control] : [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let menu = view.menu(for: event)
        #expect((menu != nil) == selecting)
        if let menu {
            // PDFKit selects the word as the menu opens, after constructing its items.
            menu.delegate?.menuWillOpen?(menu)
        }
        #expect((view.currentSelection?.string ?? "") == (selecting ? "selection" : ""))
        withExtendedLifetime(window) {}
    }

    private enum Edge { case start, end }

    /// The window point at the first or last character of `word`, a little inside the glyph.
    private func windowPoint(
        of word: String, at edge: Edge, in text: String, page: PDFPage, view: PaperPDFView
    ) throws -> NSPoint {
        let range = try #require(text.range(of: word))
        let index =
            edge == .start
            ? text.distance(from: text.startIndex, to: range.lowerBound)
            : text.distance(from: text.startIndex, to: range.upperBound) - 1
        let bounds = view.convert(page.characterBounds(at: index), from: page)
        let point = NSPoint(x: edge == .start ? bounds.minX + 1 : bounds.maxX - 1, y: bounds.midY)
        return view.convert(point, to: nil)
    }

    @Test("すべて選択は文字を選択のときだけ効き、文字を選択をやめると選択を消す", .timeLimit(.minutes(1)))
    func selectAllFollowsTheMode() async throws {
        let (view, window) = try makeSinglePagePaper(document: Self.textDocument())
        view.selectAll(nil)
        #expect(view.currentSelection?.string?.isEmpty ?? true)
        view.selectsText = true
        view.selectAll(nil)
        let selected = view.currentSelection?.string ?? ""
        #expect(selected.contains("Surimono"))
        view.selectsText = false
        #expect(view.currentSelection?.string?.isEmpty ?? true)
        withExtendedLifetime(window) {}
    }

    /// PDFKit's text selection tracks the mouse in a loop of its own until the button goes up, so the release has to
    /// wait in the event queue before the press is sent.
    private func clickThroughPDFKit(_ view: PaperPDFView, in window: NSWindow, at point: NSPoint) throws {
        window.postEvent(try mouseEvent(.leftMouseUp, at: point, windowNumber: window.windowNumber), atStart: false)
        view.mouseDown(with: try mouseEvent(.leftMouseDown, at: point, windowNumber: window.windowNumber))
    }

    private func click(_ view: PaperPDFView, in window: NSWindow, at point: NSPoint) throws {
        view.mouseDown(with: try mouseEvent(.leftMouseDown, at: point, windowNumber: window.windowNumber))
        view.mouseUp(with: try mouseEvent(.leftMouseUp, at: point, windowNumber: window.windowNumber))
    }

    private func mouseEvent(
        _ type: NSEvent.EventType, at point: NSPoint, option: Bool = false, windowNumber: Int
    ) throws -> NSEvent {
        try #require(
            NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: option ? [.option] : [], timestamp: 0,
                windowNumber: windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    /// Six pages that carry lines of text, which PDFKit can select.
    private static func textDocument(lines: [String]? = nil) throws -> PDFDocument {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let consumer = try #require(CGDataConsumer(data: data as CFMutableData))
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        for page in 1...6 {
            context.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            for (number, line) in (lines ?? ["Surimono selection page \(page)"]).enumerated() {
                NSAttributedString(string: line, attributes: [.font: NSFont.systemFont(ofSize: 24)])
                    .draw(at: NSPoint(x: 72, y: 720 - CGFloat(number) * 40))
            }
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()
        return try #require(PDFDocument(data: data as Data))
    }

    /// A paper view of a six-page PDF filling a window. It is used without SwiftUI, whose fixed zoom input would
    /// otherwise set the zoom back on its next update.
    @Test("新しい文書は読んでいるページで開き、足りない文書では最後のページを出しても読んでいるページは変えない", .timeLimit(.minutes(1)))
    func newDocumentsOpenAtTheReadingPosition() async throws {
        let long = try #require(PDFDocument(data: TestFixtures.pdf("paper-long", pages: 10)))
        let short = try #require(PDFDocument(data: TestFixtures.pdf("paper-short", pages: 6)))
        let reading = ReadingModel(document: long, page: 8)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 594), styleMask: [.titled], backing: .buffered,
            defer: true)
        let host = NSHostingView(rootView: ReadingPaper(model: reading))
        window.contentView = host
        func settle() async throws {
            for _ in 0..<5 {
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        try await settle()
        let view = try #require(host.paperView)
        #expect(view.currentPageIndex == 8)
        // A theme with fewer pages being tried: the paper shows its last page, and the model keeps reading page 9.
        reading.document = short
        try await settle()
        #expect(view.currentPageIndex == 5)
        reading.document = long
        try await settle()
        #expect(view.currentPageIndex == 8)
        withExtendedLifetime(window) {}
    }

    @Test(
        "追加の送り方はページを送り、動きを減らす設定では効果を付けない",
        arguments: [ViewOptions.Transition.cover, .reveal, .wipe, .zoom])
    func additionalTransitions(transition: ViewOptions.Transition) throws {
        let (view, window) = try makeSinglePagePaper()
        if view.layer == nil { view.layer = CALayer() }
        view.apply(
            ViewOptions(layout: .single, scrollAxis: .horizontal, transition: transition, showsCoverAlone: false))
        view.shouldReduceMotion = { false }
        view.turnPage(forward: true)
        #expect(view.currentPageIndex == 1)
        #expect(view.layer?.animation(forKey: "transition") != nil)
        view.layer?.removeAllAnimations()
        view.shouldReduceMotion = { true }
        view.turnPage(forward: false)
        #expect(view.currentPageIndex == 0)
        #expect(view.layer?.animation(forKey: "transition") == nil)
        #expect(view.layer?.animation(forKey: "pageTurnScale") == nil)
        withExtendedLifetime(window) {}
    }

    @Test("紙面を解体すると次のキー・ビューを外し、紙面内にあるフォーカスだけを窓に返す", arguments: [true, false])
    func retireClearsPaperFocus(focusInsidePaper: Bool) throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered,
            defer: true)
        let root = try #require(window.contentView)
        let paper = PaperPDFView(frame: root.bounds)
        root.addSubview(paper)
        let editor = NSTextView(frame: root.bounds)
        (focusInsidePaper ? paper : root).addSubview(editor)
        window.autorecalculatesKeyViewLoop = false
        window.initialFirstResponder = focusInsidePaper ? paper : editor
        paper.nextKeyView = editor
        try #require(window.makeFirstResponder(editor) && window.firstResponder === editor)
        try #require(paper.nextKeyView === editor)

        PaperView.dismantleNSView(paper, coordinator: ())

        #expect(paper.nextKeyView == nil)
        if focusInsidePaper {
            #expect(window.firstResponder === window)
            #expect(window.initialFirstResponder == nil)
        } else {
            #expect(window.firstResponder === editor)
            #expect(window.initialFirstResponder === editor)
        }
    }

    @Test("表示していない窓で文書を開いた紙面を解体して外すと、紙面自体が解放される")
    func dismantledPaperDeallocatesInHiddenWindow() async throws {
        let tileClock = ManualPaperTileClock()
        weak var releasedPaper: PaperPDFView?
        weak var displayedPDF: PDFDocument?
        try autoreleasepool {
            let (paper, window) = try makeSinglePagePaper(tileClock: tileClock)
            try #require(!window.isVisible && paper.window === window && paper.document != nil)
            releasedPaper = paper
            displayedPDF = paper.document
            window.isReleasedWhenClosed = false
            PaperView.dismantleNSView(paper, coordinator: ())
            window.contentView = nil
            window.close()
            #expect(paper.isRetired && paper.document == nil)
        }

        // The tile clock holds the PDFs. Give pending framework and main-queue work its own turns after teardown.
        autoreleasepool { tileClock.advance(by: .seconds(1)) }
        let deadline = ContinuousClock.now + .seconds(3)
        while (releasedPaper != nil || displayedPDF != nil) && ContinuousClock.now < deadline {
            autoreleasepool {
                _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
            }
            await Task.yield()
        }
        #expect(displayedPDF == nil)
        #expect(releasedPaper == nil)
    }

    @Test("直前の元と表示用の文書は次の差し替えまで生き、紙を開いたまま両方とも解放される")
    func replacedDocumentsAreReleased() async throws {
        let (view, window) = try makeSinglePagePaper()
        let single = ViewOptions(layout: .single, scrollAxis: .vertical, transition: .instant, showsCoverAlone: false)
        weak var oldSource: PDFDocument?
        weak var oldCopy: PDFDocument?
        try autoreleasepool {
            let first = try #require(PDFDocument(data: TestFixtures.pdf("first", pages: 3)))
            view.configure(first, at: 0, options: single, logicalMargin: nil, showsPageNumbers: true)
            oldSource = first
            let copy: PDFDocument = try #require(view.document)
            try #require(copy !== first)
            oldCopy = copy
            let replacement = try #require(PDFDocument(data: TestFixtures.pdf("replacement", pages: 3)))
            view.configure(replacement, at: 0, options: single, logicalMargin: nil, showsPageNumbers: true)
        }
        try await Task.sleep(for: .milliseconds(50))
        #expect(oldSource != nil && oldCopy != nil)
        let third = try #require(PDFDocument(data: TestFixtures.pdf("third", pages: 3)))
        view.configure(third, at: 0, options: single, logicalMargin: nil, showsPageNumbers: true)
        let deadline = ContinuousClock.now + .seconds(5)
        while (oldSource != nil || oldCopy != nil) && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(oldSource == nil)
        #expect(oldCopy == nil)
        #expect(view.document?.pageCount == 3)
        withExtendedLifetime(window) {}
    }

    #if DEBUG
        @Test("紙面を解体すると、古い世代は残りの猶予で、直近の二世代は解体から1秒でPDFを手放す")
        func dismantlingReleasesDisplayedGenerations() async throws {
            let (view, window) = try makeSinglePagePaper()
            let single = ViewOptions(layout: .single, scrollAxis: .vertical, transition: .fade, showsCoverAlone: false)
            let clock = ManualPaperTileClock()
            view.tileClock = clock
            weak var olderSource: PDFDocument?
            weak var olderCopy: PDFDocument?
            weak var previousSource: PDFDocument?
            weak var previousCopy: PDFDocument?
            weak var currentSource: PDFDocument?
            weak var currentCopy: PDFDocument?
            try autoreleasepool {
                var spread = single
                spread.layout = .spread
                let older = try #require(PDFDocument(data: TestFixtures.pdf("older", pages: 3)))
                view.configure(older, at: 0, options: spread, logicalMargin: nil, showsPageNumbers: true)
                olderSource = older
                olderCopy = view.document
                try #require(olderCopy != nil && olderCopy !== older)
                let source = try #require(PDFDocument(data: TestFixtures.pdf("first", pages: 3)))
                view.configure(source, at: 0, options: single, logicalMargin: nil, showsPageNumbers: true)
                previousSource = source
                let firstCopy: PDFDocument = try #require(view.document)
                previousCopy = firstCopy
                try #require(firstCopy !== source)
                let replacement = try #require(PDFDocument(data: TestFixtures.pdf("second", pages: 3)))
                view.configure(replacement, at: 0, options: spread, logicalMargin: nil, showsPageNumbers: true)
                currentSource = replacement
                let secondCopy: PDFDocument = try #require(view.document)
                currentCopy = secondCopy
                try #require(secondCopy !== replacement)
                try #require(view.shownDocumentCount >= 3)
                clock.advance(by: .milliseconds(400))

                PaperView.dismantleNSView(view, coordinator: ())
                #expect(view.accessibilityFocusedUIElement == nil && view.accessibilityHitTest(.zero) == nil)
                #expect(!view.isAccessibilityElement() && view.accessibilityChildren()?.isEmpty == true)
                #expect(view.document == nil)
                #expect(view.shownDocumentCount == 0)
            }
            clock.advance(by: .milliseconds(599))
            #expect(olderSource != nil && olderCopy != nil)
            clock.advance(by: .milliseconds(1))
            try await ShortcutMenuBaselineTests.waitForMenu { olderSource == nil && olderCopy == nil }
            clock.advance(by: .milliseconds(399))
            #expect(previousSource != nil && previousCopy != nil && currentSource != nil && currentCopy != nil)
            clock.advance(by: .milliseconds(1))
            try await ShortcutMenuBaselineTests.waitForMenu {
                previousSource == nil && previousCopy == nil && currentSource == nil && currentCopy == nil
            }
            withExtendedLifetime((view, window)) {}
        }

        @Test("停止中のページ送りのPDFは、二度差し替えて通常の猶予が切れても、紙面の解体から1秒間保持される")
        func dismantlingKeepsPausedTurnForFullGrace() async throws {
            let (view, window) = try makeSinglePagePaper()
            let clock = ManualPaperTileClock()
            view.tileClock = clock
            let single = ViewOptions(layout: .single, scrollAxis: .vertical, transition: .fade, showsCoverAlone: false)
            var spread = single
            spread.layout = .spread
            weak var turningSource: PDFDocument?
            weak var turningCopy: PDFDocument?
            weak var turnDelegate: (any CAAnimationDelegate)?
            try autoreleasepool {
                let source = try #require(PDFDocument(data: TestFixtures.pdf("turning", pages: 3)))
                view.configure(source, at: 0, options: single, logicalMargin: nil, showsPageNumbers: true)
                turningSource = source
                turningCopy = view.document
                try #require(turningCopy != nil && turningCopy !== source)
                if view.layer == nil { view.layer = CALayer() }
                view.shouldReduceMotion = { false }
                let progress = PaperPDFView.frozenTurnProgress
                defer { PaperPDFView.frozenTurnProgress = progress }
                PaperPDFView.frozenTurnProgress = 0.5
                view.turnPage(forward: true)
                turnDelegate = try #require(view.layer?.animation(forKey: "transition")?.delegate)

                for name in ["previous", "current"] {
                    let replacement = try #require(PDFDocument(data: TestFixtures.pdf(name, pages: 3)))
                    view.configure(replacement, at: 0, options: spread, logicalMargin: nil, showsPageNumbers: true)
                }
                clock.advance(by: .seconds(1))
                try #require(view.shownDocumentCount == 3)
                let turn = try #require(view.layer?.animation(forKey: "transition"))
                try #require(turn.speed == 0 && turnDelegate != nil && turn.delegate === turnDelegate)
                PaperView.dismantleNSView(view, coordinator: ())
                #expect(view.layer?.animation(forKey: "transition") == nil)
            }
            // Let Core Animation drop its own reference before observing the timer's hold.
            try await ShortcutMenuBaselineTests.waitForMenu { turnDelegate == nil }
            clock.advance(by: .milliseconds(999))
            #expect(turningSource != nil)
            #expect(turningCopy != nil)
            clock.advance(by: .milliseconds(1))
            try await ShortcutMenuBaselineTests.waitForMenu { turningSource == nil && turningCopy == nil }
            withExtendedLifetime((view, window)) {}
        }

        @Test("停止したページ送りは、文書を二度差し替えてもアニメーションを外すまで元の紙を持つ")
        func pausedTurnOwnsItsPaper() async throws {
            let (view, window) = try makeSinglePagePaper()
            let options = ViewOptions(layout: .single, scrollAxis: .vertical, transition: .fade, showsCoverAlone: false)
            view.apply(options)
            if view.layer == nil { view.layer = CALayer() }
            view.shouldReduceMotion = { false }
            weak let outgoing = view.document
            let previous = PaperPDFView.frozenTurnProgress
            PaperPDFView.frozenTurnProgress = 0.5
            view.turnPage(forward: true)
            PaperPDFView.frozenTurnProgress = previous
            // A compositor copy can outlive the animation attached to PDFView during replacement.
            let playback = CALayer()
            try autoreleasepool {
                let turn = try #require(view.layer?.animation(forKey: "transition"))
                try #require(turn.speed == 0)
                let copy = try #require(turn.copy() as? CATransition)
                // A standalone layer can discard even a zero-speed transition at commit. This copy must stay
                // installed until the test removes it, so it actually exercises the delegate's lifetime.
                copy.isRemovedOnCompletion = false
                playback.add(copy, forKey: "transition")
                view.layer?.removeAllAnimations()
            }
            try autoreleasepool {
                for name in ["second", "third"] {
                    let source = try #require(PDFDocument(data: TestFixtures.pdf(name, pages: 3)))
                    view.configure(source, at: 0, options: options, logicalMargin: nil, showsPageNumbers: false)
                }
            }
            try await Task.sleep(for: .milliseconds(1200))
            try #require(playback.animation(forKey: "transition")?.speed == 0)
            #expect(view.shownDocumentCount == 2)
            #expect(outgoing != nil)
            playback.removeAllAnimations()
            let deadline = ContinuousClock.now + .seconds(5)
            while outgoing != nil && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
            #expect(outgoing == nil)
            withExtendedLifetime(window) {}
        }
    #endif

    @Test("単ページのまま連続スクロールに変えてすぐ二度読み直すと、古い文書は猶予の後に解放される")
    func scrollingChangeProtectsOutgoingDocument() async throws {
        let paged = ViewOptions(layout: .single, scrollAxis: .vertical, transition: .instant, showsCoverAlone: false)
        var scrolling = paged
        scrolling.transition = .scroll
        let (view, window) = try makeSinglePagePaper()
        let second = try #require(PDFDocument(data: TestFixtures.pdf("second", pages: 2)))
        let third = try #require(PDFDocument(data: TestFixtures.pdf("third", pages: 2)))
        weak var outgoing: PDFDocument?
        try autoreleasepool {
            let first = try #require(PDFDocument(data: TestFixtures.pdf("first", pages: 2)))
            view.configure(first, at: 0, options: paged, logicalMargin: nil, showsPageNumbers: false)
            outgoing = view.document
            view.apply(scrolling)
            #expect(view.displayMode == .singlePageContinuous)
            view.configure(second, at: 0, options: scrolling, logicalMargin: nil, showsPageNumbers: false)
            view.configure(third, at: 0, options: scrolling, logicalMargin: nil, showsPageNumbers: false)
        }
        #expect(outgoing != nil)
        #if DEBUG
            #expect(view.shownDocumentCount > 2)
        #endif
        let deadline = ContinuousClock.now + .seconds(5)
        while outgoing != nil && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(outgoing == nil)
        withExtendedLifetime(window) {}
    }

    @Test("単ページと見開きを続けて切り替えても古いページに親があり、再読み込み後は2世代に戻る")
    func toggledLayoutsReuseViewCopies() async throws {
        let single = ViewOptions(layout: .single, scrollAxis: .vertical, transition: .instant, showsCoverAlone: false)
        let spread = ViewOptions(layout: .spread, scrollAxis: .horizontal, transition: .instant, showsCoverAlone: false)
        let (view, window) = try makeSinglePagePaper()
        let source = try #require(PDFDocument(data: TestFixtures.pdf("toggle", pages: 3)))
        let replacement = try #require(PDFDocument(data: TestFixtures.pdf("next", pages: 3)))
        view.configure(source, at: 0, options: single, logicalMargin: nil, showsPageNumbers: true)
        let singlePage = try #require(view.document?.page(at: 0))
        view.configure(source, at: 0, options: spread, logicalMargin: nil, showsPageNumbers: true)
        let spreadPage = try #require(view.document?.page(at: 0))
        try #require(singlePage.document != nil && singlePage.document !== spreadPage.document)
        #if DEBUG
            // The helper installed a different document while initially configuring PDFKit's display mode.
            let ready = ContinuousClock.now + .seconds(5)
            while view.shownDocumentCount > 2 && ContinuousClock.now < ready {
                try await Task.sleep(for: .milliseconds(20))
            }
            try #require(view.shownDocumentCount == 2)
        #endif
        for _ in 0..<5 {
            view.apply(single)
            #expect(view.document === singlePage.document)
            #expect(spreadPage.document != nil)
            try await Task.sleep(for: .milliseconds(20))
            view.apply(spread)
            #expect(view.document === spreadPage.document)
            #expect(singlePage.document != nil)
            try await Task.sleep(for: .milliseconds(20))
        }
        // The reader reloads immediately after changing layout. Its old tile can now be two swaps behind.
        view.configure(replacement, at: 0, options: spread, logicalMargin: nil, showsPageNumbers: true)
        #expect(singlePage.document != nil && spreadPage.document != nil)
        #if DEBUG
            #expect(view.shownDocumentCount == 3)
            let deadline = ContinuousClock.now + .seconds(5)
            while view.shownDocumentCount > 2 && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(view.shownDocumentCount == 2)
        #endif
        #expect(spreadPage.document != nil)
        withExtendedLifetime(window) {}
    }

    /// The left edge in the view of the page at `index`, or of the spread it belongs to.
    private func leftEdge(of index: Int, layout: ViewOptions.Layout, in view: PaperPDFView) throws -> CGFloat {
        let indices = layout == .spread ? [index, index + 1] : [index]
        return try indices.map { index in
            let page = try #require(view.document?.page(at: index))
            return view.convert(page.bounds(for: .cropBox), from: page).minX
        }.min() ?? .infinity
    }

    private func makeSinglePagePaper(document: PDFDocument? = nil, tileClock: PaperTileClock? = nil) throws
        -> (PaperPDFView, NSWindow)
    {
        let document = try document ?? #require(PDFDocument(data: TestFixtures.pdf("pinch", pages: 6)))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 594), styleMask: [.titled], backing: .buffered,
            defer: true)
        let view = PaperPDFView(frame: NSRect(x: 0, y: 0, width: 420, height: 594))
        if let tileClock { view.tileClock = tileClock }
        window.contentView = view
        view.show(document, at: 0)
        view.apply(ViewOptions(layout: .single, scrollAxis: .vertical, transition: .instant, showsCoverAlone: false))
        view.layoutSubtreeIfNeeded()
        return (view, window)
    }
}

extension NSView {
    fileprivate var paperView: PaperPDFView? {
        self as? PaperPDFView ?? subviews.lazy.compactMap(\.paperView).first
    }
}

@MainActor
@Observable
private final class ZoomFeedbackModel {
    var zoom = 1.0
    @ObservationIgnored var renderedZoom = 1.0
    let controller = PaperController()
}

@MainActor
private struct ZoomFeedbackPaper: View {
    let document: PDFDocument
    let model: ZoomFeedbackModel

    var body: some View {
        PaperView(
            document: document, initialPageIndex: 0,
            options: ViewOptions(layout: .single, scrollAxis: .vertical, transition: .instant, showsCoverAlone: false),
            zoom: model.zoom, controller: model.controller,
            onZoomChange: { model.zoom = $0 }, onPageChange: { _ in }, onTurn: {}, onKey: { _ in false }
        )
        .onChange(of: model.zoom, initial: true) { _, value in model.renderedZoom = value }
    }
}

/// Stands in for the window's model: the document on the paper and the reading position, which a trial leaves alone.
@MainActor
@Observable
private final class ReadingModel {
    var document: PDFDocument
    let page: Int

    init(document: PDFDocument, page: Int) {
        self.document = document
        self.page = page
    }
}

@MainActor
private struct ReadingPaper: View {
    let model: ReadingModel

    var body: some View {
        PaperView(
            document: model.document, initialPageIndex: model.page,
            options: ViewOptions(layout: .single, scrollAxis: .vertical, transition: .instant, showsCoverAlone: false),
            zoom: 1, controller: PaperController(), onZoomChange: { _ in }, onPageChange: { _ in }, onTurn: {},
            onKey: { _ in false })
    }
}

/// Synthetic mouse events, so the drag needs no pointing device.
nonisolated private final class PaperDragEvent: NSEvent {
    var kind: NSEvent.EventType = .leftMouseDown
    var target: NSWindow?
    var point = NSPoint.zero
    var dx: CGFloat = 0
    var dy: CGFloat = 0
    override var type: NSEvent.EventType { kind }
    override var window: NSWindow? { target }
    override var locationInWindow: NSPoint { point }
    override var deltaX: CGFloat { dx }
    override var deltaY: CGFloat { dy }
    override var clickCount: Int { 1 }
    override var modifierFlags: NSEvent.ModifierFlags { [] }
    override var timestamp: TimeInterval { 0 }
}
