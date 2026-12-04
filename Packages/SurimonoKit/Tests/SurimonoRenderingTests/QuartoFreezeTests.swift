import AppKit
import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

struct QuartoFreezeTests {
    private let manuscript = """
        ---
        title: Preserved manuscript title
        ---
        # Original chapter

        ```{python}
        print("RAW_SOURCE_MARKER")
        ```

        """ + "\n"

    @Test("読み込み済みのQuarto出力から、図・表・出力テキストだけを組版する", arguments: [false, true])
    func displaysFrozenFigureTableAndText(scoped: Bool) throws {
        try withProject { source, cache in
            try writeCache(cache)
            try writeFigure(cache)
            let file = try #require(source.fileURL)
            let access =
                scoped ? LocalResourceAccess(documentURL: file, folders: [file.deletingLastPathComponent()]) : nil
            let result = try #require(try DocumentRenderer.themedFragment(source, access: access))
            #expect(result.title == "Preserved manuscript title")
            #expect(result.body.contains("FROZEN_OUTPUT_MARKER"))
            #expect(result.body.contains("<table>"))
            #expect(result.body.contains("42"))
            #expect(result.body.contains("data:image/png;base64,"))
            #expect(!result.body.contains("Results are unavailable"))
            #expect(!result.body.contains("raw-manuscript_files/figure-html"))
            #expect(!result.body.contains("excluded-companion.txt"))
            #expect(!result.body.contains("https://example.invalid"))
            #expect(!result.body.contains("<script"))
            #expect(!result.body.contains("{width="))
            #expect(result.body.contains("width:96px"))
            #expect(result.body.contains("<figcaption>Cached plot</figcaption>"))
            #expect(result.body.contains("VISIBLE_CELL_SOURCE"))
            #expect(!result.body.contains("HIDDEN_CELL_SOURCE"))
            #expect(!result.body.contains("Cached title must not override source"))
            #expect(result.body.contains(#"<td align="right">42</td>"#))
            #expect(result.body.contains(#"<table class="dataframe">"#))
            #expect(result.body.contains("FROZEN_DATAFRAME_MARKER"))
            #expect(!result.body.contains("temporary-jupyter-style"))
        }
    }

    @Test("キャッシュだけ読める時は、許可で回復できる図を保存済み結果に記録する")
    func distinguishesDeniedFigureFromMissing() throws {
        try withProject { source, cache in
            try writeCache(cache)
            try writeFigure(cache)
            let file = try #require(source.fileURL)
            let access = LocalResourceAccess(documentURL: file, folders: [cache.deletingLastPathComponent()])
            let result = try #require(try DocumentRenderer.themedFragment(source, access: access))
            #expect(result.body.contains("FROZEN_OUTPUT_MARKER"))
            let plot = cache.deletingLastPathComponent().deletingLastPathComponent().appending(
                path: "figure-html/plot.png")
            let denied = try #require(
                result.readingDiagnostics.compactMap { note -> URL? in
                    guard case .quartoFigureOmitted("plot.png", let denied) = note else { return nil }
                    return denied
                }.first)
            #expect(denied.resolvingSymlinksInPath().path == plot.resolvingSymlinksInPath().path)
            #expect(!result.body.contains("data:image/png;base64,"))
            let granted = LocalResourceAccess(documentURL: file, folders: [file.deletingLastPathComponent()])
            let recovered = try #require(try DocumentRenderer.themedFragment(source, access: granted))
            #expect(!recovered.readingIssues.contains("plot.png"))
            #expect(recovered.body.contains("data:image/png;base64,"))
        }
    }

    @Test("保存済み図のリンクが原稿の外なら、外の許可があっても読み込まず許可も案内しない")
    func escapedFigureHasNoGrantPath() throws {
        let (root, source, cache) = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        try writeCache(cache)
        try writeFigure(cache)
        let file = try #require(source.fileURL)
        let inside = cache.deletingLastPathComponent().deletingLastPathComponent().appending(
            path: "figure-html/plot.png")
        let outside = root.appending(path: "outside.png")
        try FileManager.default.moveItem(at: inside, to: outside)
        try FileManager.default.createSymbolicLink(at: inside, withDestinationURL: outside)
        for folders in [[root], [cache.deletingLastPathComponent()]] {
            let access = LocalResourceAccess(documentURL: file, folders: folders)
            let result = try #require(try DocumentRenderer.themedFragment(source, access: access))
            #expect(result.readingDiagnostics.contains(.quartoFigureOmitted("plot.png", denied: nil)))
            #expect(!result.body.contains("data:image/png;base64,"))
        }
    }

    @Test("保存済み結果でも組版の数式フォントと改ページの種類を保つ")
    func preservesMathFontsAndPageBreakControls() throws {
        try withProject { source, cache in
            try writeCache(cache)
            let result = try #require(try DocumentRenderer.themedFragment(source))
            #expect(result.body.contains("FROZEN_OUTPUT_MARKER"))
            #expect(result.body.contains(#"aria-label="x^2 + 2 = 1""#))
            #expect(result.body.contains("<text x="))
            #expect(result.body.contains(#"font-size="7""#))
            #expect(result.body.contains("KaTeX_"))
            #expect(result.body.contains("@font-face"))
            #expect(result.body.contains("data:font/otf;base64,"))
            #expect(result.body.contains(#"data-syntax="pagebreak""#))
        }
    }

    @Test("結果がない・古い・読めないときは、これまでどおり原稿を表示する", arguments: ["missing", "stale", "malformed", "widget"])
    func fallsBack(_ state: String) throws {
        try withProject { source, cache in
            if state == "stale" { try writeCache(cache, hash: "00000000000000000000000000000000") }
            if state == "malformed" { try Data("{".utf8).write(to: cache) }
            if state == "widget" { try writeCache(cache, preserve: ["widget-marker": "<div>Widget</div>"]) }
            let result = try #require(try DocumentRenderer.themedFragment(source))
            #expect(result.body.contains("RAW_SOURCE_MARKER"))
            #expect(!result.body.contains("FROZEN_OUTPUT_MARKER"))
        }
    }

    @Test("許可されていないフォルダや、リンク先が原稿のフォルダ外にある結果は読まない")
    func refusesUnavailableFolders() throws {
        try withProject { source, cache in
            try writeCache(cache)
            let documentURL = try #require(source.fileURL)
            let denied = LocalResourceAccess(documentURL: documentURL)
            #expect(
                try DocumentRenderer.themedFragment(source, access: denied)?.body.contains("RAW_SOURCE_MARKER") == true)
            let outside = documentURL.deletingLastPathComponent().deletingLastPathComponent().appending(
                path: "outside.json")
            try FileManager.default.moveItem(at: cache, to: outside)
            try FileManager.default.createSymbolicLink(at: cache, withDestinationURL: outside)
            #expect(try DocumentRenderer.themedFragment(source)?.body.contains("RAW_SOURCE_MARKER") == true)
        }
    }

    @Test("繰り返しの図も埋め込み容量に数え、画像属性は一つだけ出す")
    func budgetsEveryImageOccurrence() throws {
        try withProject { source, cache in
            try writeCache(cache)
            try writeFigure(cache)
            let freeze = try #require(
                QuartoFreeze.load(
                    document: source.fileURL, original: manuscript, access: nil, onDenied: { _ in }))
            let tag =
                #"<img alt="Plot" src="raw-manuscript_files/figure-html/plot.png" src="raw-manuscript_files/figure-html/plot.png">"#
            let once = try #require(freeze.staticMarkup(.init(body: tag), access: nil, onDenied: { _ in }))
            let single = try #require(once.body.range(of: #"src=""#))
            let encoded = once.body[single.upperBound...].prefix { $0 != "\"" }
            #expect(once.body.components(separatedBy: "data:image/png;").count == 2)
            let twice = try #require(
                freeze.staticMarkup(
                    .init(body: tag + tag), access: nil, onDenied: { _ in }, maximumEmbeddedBytes: encoded.utf8.count))
            #expect(twice.body.components(separatedBy: "data:image/png;").count == 2)
            #expect(twice.body.hasSuffix("Plot"))
            #expect(twice.readingIssues.contains("plot.png"))
        }
    }

    @Test("保存済みのSVG図ではローカル定義の複製とクリップを正しい位置に保つ")
    func keepsLocalSVGDefinitions() throws {
        try withProject { source, cache in
            try writeCache(cache)
            let document = try #require(source.fileURL)
            let folder = document.deletingLastPathComponent().appending(path: "_freeze/raw-manuscript/figure-html")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appending(path: "plot.svg")
            let drawing = """
                <svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="96" height="48">
                  <defs><path id="bar" d="M0 0h30v30H0z"/><path id="unused" d="M0 0h3v3H0z"/><clipPath id="frame"><rect width="60" height="48"/></clipPath><clipPath id="frame+/="><rect width="50" height="40"/></clipPath><linearGradient id="ink" gradientUnits="userSpaceOnUse"><stop offset="0%" stop-color="blue"/></linearGradient><symbol id="letter" overflow="visible"><path d="M0 0v-4h4z"/></symbol></defs>
                  <g clip-path="url('#frame')"><use xlink:href="#unused" x="45" y="7" href="#bar" fill="red"/></g>
                  <g style="clip-path:url(&quot;#frame+/=&quot;);fill:url(&quot;#ink&quot;)" transform="translate(2 8)"><use xlink:href="#letter"/></g>
                  <use href="other.svg#letter"/>
                  <path style="stroke:red;stroke-width:0;stroke-linecap:round;stroke-linejoin:round" d="M0 0h4"/>
                  <text style="font-size:8px;font-family:&quot;Helvetica Neue&quot;, sans-serif;text-anchor:middle;fill:green">Axis</text>
                  <path fill="url(https://example.invalid/ink)" stroke="url(data:evil)" clip-path="url(&quot;#frame')" d="M0 0h4"/>

                </svg>
                """
            try Data(drawing.utf8).write(to: file)
            let data = try String(contentsOf: cache, encoding: .utf8).replacingOccurrences(
                of: "plot.png", with: "plot.svg")
            try Data(data.utf8).write(to: cache)
            let fragment = try #require(try DocumentRenderer.themedFragment(source))
            let encoded = try #require(fragment.body.range(of: "data:image/svg+xml;base64,"))
            let payload = fragment.body[encoded.upperBound...].prefix { $0 != "\"" }
            let svg = String(decoding: try #require(Data(base64Encoded: String(payload))), as: UTF8.self)
            #expect(svg.contains("<defs>"))
            #expect(svg.contains("<clipPath"))
            #expect(svg.contains(#"clip-path="url(#frame)""#))
            #expect(svg.contains("<use"))
            #expect(svg.contains(##"href="#bar""##))
            #expect(!svg.contains(##"href="#unused""##))
            #expect(svg.contains(#"x="45""#))
            #expect(svg.contains(##"href="#letter""##))
            #expect(svg.contains(#"overflow="visible""#))
            #expect(svg.contains(#"transform="translate(2 8)""#))
            #expect(svg.contains(#"gradientUnits="userSpaceOnUse""#))
            #expect(svg.contains("<stop"))
            #expect(svg.contains(##"style="clip-path:url(#frame+/=);fill:url(#ink)""##))
            #expect(svg.contains(#"style="stroke:red;stroke-width:0;stroke-linecap:round;stroke-linejoin:round""#))
            #expect(
                svg.contains(
                    #"style="font-size:8px;font-family:&quot;Helvetica Neue&quot;, sans-serif;text-anchor:middle;fill:green""#
                ))
            #expect(!svg.contains("other.svg"))
            #expect(!svg.contains("example.invalid"))
            #expect(!svg.contains("data:evil"))
            #expect(!svg.contains("frame'"))

        }
    }

    @MainActor
    @Test(
        "キャッシュ付きのPDFには表・図・結果が出て、キャッシュなしは従来のコードだけになる",
        .timeLimit(.minutes(1)))
    func printsFrozenOutput() async throws {
        _ = NSApplication.shared
        let (root, source, cache) = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        try writeCache(cache)
        try writeFigure(cache)
        let theme = try #require(try PrintThemeLibrary.load().first { $0.id == "standard" })
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None"))
        func text(_ result: RenderResult) -> String {
            let pdf = result.logicalDocument
            return (0..<pdf.pageCount).compactMap { pdf.page(at: $0)?.string }.joined()
        }
        let renderer = DocumentRenderer()
        let frozen = try await renderer.render(source, settings: settings)
        #expect(text(frozen).contains("FROZEN_OUTPUT_MARKER"))
        #expect(text(frozen).contains("Apples"))
        #expect(frozen.diagrams.contains { $0.kind == .table })
        let plot = try #require(frozen.diagrams.first { $0.kind == .image })
        let png = try await PageImageExporter.graphicPNG(in: frozen.logicalDocument, pieces: [plot])
        let bitmap = try #require(NSBitmapImageRep(data: png))
        let center = try #require(
            bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.deviceRGB))
        #expect(center.redComponent > 0.7 && center.greenComponent < 0.3 && center.blueComponent < 0.3)
        #expect(frozen.logicalDocument.pageCount == 2)
        var disregardsAuthoredBreak = settings
        disregardsAuthoredBreak.finish.breaks.ignoredSyntaxes.insert(.pagebreak)
        let joined = try await renderer.render(source, settings: disregardsAuthoredBreak)
        #expect(joined.logicalDocument.pageCount == 1)
        #expect(text(joined).contains("FROZEN_OUTPUT_MARKER"))
        let plotFile = cache.deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "figure-html/plot.png")
        try FileManager.default.removeItem(at: plotFile)
        renderer.clearCache()
        let missingFigure = try await renderer.render(source, settings: settings)
        #expect(text(missingFigure).contains("FROZEN_OUTPUT_MARKER"))
        let issue = try #require(missingFigure.issues.first { $0.kind == .image && $0.detail == "plot.png" })
        #expect(issue.readingWarning == .quartoSavedFigure)
        #expect(issue.imageFailure == .other)
        #expect(!issue.asksForFolder)
        #expect(issue.inBinder(prefix: "binder-", pageOffset: 2).readingWarning == .quartoSavedFigure)

        try FileManager.default.removeItem(at: cache)
        // Same reload path as updated companion figures in the app.
        renderer.clearCache()
        let missing = try await renderer.render(source, settings: settings)
        #expect(text(missing).contains("RAW_SOURCE_MARKER"))
        #expect(!text(missing).contains("FROZEN_OUTPUT_MARKER"))
        #expect(!missing.diagrams.contains { $0.kind == .table || $0.kind == .image })
    }

    private func withProject(_ run: (DocumentSource, URL) throws -> Void) throws {
        let (root, source, cache) = try makeProject()
        defer { try? FileManager.default.removeItem(at: root) }
        try run(source, cache)
    }

    private func makeProject() throws -> (URL, DocumentSource, URL) {
        let root = FileManager.default.temporaryDirectory.appending(path: "quarto-freeze-\(UUID())")
        let project = root.appending(path: "project")
        let source = project.appending(path: "raw-manuscript.qmd")
        let cache = project.appending(path: "_freeze/raw-manuscript/execute-results/html.json")
        try FileManager.default.createDirectory(
            at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bytes = Data(manuscript.utf8)
        try bytes.write(to: source)
        return (root, DocumentSource(data: bytes, fileURL: source, format: .quarto), cache)
    }

    private func writeFigure(_ cache: URL) throws {
        let figure = cache.deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "figure-html/plot.png")
        try FileManager.default.createDirectory(
            at: figure.deletingLastPathComponent(), withIntermediateDirectories: true)
        let png = try #require(
            Data(
                base64Encoded:
                    "iVBORw0KGgoAAAANSUhEUgAAAGAAAAAwCAIAAABhdOiYAAAAlUlEQVR4nO3OMREAIAwAsWrAv1fqgPUzcBcBmXvme+gHuH6A6we4foDrB7h+gOsHuH6A6we4foDrB7h+gOsHuH6A6we4foDrB7h+gOsHuH6A6we4foDrB7h+gOsHuH6A6we4foDrB7h+gOsHuH6A6we4foDrB7h+gOsHuH6A6we4foDrB7h+gOsHuH6A6we4foDrB7gFUB0zHp2dMBYAAAAASUVORK5CYII="
            ))
        try png.write(to: figure)
    }

    private func writeCache(
        _ cache: URL, hash: String = "d4e8b63d777c4ac6e9e685cf0edfdff4", preserve: [String: String] = [:]
    ) throws {
        let markdown = """
            ---
            title: Cached title must not override source
            ---
            # Original chapter

            $x^2 + 2 = 1$

            <!-- pagebreak -->

            ::: {.cell}
            ``` {.python .cell-code}
            VISIBLE_CELL_SOURCE
            ```

            ```{.r .cell-code .hidden}
            HIDDEN_CELL_SOURCE
            ```

            ::: {.cell-output .cell-output-stdout}
            ```
            FROZEN_OUTPUT_MARKER
            ```
            :::

            ::: {.cell-output .cell-output-display}
            | Count | Value |
            | --- | ---: |
            | Apples | 42 |

            ```{=html}
            <style scoped>.temporary-jupyter-style { color: red; }</style>
            <table class="dataframe"><tbody><tr><td>FROZEN_DATAFRAME_MARKER</td></tr></tbody></table>
            ```

            ![Cached plot](raw-manuscript_files/figure-html/plot.png){width=96}

            <script type="text/javascript">void 0;</script>

            ![External picture](https://example.invalid/remote.png)
            :::
            :::
            """
        let record: [String: Any] = [
            "hash": hash,
            "result": ["markdown": markdown, "supporting": ["excluded-companion.txt"], "preserve": preserve],
        ]
        try JSONSerialization.data(withJSONObject: record).write(to: cache)
    }
}
