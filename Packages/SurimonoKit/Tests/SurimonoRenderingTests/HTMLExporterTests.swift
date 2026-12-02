import AppKit
import SurimonoCore
import Testing
import WebKit

@testable import SurimonoRendering

@MainActor
struct HTMLExporterTests {
    @Test("通常文字の予定行は書き出したHTMLを読み直しても飾り頭文字にならず、本文の装飾は残る", arguments: ["story", "magazine"])
    func exportedOrgPlanning(themeID: String) async throws {
        let input = """
            #+OPTIONS: p:t
            ** NEXT 観測予定 :night:
            SCHEDULED: <2026-12-03 Thu>
            Notes from the lighthouse.
            ** 観測記録
            Opening paragraph.
            """
        let source = DocumentSource(data: Data(input.utf8), format: .org)
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == themeID })
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        var defaults = settings.orgReading.defaults
        defaults.styleDates = false
        defaults.styleTodo = false
        settings.orgReading = .init(defaults: defaults)
        let html = try await HTMLExporter.html(source: source, settings: settings, title: "灯台の観測")
        let view = WKWebView(frame: CGRect(origin: .zero, size: PaperSize.a4.size))
        let navigation = NavigationTracker()
        view.navigationDelegate = navigation
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".html")
        defer { try? FileManager.default.removeItem(at: file) }
        try html.write(to: file, atomically: true, encoding: .utf8)
        view.loadFileURL(file, allowingReadAccessTo: file)
        try await WebPaginator.waitUntil(timeout: .seconds(10)) { navigation.state != .loading }
        try #require(navigation.state == .finished)
        let result =
            try await view.evaluateForPrinting(
                """
                const [planning, opening] = document.querySelectorAll('h2 + p');
                const first = getComputedStyle(planning, '::first-letter');
                return [planning.getAttribute('data-org-planning'), first.cssFloat,
                        first.fontSize === getComputedStyle(planning).fontSize ? 'same' : 'different',
                        getComputedStyle(opening, '::first-letter').cssFloat === 'none' ? 'plain' : 'drop-cap',
                        planning.previousElementSibling.getAttribute('data-org-task')];
                """, until: .now + .seconds(10)) as? [Any]
        let values = try #require(result)
        #expect(values.compactMap { $0 as? String } == ["", "none", "same", "drop-cap", "active"])
        if themeID == "story" {
            // The heading still has a styled tag even with the keyword set in ordinary text.
            let alignment = try await view.evaluateForPrinting(
                "return getComputedStyle(document.querySelector('h2')).textAlign;", until: .now + .seconds(10))
            #expect(alignment as? String == "start")
        }
        let rich = try await HTMLExporter.richText(source: source, settings: settings, title: "灯台の観測")
        #expect(!rich.html.contains("data-org-planning"))
        #expect(!rich.html.contains("data-org-task"))
        #expect(rich.plain.contains("SCHEDULED:"))
    }

    @Test("Orgの見出しは四つの状態値を保ち、別の要素や生成されない値の印は持ち出さない")
    func finiteOrgHeadingStates() async throws {
        let org = """
            * TODO A
            * WAITING B
            * REVIEW C
            * DONE D
            * Spare
            Paragraph.
            """
        let theme = PrintTheme(
            id: "test", name: "Test", css: "",
            script: """
                const spare = [...document.querySelectorAll('h1,h2,h3,h4,h5,h6')].at(-1);
                spare.setAttribute('data-org-task', 'unknown');
                spare.setAttribute('data-org-planning', '');
                const p = spare.nextElementSibling;
                p.setAttribute('data-org-task', 'done');
                p.setAttribute('data-org-planning', 'unknown');
                p.setAttribute('data-note', 'original');
                p.textContent = 'Filter probe';
                """)
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        var defaults = settings.orgReading.defaults
        defaults.styleTodo = false
        settings.orgReading = .init(defaults: defaults)
        let html = try await HTMLExporter.html(
            source: .init(data: Data(org.utf8), format: .org), settings: settings, title: "Schedule")
        let start = try #require(html.range(of: "<body "))
        let body = html[start.lowerBound...]
        #expect(body.contains("Filter probe"))
        for state in ["active", "active waiting", "active review", "done"] {
            #expect(body.components(separatedBy: "data-org-task=\"\(state)\"").count == 2, "\(state)")
        }
        #expect(!body.contains("data-org-planning="))
        #expect(!body.contains("data-org-task=\"unknown\""))
        #expect(!body.contains("data-note="))
    }

    @Test("入力HTMLのOrg風の段落にある独自属性は書き出さない")
    func inputPlanningAttributeIsRemoved() async throws {
        let input = """
            <!doctype html><body class="surimono format-org"><h2 data-org-task="active">Title</h2>
            <p data-org-planning data-note="note">Original</p></body>
            """
        let result = try await WebPaginator().exportHTML(
            .init(
                source: .html(input, baseURL: nil), pageSize: PaperSize.a4.size, margins: .uniform(millimeters: 10),
                preparationScript: "", title: "Input", richText: false, richTextTypeface: .style, composition: nil))
        #expect(result.html.contains(">Original</p>"))
        #expect(!result.html.contains("data-org-planning"))
        #expect(!result.html.contains("data-note"))
        #expect(!result.html.contains("data-org-task"))
    }

    @Test("HTML とリッチテキストは同じ準備を通り、PDF 印刷を始めずに書き出す", arguments: [false, true])
    func exportDoesNotPrint(richText: Bool) async throws {
        _ = NSApplication.shared
        let paginator = WebPaginator()
        var exports = 0
        paginator.didStartExporting = { _ in exports += 1 }
        let output = try await paginator.exportHTML(
            .init(
                source: .html("<!doctype html><p>Before preparation</p>", baseURL: nil),
                pageSize: CGSize(width: 400, height: 500), margins: .uniform(millimeters: 10),
                preparationScript: "document.querySelector('p').textContent = 'After preparation';",
                title: "Separate phases",
                richText: richText, richTextTypeface: .style, composition: nil))
        #expect(output.html.contains("After preparation"))
        #expect(!output.html.contains("Before preparation"))
        #expect(exports == 1)
        #expect(paginator.printStartCount == 0)
        #expect(paginator.openSessionCount == 0)
    }

    @Test("公開の互換入口でも HTML は同じで、空の PDF だけが付く")
    func legacyCombinedResult() async throws {
        let paginator = WebPaginator()
        let source = WebPaginator.Source.html("<!doctype html><p>Compatible export</p>", baseURL: nil)
        let size = CGSize(width: 400, height: 500)
        let margins = WebPaginator.Margins.uniform(millimeters: 10)
        let current = try await paginator.exportHTML(
            .init(
                source: source, pageSize: size, margins: margins, preparationScript: "", title: "Example",
                richText: false, richTextTypeface: .style, composition: nil))
        let legacy = try await paginator.paginateWithResult(
            source, pageSize: size, margins: margins, allowsJavaScript: false,
            preparationScript: "", rendersMermaid: true, rendersDiagrams: true, exportHTMLTitle: "Example")
        #expect(legacy.exportedHTML == current.html)
        #expect(legacy.document.pageCount == 0)
        #expect(legacy.issues.map(\.id) == current.issues.map(\.id))
        #expect(paginator.printStartCount == 0)
        #expect(paginator.openSessionCount == 0)
    }

    @Test("HTML とリッチテキストには選んだ欧文書体を埋め込む", .timeLimit(.minutes(1)))
    func typefaceForExportAndCopy() async throws {
        let source = DocumentSource(data: Data("# Western 本文\n\n`code`".utf8), format: .markdown)
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "standard" })
        let settings = RenderSettings(
            layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None"), typeface: .latex)
        let html = try await HTMLExporter.html(source: source, settings: settings, title: "Example")
        let rich = try await HTMLExporter.richText(source: source, settings: settings, title: "Example")
        for output in [html, rich.html] {
            #expect(output.contains("Surimono Computer Modern Typewriter"))
            #expect(output.contains("Andrey V. Panov"))
            #expect(output.components(separatedBy: "data:font/otf;base64,").count == 12)
        }
        #expect(rich.plain.contains("Western 本文"))
    }

    @Test("スライドのHTMLも原稿の寸法・組み替えたページと非表示の位置を保つ", .timeLimit(.minutes(1)))
    func beamerSlides() async throws {
        let tex = #"""
            \documentclass[aspectratio=169]{beamer}
            \begin{document}\begin{frame}{Marks}
            \only<1>{North}\only<2>{South}
            \begin{itemize}\item<2-> Gauge reading\end{itemize}
            \end{frame}\end{document}
            """#
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        let html = try await HTMLExporter.html(
            source: DocumentSource(data: Data(tex.utf8), format: .latex),
            settings: RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "")),
            title: "Slides")
        #expect(html.components(separatedBy: #"<section class="beamer-frame""#).count - 1 == 2)
        #expect(html.contains("@page { size:453.54"))
        #expect(html.contains("data-beamer-covered"))
        #expect(html.contains("North"))
        #expect(html.contains("South"))
    }

    @Test("LaTeX を書き出した HTML の本文にも、組版時と同じ形式・文字サイズ・章の指定が残る", .timeLimit(.minutes(1)))
    func latexBodyAttributes() async throws {
        let tex = #"\documentclass[11pt]{report}\begin{document}\chapter{One}Text.\end{document}"#
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-report" })
        let html = try await HTMLExporter.html(
            source: DocumentSource(data: Data(tex.utf8), format: .latex),
            settings: RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None")),
            title: "Report")
        let tag = try #require(html.range(of: #"<body\b[^>]*>"#, options: .regularExpression))
        let body = html[tag]
        #expect(body.contains(#"class="surimono format-latex""#))
        #expect(body.contains(#"data-latex-size="11""#))
        #expect(body.contains(#"data-latex-chapters="true""#))
        #expect(html.contains("@media screen { html { padding:"))
        #expect(!html.contains("max-width:52rem"))
    }

    @Test(
        "組み方を選んだHTMLも紙面を分け、校正の行番号は各紙面で一から振る", .timeLimit(.minutes(1)), arguments: [LaTeXComposition.twoColumn, .proof])
    func compositionPages(choice: LaTeXComposition) async throws {
        let tex = #"\documentclass{article}\begin{document}Alpha.\clearpage Bravo.\end{document}"#
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""))
        settings.latexComposition = choice
        let html = try await HTMLExporter.html(
            source: DocumentSource(data: Data(tex.utf8), format: .latex), settings: settings, title: "Example")
        #expect(html.components(separatedBy: #"class="latex-export-page""#).count - 1 == 2)
        #expect(html.components(separatedBy: "Alpha.").count == 2)
        #expect(html.components(separatedBy: "Bravo.").count == 2)
        #expect(html.components(separatedBy: #"data-no="1""#).count - 1 == (choice == .proof ? 2 : 0))
        #expect(!html.contains("<script"))
    }

    @Test("HTMLはローカル画像と図と数式を埋め込みスクリプトとパスを残さない", .timeLimit(.minutes(1)))
    func preparedDocument() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let bitmap = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try #require(bitmap.representation(using: .png, properties: [:])).write(
            to: folder.appendingPathComponent("local.png"))
        let markdown = "# Example\n\n![Image](local.png)\n\n$x^2$\n\n```mermaid\ngraph TD\nA --> B\n```"
        let source = DocumentSource(
            data: Data(markdown.utf8), fileURL: folder.appendingPathComponent("source.md"), format: .markdown)
        let html = try await HTMLExporter.html(
            source: source,
            settings: RenderSettings(
                layout: .a4Single,
                theme: PrintTheme(
                    id: "test", name: "Test", css: "",
                    script: "document.querySelector('h1').setAttribute('data-deco', '★');"),
                preset: HTMLCleanupPreset(id: "none", name: "None")), title: "Example")
        #expect(!html.lowercased().contains("<script"))
        #expect(!html.contains("file://"))
        #expect(!html.contains(folder.path))
        #expect(html.contains("data:image"))
        #expect(html.contains("<svg"))
        #expect(html.contains("flowchart"))
        #expect(html.contains("data-deco=\"★\""))
        #expect(html.contains("@media screen"))
        #expect(html.contains("<title>Example</title>"))
        #expect(html.contains("charset=\"utf-8\""))
    }

}
