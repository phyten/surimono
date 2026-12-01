import AppKit
import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct TikZIntersectionOrderRenderingTests {
    /// Each named point draws a coloured line next to a reference line from the place pdflatex puts that point.
    @Test(
        "sort by のない交点は PGF の探索順、矩形は左の辺から上へたどる順に名前を振る（pdflatex と同じ）",
        .timeLimit(.minutes(1)))
    func pgfOrder() async throws {
        _ = NSApplication.shared
        let tex = #"""
            \documentclass{article}\usepackage{tikz}\usetikzlibrary{intersections}
            \begin{document}\begin{tikzpicture}
              \path[name path=flat] (0,0)--(4,0);
              \path[name path=zig] (3,-1)--(3,1)--(1,1)--(1,-1);
              \path[name intersections={of=flat and zig,by={P,Q}}];
              \path[name path=box] (0,0) rectangle (4,2);
              \path[name path=hl] (-1,1)--(5,1);
              \path[name intersections={of=hl and box,sort by=box,by={B1,B2}}];
              \path[name intersections={of=hl and box,by={C1,C2}}];
              \draw[red] (P)--++(0,3);
              \draw[green] (3,0)--++(0,3);
              \draw[blue] (Q)--++(0,3);
              \draw[cyan] (1,0)--++(0,3);
              \draw[magenta] (B1)--++(0,3);
              \draw[yellow] (C1)--++(0,3);
              \draw[black] (0,1)--++(0,3);
            \end{tikzpicture}\end{document}
            """#
        let result = try await DocumentRenderer().prepare(
            .init(data: Data(tex.utf8), format: .latex),
            settings: .init(
                layout: .a4Single, theme: .init(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: .init(id: "none", name: "None")))
        let diagram = try #require(result.diagrams.first)
        let xml = try XMLDocument(xmlString: diagram.svg, options: [])
        func x(_ color: String) throws -> Double {
            let path = try #require(
                xml.nodes(forXPath: "//*[local-name()='path' and @stroke='\(color)']").first as? XMLElement)
            let d = try #require(path.attribute(forName: "d")?.stringValue)
            return try #require(d.split(whereSeparator: { "ML ,".contains($0) }).compactMap { Double($0) }.first)
        }
        #expect(abs(try x("#ff0000") - x("#00ff00")) < 0.02)
        #expect(abs(try x("#0000ff") - x("#00ffff")) < 0.02)
        #expect(abs(try x("#ff00ff") - x("#000000")) < 0.02)
        #expect(abs(try x("#ffff00") - x("#000000")) < 0.02)
    }
}
