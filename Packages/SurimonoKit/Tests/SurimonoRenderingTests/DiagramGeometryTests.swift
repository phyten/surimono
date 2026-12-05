import AppKit
import PDFKit
import SurimonoCore
import Testing
import WebKit

@testable import SurimonoRendering

@MainActor
struct DiagramGeometryTests {
    @Test("改ページをまたぐ図はどちらのページからも図全体の大きさで書き出す")
    func splitDiagramSize() throws {
        let geometry = try RenderingFixtures.pdf(count: 2)
        for index in 0..<2 {
            let page = try #require(geometry.page(at: index))
            let link = PDFAnnotation(
                bounds: CGRect(x: 50, y: 40, width: 100, height: 500), forType: .link, withProperties: nil)
            link.url = URL(string: "surimono-diagram:probe/0")
            page.addAnnotation(link)
        }
        let pass = DiagramGeometry.Pass(
            document: geometry, sources: [.init(svg: "<svg/>", heightToWidth: 10)], token: "probe")
        let diagrams = try pass.diagrams(transform: nil)
        #expect(diagrams.map(\.number) == [1, 1])
        #expect(diagrams.map(\.pointSize) == [CGSize(width: 100, height: 1000), CGSize(width: 100, height: 1000)])
    }

    @Test("ノートを挿入して余白を入れ替えると図の矩形も本文と一緒に移る")
    func finishedGeometry() async throws {
        var settings = RenderSettings(
            layout: .a4Duplex, theme: PrintTheme(id: "test", name: "Test", css: ""),
            preset: HTMLCleanupPreset(id: "none", name: "None"))
        settings.options.margins = PageMargins(top: 15, left: 30, bottom: 15, right: 10)
        settings.options.mirrorsMargins = true
        let preset = try #require(NotePaperPreset.preset(id: "hougan"))
        settings.notes = NotePages(isEnabled: true, placement: .spreadRight, presetID: preset.id, style: preset.style)
        let renderer = DocumentRenderer(paginateWithResult: { request in
            let clean = try RenderingFixtures.pdf(count: 2, size: request.pageSize)
            var result = WebPaginator.Result(document: clean)
            let geometry = try #require(clean.dataRepresentation().flatMap(PDFDocument.init(data:)))
            for index in 0..<2 {
                let page = try #require(geometry.page(at: index))
                let link = PDFAnnotation(
                    bounds: CGRect(x: 100, y: 300, width: 80, height: 30), forType: .link, withProperties: nil)
                link.url = URL(string: "surimono-diagram:probe/\(index)")
                page.addAnnotation(link)
            }
            result.diagramPass = .init(
                document: geometry,
                sources: [
                    .init(svg: "<svg/>", heightToWidth: 0.375), .init(svg: "<svg/>", heightToWidth: 0.375),
                ], token: "probe")
            return result
        })
        let source = DocumentSource(data: Data("本文".utf8), format: .markdown)
        let prepared = try await renderer.prepare(source, settings: settings)
        #expect(prepared.diagrams.map(\.pageIndex) == [1, 3])
        for diagram in prepared.diagrams {
            #expect(abs(diagram.rect.minX - 43.307) < 0.01)
            #expect(diagram.rect.minY == 300)
            #expect(prepared.viewDocument.page(at: diagram.pageIndex)?.annotations.isEmpty == true)
        }
    }

    @Test(
        "原稿の用紙指定と印刷用リンク装飾を含む紙面で表の最終行・画像・SVGを特定する", .timeLimit(.minutes(1)),
        arguments: [
            "", "@page { size: A5 landscape; margin: 5mm }",
            "@media print { a[href]::after { content: ' (' attr(href) ')' } td a { display: block } }",
        ])
    func paperGraphicRegions(css: String) async throws {
        _ = NSApplication.shared
        let rows = (0..<100).map { "<tr><td>Row-\($0)</td></tr>" }.joined()
        let html = """
            <html><head><style>\(css)</style></head><body><svg width="80" height="40"><rect width="80" height="40" fill="blue"/></svg>
            <img width="80" height="40" src="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='80' height='40'%3E%3Crect width='80' height='40' fill='red'/%3E%3C/svg%3E">
            <table>\(rows)</table></body></html>
            """
        let result = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(html.utf8), format: .html),
            settings: RenderSettings(
                layout: .a4Single, theme: PrintTheme(id: "test", name: "Test", css: ""),
                preset: HTMLCleanupPreset(id: "none", name: "None")))
        #expect(result.diagrams.contains { $0.kind == .illustration })
        #expect(result.diagrams.contains { $0.kind == .image })
        let pieces = result.diagrams.filter { $0.kind == .table }
        #expect(Set(pieces.map(\.pageIndex)).count > 1)
        #expect(Set(pieces.map(\.number)).count == 1)
        let last = try #require(pieces.last)
        let page = try #require(result.viewDocument.page(at: last.pageIndex))
        #expect(page.selection(for: last.rect)?.string?.contains("Row-99") == true)
        let png = try await PageImageExporter.graphicPNG(in: result.viewDocument, pieces: pieces)
        let rep = try #require(NSBitmapImageRep(data: png))
        #expect(rep.pixelsHigh > Int(pieces[0].rect.height * 3))
        #expect(page.annotations.allSatisfy { $0.url?.scheme != "surimono-diagram" })
    }

    @Test("横組みの同じ紙面で二段に分かれた表を本文ごと切り出さない", .timeLimit(.minutes(1)))
    func tableAcrossColumns() async throws {
        _ = NSApplication.shared
        let rows = (0..<8).map { "<tr><td>Cell\($0)</td></tr>" }.joined()
        let html = """
            <!doctype html><html><head><style>
            .columns { width: 420px; column-count: 2; column-gap: 48px; height: 220px; column-fill: auto }
            .before { height: 100px }
            .columns table { break-inside: auto !important; border-collapse: collapse }
            td { height: 24px; padding: 0 }
            </style></head><body><p>Leading</p>
            <div class="columns"><div class="before">BeforeTable</div>
            <table>\(rows)</table><div>AfterTable</div></div>
            <div><img width="32" height="20"
            src="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='32' height='20'%3E%3Crect width='32' height='20' fill='blue'/%3E%3C/svg%3E"></div></body></html>
            """
        let result = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(html.utf8), format: .html),
            settings: RenderSettings(
                layout: .a4Single, theme: PrintTheme(id: "test", name: "Test", css: ""),
                preset: HTMLCleanupPreset(id: "none", name: "None")))
        let page = try #require(result.viewDocument.page(at: 0))
        func bounds(_ label: String) throws -> CGRect {
            let selection = try #require(result.viewDocument.findString(label).first, "\(label)")
            try #require(selection.pages.first === page)
            return selection.bounds(for: page)
        }
        let first = try bounds("Cell0")
        let last = try bounds("Cell7")
        try #require(last.minX > first.maxX)
        try #require(result.diagrams.contains { $0.kind == .image })
        let pieces = result.diagrams.filter { $0.kind == .table }
        for label in ["BeforeTable", "AfterTable"] {
            let body = try bounds(label)
            let hit = RenderedDiagram.hitTest(CGPoint(x: body.midX, y: body.midY), pageIndex: 0, in: result.diagrams)
            #expect(hit == nil, "\(label) at \(body)")
            for piece in pieces where piece.pageIndex == 0 {
                #expect(page.selection(for: piece.rect)?.string?.contains(label) != true, "\(piece.rect): \(label)")
            }
        }
        #expect(pieces.isEmpty)
    }

    @Test("紙面の段をまたぐ表だけを画像書き出し用の測定から外す", .timeLimit(.minutes(1)))
    func tableProbeRejectsJoinedColumns() async throws {
        let rows = (0..<8).map { "<tr><td>Cell\($0)</td></tr>" }.joined()
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 900, height: 550))
        let nav = NavigationTracker()
        view.navigationDelegate = nav
        view.loadHTMLString(
            """
            <!doctype html><style>
            .columns { width:420px; column-count:2; column-gap:48px; height:220px; column-fill:auto }
            .before { height:100px }
            .columns table { break-inside:auto !important; border-collapse:collapse }
            td { height:24px; padding:0 }
            </style>
            <div class="columns"><div class="before">Before</div><table id="split">\(rows)</table></div>
            <div class="columns"><table id="whole"><tr><td>Whole</td></tr></table></div>
            """, baseURL: nil)
        try await WebPaginator.waitUntil(timeout: .seconds(10)) { nav.state != .loading }
        try #require(nav.state == .finished)
        let fragmentCounts = try #require(
            try await view.evaluateJavaScript(
                "['split', 'whole'].map(id => document.getElementById(id).getClientRects().length)") as? [Int])
        try #require(fragmentCounts == [2, 1])
        _ = try await view.callAsyncJavaScript(
            DiagramGeometry.anchors(printWidth: 900, token: "test"), arguments: [:], in: nil, contentWorld: .page)
        let measured = try #require(
            try await view.evaluateJavaScript(
                "['split', 'whole'].map(id => document.getElementById(id).querySelectorAll('.surimono-diagram-anchor').length)"
            )
                as? [Int])
        #expect(measured == [0, 1])
    }

    @Test("表の保存PNGは外枠と外側のセル間隔を四辺まで含む", arguments: ["separate", "collapse"])
    func tableBorderBox(collapse: String) async throws {
        let html = """
            <style>
            table { border: 6px solid #c00000; border-spacing: 9px; border-collapse: \(collapse); }
            td { border: 0; padding: 8px; }
            </style>
            <table><tbody><tr><td>Start</td></tr><tr><td>Finish</td></tr></tbody></table>
            """
        let result = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(html.utf8), format: .html),
            settings: RenderSettings(
                layout: .a4Single, theme: PrintTheme(id: "test", name: "Test", css: ""),
                preset: HTMLCleanupPreset(id: "none", name: "None")))
        let pieces = result.diagrams.filter { $0.kind == .table }
        let png = try await PageImageExporter.graphicPNG(in: result.viewDocument, pieces: pieces)
        Attachment.record(png, named: "table-border-\(collapse).png")
        let bitmap = try #require(NSBitmapImageRep(data: png))
        let w = bitmap.pixelsWide
        let h = bitmap.pixelsHigh
        func isBorder(_ image: NSBitmapImageRep, _ x: Int, _ y: Int) -> Bool {
            guard let pixel = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
            return pixel.redComponent > 0.5 && pixel.greenComponent < 0.25 && pixel.blueComponent < 0.25
        }
        for depth in [2, 5] {
            #expect(isBorder(bitmap, depth, h / 3))
            #expect(isBorder(bitmap, w - 1 - depth, h / 3))
            #expect(isBorder(bitmap, w / 3, depth))
            #expect(isBorder(bitmap, w / 3, h - 1 - depth))
        }
        // Compare the thickness of both pairs of borders with a wider crop of the clean PDF.
        // Sampling away from the row seam avoids a WebKit antialiasing gap in collapsed borders.
        let piece = try #require(pieces.first)
        let reference = RenderedDiagram(
            number: 1, pageIndex: piece.pageIndex,
            rect: piece.rect.insetBy(dx: -8, dy: -8), kind: .table)
        let full = try await PageImageExporter.graphicPNG(in: result.viewDocument, pieces: [reference])
        let uncropped = try #require(NSBitmapImageRep(data: full))
        func borderThickness(_ image: NSBitmapImageRep) -> (width: Int, height: Int) {
            let x = image.pixelsWide / 3
            let y = image.pixelsHigh / 3
            return (
                (0..<image.pixelsWide).count { isBorder(image, $0, y) },
                (0..<image.pixelsHigh).count { isBorder(image, x, $0) }
            )
        }
        let actual = borderThickness(bitmap)
        let whole = borderThickness(uncropped)
        #expect(abs(whole.width - actual.width) <= 2)
        #expect(abs(whole.height - actual.height) <= 2)
    }

    @Test("合本では各原稿の最初の表を区別し、同じ番号の別原稿を連結しない", .timeLimit(.minutes(1)))
    func binderGraphicNumbers() async throws {
        let children = ["AlphaRow", "BetaRow"].map { (label: String) in
            DocumentSource(data: Data("<table><tr><td>\(label)</td></tr></table>".utf8), format: .html).named(label)
        }
        let settings = RenderSettings(
            layout: .a4Single, theme: PrintTheme(id: "test", name: "Test", css: ""),
            preset: HTMLCleanupPreset(id: "none", name: "None"))
        let result = try await DocumentRenderer().prepare(.binder(children), settings: settings)
        let tables = result.diagrams.filter { $0.kind == .table }
        try #require(tables.map(\.number) == [1, 2])
        #expect(tables.map(\.pageIndex) == [0, 1])
        for (graphic, label) in zip(tables, ["AlphaRow", "BetaRow"]) {
            #expect(
                result.viewDocument.page(at: graphic.pageIndex)?.selection(for: graphic.rect)?.string?.contains(label)
                    == true)
        }
    }

    @Test("JavaScript が有効な著者の HTML には図表測定用の DOM 変更を行わない")
    func scriptedHTMLUsesNoProbe() async throws {
        var collects = true
        let renderer = DocumentRenderer(paginate: { request in
            collects = request.collectsDiagrams
            return try RenderingFixtures.pdf(size: request.pageSize)
        })
        let settings = RenderSettings(
            layout: .a4Single, theme: PrintTheme(id: "test", name: "Test", css: ""),
            preset: HTMLCleanupPreset(id: "none", name: "None"), allowsJavaScriptInHTML: true)
        _ = try await renderer.prepare(
            DocumentSource(data: Data("<table></table>".utf8), format: .html), settings: settings)
        #expect(!collects)
    }

    @Test("縦組みの表で見出しを選べて、表全体を取得できる場合だけPNGにできる", .timeLimit(.minutes(1)), arguments: [1, 65])
    func verticalTable(rows: Int) async throws {
        _ = NSApplication.shared
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "tategaki" })
        let body = (1...rows).map { "|PaperToken|\($0)|" }.joined(separator: "\n")
        let source = DocumentSource(
            data: Data("前書き。\n\n|品名|数|\n|---|---|\n\(body)\n\n後書き。".utf8), format: .markdown)
        let settings = RenderSettings(
            layout: .a4Single, theme: theme, preset: HTMLCleanupPreset(id: "none", name: "None"))
        let rendered = try await DocumentRenderer().prepare(source, settings: settings)
        let table = try #require(rendered.diagrams.first { $0.kind == .table })
        #expect(table.canSetTableHeader && !table.canSetBlockBreak)
        #expect(table.canExportGraphic == (rows == 1))
        if rows > 1 {
            let tiles = rendered.diagrams.filter { $0.blockID == table.blockID }
            #expect(tiles.count > 1)
            await #expect(throws: PageImageExporter.ExportError.invalidPage) {
                try await PageImageExporter.graphicPNG(in: rendered.viewDocument, pieces: tiles)
            }
            return
        }
        let page = try #require(rendered.viewDocument.page(at: table.pageIndex))
        #expect(page.selection(for: table.rect)?.string?.contains("PaperToken") == true)
        let png = try await PageImageExporter.graphicPNG(in: rendered.viewDocument, pieces: [table])
        #expect(NSBitmapImageRep(data: png) != nil)
    }

    @Test("図のPNGは紙の寸法の三倍で白地に描く", .timeLimit(.minutes(1)))
    func png() async throws {
        _ = NSApplication.shared
        let diagram = RenderedDiagram(
            number: 1, pageIndex: 0, rect: CGRect(x: 30, y: 40, width: 24, height: 12),
            svg: #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 8 4"><rect width="4" height="4"/></svg>"#)
        let bytes = try await WebPaginator.diagramPNG(diagram)
        let bitmap = try #require(NSBitmapImageRep(data: bytes))
        #expect(bitmap.pixelsWide == 72 && bitmap.pixelsHigh == 36)
        let ink = try #require(bitmap.colorAt(x: 10, y: 18)?.usingColorSpace(.sRGB))
        let white = try #require(bitmap.colorAt(x: 62, y: 18)?.usingColorSpace(.sRGB))
        #expect(ink.redComponent < 0.02 && ink.alphaComponent == 1)
        #expect(white.redComponent > 0.98 && white.alphaComponent == 1)
    }

    @Test("二つの図の位置と自然寸法のSVGを集めて数式と印刷用PDFを区別する", .timeLimit(.minutes(1)))
    func collectsDiagrams() async throws {
        _ = NSApplication.shared
        let markdown = """
            # 工作メモ

            ```mermaid
            flowchart LR
              A[Fold] --> B[Cut]
            ```

            $a^2+b^2=c^2$

            <div class="mermaid-block"><svg width="20" height="20"><rect width="20" height="20"/></svg></div>

            ```dot
            digraph { node [shape=box fixedsize=true width=1 height=0.5]; Proof }
            ```
            """
        let result = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(markdown.utf8), format: .markdown),
            settings: RenderSettings(
                layout: .a4Single, theme: PrintTheme(id: "test", name: "Test", css: "body { font-family: serif; }"),
                preset: HTMLCleanupPreset(id: "none", name: "None")))
        #expect(result.diagrams.map(\.number) == [1, 2])
        let labels = ["Fold", "Proof"]
        for (diagram, label) in zip(result.diagrams, labels) {
            let page = try #require(result.viewDocument.page(at: diagram.pageIndex))
            #expect(page.selection(for: diagram.rect)?.string?.contains(label) == true)
            #expect(page.annotations.allSatisfy { $0.url?.scheme != "surimono-diagram" })
            let root = try #require(try XMLDocument(xmlString: diagram.svg, options: []).rootElement())
            #expect(root.localName == "svg")
            #expect(root.uri == "http://www.w3.org/2000/svg")
            #expect(root.stringValue?.contains(label) == true)
            let width = try #require(root.attribute(forName: "width")?.stringValue.flatMap(Double.init))
            let height = try #require(root.attribute(forName: "height")?.stringValue.flatMap(Double.init))
            #expect(width > 0 && height > 0)
            if label == "Proof" {
                // DOT adds a four-point margin on each side of the 72 by 36 point node.
                #expect(abs(width - 80 * 96.0 / 72) < 0.1)
                #expect(abs(height - 44 * 96.0 / 72) < 0.1)
            }
        }
        if result.diagrams.count == 2 {
            #expect(!result.diagrams[0].rect.intersects(result.diagrams[1].rect))
        }
    }
}
