import AppKit
import PDFKit
import SurimonoCore
import Testing

@testable import SurimonoRendering

/// Diagrams taller than a page: reduced to it when that costs little, otherwise continued in strips cut between labels.
@MainActor
@Suite(.serialized)
struct DiagramPagesTests {
    private static let pageSize = CGSize(width: 595, height: 842)

    /// Each strip: its printed height, the scale of the drawing, and how many labels or nodes its edges cross,
    /// measured on every strip in the view box units the strips share.
    private static let inspection = """
        const blocks = Array.from(document.querySelectorAll('.mermaid-block,.graphviz-block'));
        return JSON.stringify(blocks.map(block => {
          const strips = Array.from(block.querySelectorAll(':scope > svg'));
          const first = strips[0];
          const spans = [];
          for (const strip of strips) {
            const box = strip.viewBox.baseVal;
            const frame = strip.getBoundingClientRect();
            const unit = box.height / frame.height;
            for (const element of strip.querySelectorAll('text,g.node')) {
              const rect = element.getBoundingClientRect();
              if (rect.height > 0) spans.push([box.y + (rect.top - frame.top) * unit, box.y + (rect.bottom - frame.top) * unit]);
            }
          }
          const cuts = strips.slice(1).map(strip => strip.viewBox.baseVal.y);
          const box = first.viewBox.baseVal;
          return {
            strips: strips.length,
            heights: strips.map(strip => strip.getBoundingClientRect().height),
            scale: first.getBoundingClientRect().width / (first.width.baseVal.unitType ===
              SVGLength.SVG_LENGTHTYPE_PERCENTAGE ? box.width : first.width.baseVal.value),
            crossed: cuts.filter(cut => spans.some(([a, b]) => cut > a + 0.5 && cut < b - 0.5)).length,
            sized: strips.filter(strip => strip.style.width).length,
            elements: (first.surimonoWhole ?? first).getElementsByTagName('*').length,
          };
        }));
        """

    private struct Report: Decodable {
        let strips: Int
        let heights: [Double]
        let scale: Double
        let crossed: Int
        let sized: Int
        let elements: Int
    }

    private func print(_ markdown: String, collects: Bool = false, keepsHeadings: Bool = false) async throws
        -> (document: PDFDocument, reports: [Report])
    {
        _ = NSApplication.shared
        let html = HTMLDocumentBuilder.build(
            fragment: MarkdownConverter.convert(markdown), format: .markdown,
            theme: PrintTheme(id: "test", name: "Test", css: "body { font-family: 'Hiragino Sans', sans-serif; }"))
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: Self.pageSize, margins: .uniform(millimeters: 15),
            allowsJavaScript: false, preparationScript: Self.inspection, rendersMermaid: true, rendersDiagrams: true,
            collectsDiagrams: collects, keepsHeadingsWithText: keepsHeadings)
        let reports = try JSONDecoder().decode(
            [Report].self, from: Data(try #require(result.preparationResult).utf8))
        return (result.document, reports)
    }

    /// The printed body of an A4 page with 15 mm margins, in CSS px.
    private var bodyHeight: Double { (842 - 2 * 15 * 72 / 25.4) * 1.25 }

    @Test("ページの何倍も背の高い Graphviz の図は、原寸のまま、文字と節点を横切らない所で切って次のページへ続ける", .timeLimit(.minutes(1)))
    func tallGraphvizContinues() async throws {
        let chain = (0..<40).map { "n\($0) [label=\"手順 \($0)\\n確認\"]; n\($0) -> n\($0 + 1);" }.joined(separator: " ")
        let (document, reports) = try await print("```dot\ndigraph { \(chain) }\n```\n")
        let report = try #require(reports.first)
        #expect(report.strips >= 3, "\(report)")
        #expect(abs(report.scale - 1) < 0.01, "\(report)")
        #expect(report.heights.allSatisfy { $0 <= bodyHeight }, "\(report)")
        #expect(report.crossed == 0, "\(report)")
        #expect(document.pageCount >= report.strips)
    }

    @Test("分けて続けた図のラベルは、読むための PDF から一度ずつだけ取り出せる", .timeLimit(.minutes(1)))
    func stripsPrintEachLabelOnce() async throws {
        let chain = (0..<40).map { "n\($0) [label=\"Step\(String(format: "%02d", $0))X\"]; n\($0) -> n\($0 + 1);" }
            .joined(separator: " ")
        let (document, reports) = try await print("```dot\ndigraph { \(chain) }\n```\n")
        #expect((reports.first?.strips ?? 0) >= 3)
        let text = try #require(document.string)
        let repeated = (0..<40).map { "Step\(String(format: "%02d", $0))X" }
            .filter { text.components(separatedBy: $0).count - 1 != 1 }
        #expect(repeated.isEmpty, "一度ずつでないラベル: \(repeated)")
    }

    @Test("文字や節点を横切らずに切れない背の高い図は、分けずに1ページに縮める", .timeLimit(.minutes(1)))
    func uncuttableDiagramFitsOnePage() async throws {
        let lines = (0..<120).map { "line \($0)" }.joined(separator: "\\n")
        let (_, reports) = try await print("```dot\ndigraph { n [shape=box, label=\"\(lines)\"]; }\n```\n")
        let report = try #require(reports.first)
        #expect(report.strips == 1, "\(report)")
        #expect(report.heights.allSatisfy { $0 <= bodyHeight }, "\(report)")
    }

    /// For each strip cut, the clusters whose title lies above it while the first node under the title lies below.
    private static let orphanedClusterTitles = """
        const strips = Array.from(document.querySelectorAll('.graphviz-block > svg'));
        const whole = strips[0].surimonoWhole ?? strips[0];
        document.body.append(whole);
        const frame = whole.getBoundingClientRect(), box = whole.viewBox.baseVal, unit = box.height / frame.height;
        const y = r => box.y + (r - frame.top) * unit;
        const nodes = Array.from(whole.querySelectorAll('g.node'), n => n.getBoundingClientRect());
        const cuts = strips.slice(1).map(s => s.viewBox.baseVal.y);
        let orphaned = 0;
        for (const cluster of whole.querySelectorAll('g.cluster')) {
          const title = cluster.querySelector('text')?.getBoundingClientRect();
          const edge = cluster.querySelector('polygon,path')?.getBoundingClientRect();
          if (!title || !edge) continue;
          const below = nodes.filter(n => n.left >= edge.left && n.right <= edge.right && n.top >= title.bottom
            && n.bottom <= edge.bottom).sort((a, b) => a.top - b.top)[0];
          if (!below) continue;
          if (cuts.some(cut => cut > y(title.bottom) && cut < y(below.bottom))) orphaned++;
        }
        whole.remove();
        return JSON.stringify({strips: strips.length, orphaned});
        """

    @Test(
        "分けた図の切れ目にクラスタの題だけを残さず、題の下の最初の節点と同じ帯に置く", .timeLimit(.minutes(1)),
        arguments: 3...8)
    func clusterTitleStaysWithItsFirstNode(_ length: Int) async throws {
        // Clusters of different lengths, so that some cut falls right under a title whatever the line heights.
        let clusters = (0..<16).map { c in
            "subgraph cluster_\(c) { label=\"Group \(c)\"; "
                + (0..<(length + c % 3)).map { "c\(c)n\($0)" }.joined(separator: " -> ") + " }"
        }.joined(separator: " ")
        let chain = (0..<15).map { "c\($0)n\(length + $0 % 3 - 1) -> c\($0 + 1)n0;" }.joined(separator: " ")
        _ = NSApplication.shared
        let html = HTMLDocumentBuilder.build(
            fragment: MarkdownConverter.convert("```dot\ndigraph { \(clusters) \(chain) }\n```\n"), format: .markdown,
            theme: PrintTheme(id: "test", name: "Test", css: ""))
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: Self.pageSize, margins: .uniform(millimeters: 15),
            allowsJavaScript: false, preparationScript: Self.orphanedClusterTitles, rendersMermaid: true,
            rendersDiagrams: true)
        struct Found: Decodable { let strips: Int, orphaned: Int }
        let found = try JSONDecoder().decode(Found.self, from: Data(try #require(result.preparationResult).utf8))
        #expect(found.strips > 1, "\(found)")
        #expect(found.orphaned == 0, "\(found)")
    }

    @Test("見出しと短い導入文のすぐ後の図は、それらと同じページに収まる大きさまで縮める", .timeLimit(.minutes(1)))
    func diagramAfterHeadingSharesItsPage() async throws {
        let lines = (0..<120).map { "line \($0)" }.joined(separator: "\\n")
        let (document, reports) = try await print(
            "## LEADHEADING\n\nLEADINTRO one short line.\n\n```dot\ndigraph { n [shape=box, label=\"\(lines)\"]; }\n```\n",
            keepsHeadings: true)
        let report = try #require(reports.first)
        #expect(report.strips == 1, "\(report)")
        let pages = (0..<document.pageCount).map { document.page(at: $0)?.string ?? "" }
        #expect(pages.count == 1, "\(pages.count) ページ \(report)")
        #expect(
            pages.first.map { $0.contains("LEADHEADING") && $0.contains("line 0") && $0.contains("line 119") } == true)
    }

    @Test("見出しを本文と離さない補正を使わない印刷では、見出しの分まで図を縮めない", .timeLimit(.minutes(1)))
    func diagramAfterHeadingKeepsThePageWithoutTheCorrection() async throws {
        let lines = (0..<120).map { "line \($0)" }.joined(separator: "\\n")
        let markdown =
            "## LEADHEADING\n\nLEADINTRO one short line.\n\n```dot\ndigraph { n [shape=box, label=\"\(lines)\"]; }\n```\n"
        let plain = try #require(try await print(markdown).reports.first)
        let kept = try #require(try await print(markdown, keepsHeadings: true).reports.first)
        #expect(plain.strips == 1 && kept.strips == 1)
        // Without the correction the diagram takes the whole page, as before the heading was counted.
        #expect(plain.heights[0] > bodyHeight - 20, "\(plain)")
        #expect(kept.heights[0] < plain.heights[0] - 20, "\(kept) \(plain)")
    }

    @Test("分ける帯が多すぎる巨大な図は、分けずに1ページに縮める", .timeLimit(.minutes(1)))
    func hugeDiagramFitsOnePage() async throws {
        let chain = (0..<600).map { "n\($0) -> n\($0 + 1);" }.joined(separator: " ")
        let (_, reports) = try await print("```dot\ndigraph { \(chain) }\n```\n")
        let report = try #require(reports.first)
        #expect(report.strips == 1, "\(report)")
        #expect(report.heights.allSatisfy { $0 <= bodyHeight }, "\(report)")
    }

    @Test("原稿に生で書いた SVG は、図の枠の中でも分けず、大きさを変えず、保存の対象にしない", .timeLimit(.minutes(1)))
    func rawSVGIsLeftAlone() async throws {
        let svg = """
            <div class="graphviz-block"><svg xmlns="http://www.w3.org/2000/svg" width="200" height="4000" \
            viewBox="0 0 200 4000"><text x="10" y="20">Raw</text><text x="10" y="3000">Below</text></svg></div>
            """
        let (_, reports) = try await print(svg + "\n\n```dot\ndigraph { a -> b }\n```\n", collects: true)
        let report = try #require(reports.first)
        #expect(report.strips == 1, "\(report)")
        #expect(report.sized == 0, "\(report)")
        let anchors = try await DiagramPagesTests.anchoredDiagrams(svg + "\n\n```dot\ndigraph { a -> b }\n```\n")
        #expect(anchors == 1, "保存の対象: \(anchors)")
    }

    /// How many diagrams the paper index lists for right-click saving.
    private static func anchoredDiagrams(_ markdown: String) async throws -> Int {
        _ = NSApplication.shared
        let html = HTMLDocumentBuilder.build(
            fragment: MarkdownConverter.convert(markdown), format: .markdown,
            theme: PrintTheme(id: "test", name: "Test", css: ""))
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: pageSize, margins: .uniform(millimeters: 15),
            allowsJavaScript: false,
            preparationScript: DiagramGeometry.anchors(printWidth: 595 * 1.25, token: "t"),
            rendersMermaid: true, rendersDiagrams: true, collectsDiagrams: true)
        let sources = try JSONSerialization.jsonObject(with: Data(try #require(result.preparationResult).utf8))
        return (sources as? [Any])?.count ?? -1
    }

    @Test("分けて続けた図は、保存の索引に図の全体を一度だけ載せる", .timeLimit(.minutes(1)))
    func stripsIndexOneDiagram() async throws {
        let chain = (0..<40).map { "n\($0) -> n\($0 + 1);" }.joined(separator: " ")
        #expect(try await Self.anchoredDiagrams("```dot\ndigraph { \(chain) }\n```\n") == 1)
    }

    @Test("ページの何倍も背の高い Mermaid の流れ図も、文字を横切らない所で切って次のページへ続ける", .timeLimit(.minutes(1)))
    func tallMermaidContinues() async throws {
        let steps = (0..<30).map { "  S\($0)[\"\($0) 箱を確かめる\"] --> S\($0 + 1)" }.joined(separator: "\n")
        let (_, reports) = try await print("```mermaid\nflowchart TD\n\(steps)\n```\n")
        let report = try #require(reports.first)
        #expect(report.strips >= 2, "\(report)")
        #expect(report.heights.allSatisfy { $0 <= bodyHeight }, "\(report)")
        #expect(report.crossed == 0, "\(report)")
    }

    @Test("ページより少しだけ背の高い Mermaid の図は、1ページに縮めて分けない", .timeLimit(.minutes(1)))
    func slightlyTallMermaidFitsOnePage() async throws {
        let steps = (0..<13).map { "  S\($0)[\"\($0) 箱を確かめる\"] --> S\($0 + 1)" }.joined(separator: "\n")
        let (_, reports) = try await print("```mermaid\nflowchart TD\n\(steps)\n```\n")
        let report = try #require(reports.first)
        #expect(report.strips == 1, "\(report)")
        #expect(report.heights.allSatisfy { $0 <= bodyHeight }, "\(report)")
        #expect(report.scale < 1 && report.scale >= 0.7, "\(report)")
    }

    @Test("ページより高くない横長の図は、印刷の本文幅いっぱいまで使える", .timeLimit(.minutes(1)))
    func wideDiagramUsesPrintedColumn() async throws {
        let chain = (0..<30).map { "n\($0) -> n\($0 + 1);" }.joined(separator: " ")
        let (document, _) = try await print("```dot\ndigraph { rankdir=LR; \(chain) }\n```\n")
        let page = try #require(document.page(at: 0))
        let ink = try RenderingFixtures.inkColumns(page)
        // The printed column of an A4 page with 15 mm margins is about 510 pt; the old fixed width stopped near 408.
        #expect(Double(ink.upperBound - ink.lowerBound) > 470, "\(ink)")
    }

    /// Nodes about two thirds of a page tall: each cut lands in one and moves up to its top, so a strip holds one
    /// node and the diagram takes more strips than its height alone suggests.
    private static let spaced =
        "```dot\ndigraph { ranksep=0.3; node [shape=box, height=6]; "
        + (0..<10).map { "n\($0) -> n\($0 + 1);" }.joined(separator: " ") + " }\n```\n"

    @Test("分けるかどうかは、切れ目を決めたあとの実際の帯の数で複製の量を数えて決める", .timeLimit(.minutes(1)))
    func copyBudgetCountsActualStrips() async throws {
        let free = try #require(try await print(Self.spaced).reports.first)
        // 10 nodes of 6 + 0.3 in make 63 in, under 7 pages; one node a strip makes 10.
        #expect(free.strips >= 10, "\(free)")
        let budget = DiagramScript.copyBudget
        defer { DiagramScript.copyBudget = budget }
        // One element short of the strips and the saved copy actually made.
        DiagramScript.copyBudget = free.elements * free.strips - 1
        let report = try #require(try await print(Self.spaced).reports.first)
        #expect(report.strips == 1, "\(report)")
        #expect(report.heights.allSatisfy { $0 <= bodyHeight }, "\(report)")
    }

    @Test("複製の量の上限は、文書の図すべてで分け合う", .timeLimit(.minutes(1)))
    func copyBudgetIsShared() async throws {
        let free = try #require(try await print(Self.spaced).reports.first)
        let budget = DiagramScript.copyBudget
        defer { DiagramScript.copyBudget = budget }
        // Room for one diagram's strips, not two.
        DiagramScript.copyBudget = free.elements * free.strips + free.elements / 2
        let reports = try await print(Self.spaced + "\n" + Self.spaced).reports
        #expect(reports.map(\.strips) == [free.strips, 1], "\(reports)")
    }
}
