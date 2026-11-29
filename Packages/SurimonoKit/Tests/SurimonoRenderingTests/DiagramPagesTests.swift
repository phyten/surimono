import AppKit
import SurimonoCore
import Testing

@testable import SurimonoRendering

/// Diagrams taller than a page: reduced to it when that costs little, otherwise continued in strips cut between labels.
@MainActor
@Suite(.serialized)
struct DiagramPagesTests {
    private static let pageSize = CGSize(width: 595, height: 842)

    /// Each strip: the top and height of its view box, its printed height, and how many labels its edges cross.
    private static let inspection = """
        const blocks = Array.from(document.querySelectorAll('.mermaid-block,.graphviz-block'));
        return JSON.stringify(blocks.map(block => {
          const strips = Array.from(block.querySelectorAll(':scope > svg'));
          const first = strips[0];
          // Label positions in view box units, measured on a complete copy laid out at its natural size.
          const whole = first.cloneNode(true);
          const box = first.viewBox.baseVal;
          const top = strips.length > 1 ? Number(first.getAttribute('viewBox').split(' ')[1]) : box.y;
          const last = strips[strips.length - 1].viewBox.baseVal;
          whole.setAttribute('viewBox', `${box.x} ${top} ${box.width} ${last.y + last.height - top}`);
          whole.style.cssText = `position:absolute;visibility:hidden;width:${box.width}px;height:auto;max-width:none`;
          document.body.append(whole);
          const frame = whole.getBoundingClientRect();
          const unit = (last.y + last.height - top) / frame.height;
          const labels = Array.from(whole.querySelectorAll('text'), text => {
            const rect = text.getBoundingClientRect();
            return [top + (rect.top - frame.top) * unit, top + (rect.bottom - frame.top) * unit];
          });
          whole.remove();
          const cuts = strips.slice(1).map(strip => strip.viewBox.baseVal.y);
          return {
            strips: strips.length,
            heights: strips.map(strip => strip.getBoundingClientRect().height),
            scale: first.getBoundingClientRect().width / (first.width.baseVal.unitType ===
              SVGLength.SVG_LENGTHTYPE_PERCENTAGE ? box.width : first.width.baseVal.value),
            crossed: cuts.filter(cut => labels.some(([a, b]) => cut > a + 0.5 && cut < b - 0.5)).length,
          };
        }));
        """

    private struct Report: Decodable {
        let strips: Int
        let heights: [Double]
        let scale: Double
        let crossed: Int
    }

    private func print(_ markdown: String) async throws -> (pages: Int, reports: [Report]) {
        _ = NSApplication.shared
        let html = HTMLDocumentBuilder.build(
            fragment: MarkdownConverter.convert(markdown), format: .markdown,
            theme: PrintTheme(id: "test", name: "Test", css: "body { font-family: 'Hiragino Sans', sans-serif; }"))
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: Self.pageSize, margins: .uniform(millimeters: 15),
            allowsJavaScript: false, preparationScript: Self.inspection, rendersMermaid: true, rendersDiagrams: true)
        let reports = try JSONDecoder().decode(
            [Report].self, from: Data(try #require(result.preparationResult).utf8))
        return (result.document.pageCount, reports)
    }

    /// The printed body of an A4 page with 15 mm margins, in CSS px.
    private var bodyHeight: Double { (842 - 2 * 15 * 72 / 25.4) * 1.25 }

    @Test("ページの何倍も背の高い Graphviz の図は、原寸のまま、文字を横切らない所で切って次のページへ続ける", .timeLimit(.minutes(1)))
    func tallGraphvizContinues() async throws {
        let chain = (0..<40).map { "n\($0) [label=\"手順 \($0)\\n確認\"]; n\($0) -> n\($0 + 1);" }.joined(separator: " ")
        let (pages, reports) = try await print("```dot\ndigraph { \(chain) }\n```\n")
        let report = try #require(reports.first)
        #expect(report.strips >= 3, "\(report)")
        #expect(abs(report.scale - 1) < 0.01, "\(report)")
        #expect(report.heights.allSatisfy { $0 <= bodyHeight }, "\(report)")
        #expect(report.crossed == 0, "\(report)")
        #expect(pages >= report.strips)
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
}
