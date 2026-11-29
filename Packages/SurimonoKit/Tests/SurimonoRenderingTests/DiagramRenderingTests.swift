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
    @Test("幅に収めるために半分より小さく縮めた図は印刷前の確認に出し、収まる図と、縦に続ける図は出さない", .timeLimit(.minutes(1)))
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
        let wide = try await issues("digraph { rankdir=LR; \(chain) }")
        #expect(wide.map(\.kind) == [.shrunkDiagram])
        #expect((Int(wide.first?.detail ?? "") ?? 100) < 50)
        #expect(try await issues("digraph { a -> b }").isEmpty)
        // A tall diagram continues over pages at its full size (diagram-pages.js).
        #expect(try await issues("digraph { \(chain) }").isEmpty)
    }
}

extension DiagramRenderingTests {
    @Test("縮めた図の場所の鍵は、縮めていない図も原稿の順に数えて決める", .timeLimit(.minutes(1)))
    func shrunkDiagramKeyCountsEveryDiagram() async throws {
        _ = NSApplication.shared
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "standard" })
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None"))
        let chain = (0..<60).map { "n\($0) -> n\($0 + 1);" }.joined(separator: " ")
        // The same labels twice: drawn small by its own size the first diagram fits the column, the second does not.
        let small = "digraph { rankdir=LR; size=\"4,4\"; \(chain) }"
        let source = "```dot\n\(small)\n```\n\n```dot\ndigraph { rankdir=LR; \(chain) }\n```\n"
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
                // Measured in the column the print lays out: A4 less 15 mm margins, at WebKit's 1.25 px per point.
                document.documentElement.style.width = ((595 - 2 * 15 * 72 / 25.4) * 1.25) + 'px';
                return JSON.stringify([block.dataset.diagramScale ?? '', svg.clientWidth / svg.width.baseVal.value]);
                """, rendersDiagrams: true)
        let json = try #require(result.preparationResult)
        let values = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [Any])
        let drawn = try #require(values.last as? Double)
        #expect(drawn < 0.5)
        #expect(values.first as? String == String(Int((drawn * 100).rounded())), "\(values)")
    }
}

extension DiagramRenderingTests {
    @Test("力学モデルで配置した図（neato・fdp・sfdp）の辺は、両端でない節点の箱を通らない", .timeLimit(.minutes(1)))
    func forceDirectedEdgesAvoidNodes() async throws {
        _ = NSApplication.shared
        let names = ["受付", "仮置き", "一覧の照合", "封の確認", "湿度の記録", "別棚", "番号の付与", "閲覧", "返却", "不足の確認", "保管", "引継ぎ"]
        let nodes = names.enumerated().map {
            "n\($0.offset) [label=\"\(String(format: "%02d", $0.offset + 1)) \($0.element)\"];"
        }
        let chain = (0..<11).map { "n\($0) -> n\($0 + 1);" }
        var crossings: [String] = []
        for layout in ["neato", "fdp", "sfdp"] {
            let dot = """
                digraph { graph [layout=\(layout), overlap=false, start=42]; node [shape=box, style="rounded,filled"];
                \((nodes + chain).joined(separator: " ")) n2 -> n8; n5 -> n10; n11 -> n0; }
                """
            let html = HTMLDocumentBuilder.build(
                fragment: MarkdownConverter.convert("```dot\n\(dot)\n```\n"), format: .markdown,
                theme: PrintTheme(id: "test", name: "Test", css: "body { font-family: 'Hiragino Sans', sans-serif; }"))
            let result = try await WebPaginator().paginateWithResult(
                .html(html, baseURL: nil), pageSize: CGSize(width: 595, height: 842),
                margins: .uniform(millimeters: 15), allowsJavaScript: false,
                preparationScript: """
                    const svg = document.querySelector('.graphviz-block > svg');
                    const boxes = new Map(Array.from(svg.querySelectorAll('g.node'), node =>
                      [node.querySelector('title').textContent, node.querySelector('path,polygon').getBBox()]));
                    const crossed = [];
                    for (const edge of svg.querySelectorAll('g.edge')) {
                      const [tail, head] = edge.querySelector('title').textContent.split('->');
                      const path = edge.querySelector('path');
                      const length = path.getTotalLength();
                      for (const [name, box] of boxes) {
                        if (name === tail || name === head) continue;
                        for (let at = 0; at <= length; at += 2) {
                          const point = path.getPointAtLength(at);
                          if (point.x > box.x + 2 && point.x < box.x + box.width - 2 &&
                              point.y > box.y + 2 && point.y < box.y + box.height - 2) {
                            crossed.push(tail + '->' + head + ' over ' + name);
                            break;
                          }
                        }
                      }
                    }
                    return JSON.stringify(crossed);
                    """, rendersDiagrams: true)
            let found = try JSONDecoder().decode([String].self, from: Data(try #require(result.preparationResult).utf8))
            crossings += found.map { "\(layout): \($0)" }
        }
        #expect(crossings.isEmpty, "\(crossings)")
    }
}

extension DiagramRenderingTests {
    @Test("dot の辺の日本語のラベルは、自分の辺の線に触れない", .timeLimit(.minutes(1)))
    func dotEdgeLabelsClearTheirEdges() async throws {
        _ = NSApplication.shared
        let dot = """
            digraph { node [shape=box]; choice [shape=diamond, label="公開してよいか"];
            choice -> a [label="はい"]; choice -> b [label="はい"]; choice -> c [label="いいえ"]; }
            """
        let html = HTMLDocumentBuilder.build(
            fragment: MarkdownConverter.convert("```dot\n\(dot)\n```\n"), format: .markdown,
            theme: PrintTheme(id: "test", name: "Test", css: "body { font-family: 'Hiragino Sans', sans-serif; }"))
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: CGSize(width: 595, height: 842),
            margins: .uniform(millimeters: 15), allowsJavaScript: false,
            preparationScript: """
                const touched = [];
                for (const edge of document.querySelectorAll('.graphviz-block > svg g.edge')) {
                  const label = edge.querySelector('text');
                  const path = edge.querySelector('path');
                  const box = label.getBBox();
                  for (let at = 0; at <= path.getTotalLength(); at += 0.5) {
                    const point = path.getPointAtLength(at);
                    if (point.x >= box.x - 1 && point.x <= box.x + box.width + 1 &&
                        point.y >= box.y && point.y <= box.y + box.height) {
                      touched.push(label.textContent);
                      break;
                    }
                  }
                }
                return JSON.stringify(touched);
                """, rendersDiagrams: true)
        let touched = try JSONDecoder().decode([String].self, from: Data(try #require(result.preparationResult).utf8))
        #expect(touched.isEmpty, "\(touched)")
    }
}

extension DiagramRenderingTests {
    @Test("辺のラベルを動かしても、図の描画範囲の外へ出さない", .timeLimit(.minutes(1)))
    func fittingEdgeLabelStays() async throws {
        _ = NSApplication.shared
        let html = HTMLDocumentBuilder.build(
            fragment: MarkdownConverter.convert("```dot\ndigraph { graph [pad=0]; a -> b [label=Right]; }\n```\n"),
            format: .markdown, theme: PrintTheme(id: "test", name: "Test", css: ""))
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: CGSize(width: 595, height: 842),
            margins: .uniform(millimeters: 15), allowsJavaScript: false,
            preparationScript: """
                const svg = document.querySelector('.graphviz-block > svg');
                const label = svg.querySelector('g.edge text');
                return JSON.stringify([label.getBoundingClientRect().right, svg.getBoundingClientRect().right]);
                """, rendersDiagrams: true)
        let values = try JSONDecoder().decode([Double].self, from: Data(try #require(result.preparationResult).utf8))
        #expect(values[0] <= values[1] + 0.01, "\(values)")
    }
}

extension DiagramRenderingTests {
    @Test("辺のラベルの補正は採取する点の数に上限があり、使い切ったら残りのラベルは元の位置のまま", .timeLimit(.minutes(1)))
    func edgeLabelSamplingIsBounded() async throws {
        _ = NSApplication.shared
        let budget = DiagramScript.edgeLabelSampleBudget
        defer { DiagramScript.edgeLabelSampleBudget = budget }
        DiagramScript.edgeLabelSampleBudget = 0
        let dot = """
            digraph { node [shape=box]; choice [shape=diamond, label="公開してよいか"];
            choice -> a [label="はい"]; choice -> b [label="はい"]; choice -> c [label="いいえ"]; }
            """
        let html = HTMLDocumentBuilder.build(
            fragment: MarkdownConverter.convert("```dot\n\(dot)\n```\n"), format: .markdown,
            theme: PrintTheme(id: "test", name: "Test", css: "body { font-family: 'Hiragino Sans', sans-serif; }"))
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: CGSize(width: 595, height: 842),
            margins: .uniform(millimeters: 15), allowsJavaScript: false,
            preparationScript: """
                return JSON.stringify(Array.from(document.querySelectorAll('.graphviz-block > svg g.edge'), edge => {
                  const label = edge.querySelector('text'), path = edge.querySelector('path');
                  const box = label.getBBox();
                  for (let at = 0; at <= path.getTotalLength(); at += 0.5) {
                    const point = path.getPointAtLength(at);
                    if (point.x >= box.x - 1 && point.x <= box.x + box.width + 1 &&
                        point.y >= box.y && point.y <= box.y + box.height) return true;
                  }
                  return false;
                }));
                """, rendersDiagrams: true)
        let touching = try JSONDecoder().decode([Bool].self, from: Data(try #require(result.preparationResult).utf8))
        // Without a single sample to go on, every label keeps the place Graphviz gave it, against its edge.
        #expect(touching == [true, true, true], "\(touching)")
    }
}
