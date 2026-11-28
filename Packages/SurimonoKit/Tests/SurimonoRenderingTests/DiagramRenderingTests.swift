import AppKit
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
@Suite(.serialized)
struct DiagramRenderingTests {
    @Test("テーマ形式の図を準備へ渡しHTMLではエンジンを要求しない")
    func preparationRouting() async throws {
        let settings = RenderSettings(
            layout: .a4Single, theme: PrintTheme(id: "test", name: "Test", css: ""),
            preset: HTMLCleanupPreset(id: "none", name: "None"))
        for (format, source, draws) in [
            (DocumentFormat.graphviz, "digraph { a -> b }", true),
            (.plantuml, "@startuml\nA -> B\n@enduml", true),
            (.markdown, "```dot\ndigraph {a->b}\n```", true),
            (.org, "#+begin_src puml\nA -> B\n#+end_src", true),
            (.latex, #"\begin{tikzpicture}\draw (0,0)--(1,1);\end{tikzpicture}"#, true),
            (.latex, #"\begin{tikzpicture}\matrix {A};\end{tikzpicture}"#, false),
            (.latex, "Ordinary prose.", false),
            (.plainText, "graphviz-block", false), (.markdown, "Ordinary prose.", false),
            (.html, "<div class=\"graphviz-block\">digraph {}</div>", false),
            (.markdown, "<span class=\"tikz-block\" data-scene=\"{}\"></span>", false),
        ] {
            let renderer = DocumentRenderer(paginate: { request in
                #expect(request.rendersDiagrams == draws)
                if format != .html { #expect(!request.allowsJavaScript) }
                return try RenderingFixtures.pdf()
            })
            _ = try await renderer.render(DocumentSource(data: Data(source.utf8), format: format), settings: settings)
        }
    }

    @Test("図とエラーを残して組版し図のない文書ではエンジンを読まない", .timeLimit(.minutes(1)))
    func diagrams() async throws {
        _ = NSApplication.shared
        let source = """
            ```dot
            digraph { a [label="受付 / Start"]; a -> b }
            ```
            ```plantuml
            @startuml
            Alice -> Bob : 印刷依頼
            @enduml
            ```
            ```dot
            digraph { broken ->
            ```
            ```plantuml
            @startuml
            this is ???
            @enduml
            ```
            """
        let html = HTMLDocumentBuilder.build(
            fragment: MarkdownConverter.convert(source), format: .markdown,
            theme: PrintTheme(id: "test", name: "Test", css: "body { font-family: serif; }"))
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: CGSize(width: 595, height: 842),
            margins: .uniform(millimeters: 15), allowsJavaScript: false,
            preparationScript: """
                return JSON.stringify({diagrams: document.querySelectorAll('.graphviz-block > svg,.plantuml-block > svg').length,
                  vectors: document.querySelectorAll('.graphviz-block path,.plantuml-block line,.plantuml-block path').length,
                  errors: document.querySelectorAll('.diagram-error > .diagram-source').length,
                  message: document.querySelector('.diagram-message')?.textContent});
                """, rendersDiagrams: true)
        let json = try #require(result.preparationResult)
        let values = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        #expect(values["diagrams"] as? Int == 2)
        #expect((values["vectors"] as? Int ?? 0) > 0)
        #expect(values["errors"] as? Int == 2)
        #expect((values["message"] as? String)?.contains("Graphviz:") == true)
        #expect(result.document.pageCount > 0)
        let columns = try RenderingFixtures.inkColumns(#require(result.document.page(at: 0)))
        #expect(columns.upperBound > columns.lowerBound)
        let plain = try await WebPaginator().paginateWithResult(
            .html("<p>本文</p>", baseURL: nil), pageSize: CGSize(width: 595, height: 842),
            margins: .uniform(millimeters: 15), allowsJavaScript: false,
            preparationScript: "return typeof globalThis.surimonoViz + ',' + typeof globalThis.surimonoPlantUML;",
            rendersDiagrams: true)
        #expect(plain.preparationResult == "undefined,undefined")
    }

    @Test("PlantUMLのexport宣言だけをロード時に捕捉し予期しない版は拒む")
    func moduleAdapter() {
        #expect(
            DiagramScript.plantUMLLoading("export{C as render,D as renderToString};\n")?.contains("return {render:")
                == true)
        #expect(DiagramScript.plantUMLLoading("export{C as render,D as renderToString};") != nil)
        #expect(DiagramScript.plantUMLLoading("export default unknown;") == nil)
    }

    @Test("同梱したエンジンは読み込める形をしている")
    func bundledModule() throws {
        #expect(DiagramScript.vizLoading(try #require(DiagramScript.viz)) != nil)
        #expect(DiagramScript.vizLoading("no lookup here") == nil)
        #expect(DiagramScript.plantUMLLoading(try #require(DiagramScript.plantuml)) != nil)
    }
}

extension DiagramRenderingTests {
    @Test("半分より小さく縮めた図は印刷前の確認に出し、収まる図は出さない", .timeLimit(.minutes(1)))
    func shrunkDiagram() async throws {
        _ = NSApplication.shared
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "standard" })
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None"))
        func issues(_ dot: String) async throws -> [PrintIssue] {
            try await DocumentRenderer().render(
                DocumentSource(data: Data(dot.utf8), format: .graphviz), settings: settings
            ).issues
        }
        let chain = (0..<60).map { "n\($0) -> n\($0 + 1);" }.joined(separator: " ")
        let tall = try await issues("digraph { \(chain) }")
        #expect(tall.map(\.kind) == [.shrunkDiagram])
        #expect((Int(tall.first?.detail ?? "") ?? 100) < 50)
        #expect(try await issues("digraph { a -> b }").isEmpty)
    }
}

extension DiagramRenderingTests {
    @Test("縮めた図の場所の鍵は、縮めていない図も原稿の順に数えて決める", .timeLimit(.minutes(1)))
    func shrunkDiagramKeyCountsEveryDiagram() async throws {
        _ = NSApplication.shared
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "standard" })
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None"))
        let chain = (0..<60).map { "n\($0) -> n\($0 + 1);" }.joined(separator: " ")
        // The same labels twice: drawn tiny the first diagram fits the page, drawn as usual the second does not.
        let small = "digraph { ranksep=0.02; node [fontsize=4, height=0.05, width=0.1, margin=0]; \(chain) }"
        let source = "```dot\n\(small)\n```\n\n```dot\ndigraph { \(chain) }\n```\n"
        let issues = try await DocumentRenderer().render(
            DocumentSource(data: Data(source.utf8), format: .markdown), settings: settings
        ).issues
        let shrunk = issues.filter { $0.kind == .shrunkDiagram }
        #expect(shrunk.count == 1)
        #expect(shrunk.first?.locationKey?.hasSuffix(",1]") == true, "\(String(describing: shrunk.first?.locationKey))")
    }
}

extension DiagramRenderingTests {
    @Test("縮めた割合は、図の枠の余白を除いた実際の図の幅で測る", .timeLimit(.minutes(1)))
    func shrinkMeasuredOnTheDrawing() async throws {
        _ = NSApplication.shared
        let chain = (0..<8).map { "n\($0) -> n\($0 + 1);" }.joined(separator: " ")
        let html = HTMLDocumentBuilder.build(
            fragment: MarkdownConverter.convert("```dot\ndigraph { rankdir=LR; \(chain) }\n```\n"), format: .markdown,
            theme: PrintTheme(id: "test", name: "Test", css: ".graphviz-block { padding-inline: 150px; }"))
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: CGSize(width: 595, height: 842),
            margins: .uniform(millimeters: 15), allowsJavaScript: false,
            preparationScript: """
                const block = document.querySelector('.graphviz-block');
                const svg = block.querySelector('svg');
                return JSON.stringify([block.dataset.diagramScale ?? '', svg.clientWidth / svg.width.baseVal.value]);
                """, rendersDiagrams: true)
        let json = try #require(result.preparationResult)
        let values = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [Any])
        let drawn = try #require(values.last as? Double)
        #expect(drawn < 0.5)
        #expect(values.first as? String == String(Int((drawn * 100).rounded())), "\(values)")
    }
}
