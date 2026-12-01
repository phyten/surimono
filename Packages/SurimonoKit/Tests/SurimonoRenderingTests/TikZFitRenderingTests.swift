import AppKit
import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct TikZFitRenderingTests {
    @Test("fitは名前付きノードを外枠まで含め、明示アンカーは点として扱う", .timeLimit(.minutes(1)))
    func nodeBoundsAndPointAnchors() async throws {
        _ = NSApplication.shared
        let tex = #"""
            \documentclass{article}\usepackage{tikz}\usetikzlibrary{fit}
            \begin{document}\begin{tikzpicture}
              \node[draw,inner sep=0pt,minimum size=1cm,outer sep=0pt] (a) at (0,0) {};
              \node[draw,inner sep=0pt,minimum size=1cm,outer sep=0pt] (b) at (3,2) {};
              \node[draw=red,inner sep=0pt,fit=(a) (b)] (frame) {};
              \node[draw=blue,inner sep=0pt,fit=(a.center) (b.center)] {};
            \end{tikzpicture}\end{document}
            """#
        let result = try await DocumentRenderer().prepare(
            .init(data: Data(tex.utf8), format: .latex),
            settings: .init(
                layout: .a4Single, theme: .init(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: .init(id: "none", name: "None")))
        let diagram = try #require(result.diagrams.first)
        let xml = try XMLDocument(xmlString: diagram.svg, options: [])
        func frame(_ color: String) throws -> (Double, Double) {
            let rect = try #require(
                xml.nodes(forXPath: "//*[local-name()='rect' and @stroke='\(color)']").first as? XMLElement)
            return try (
                #require(rect.attribute(forName: "width")?.stringValue.flatMap(Double.init)),
                #require(rect.attribute(forName: "height")?.stringValue.flatMap(Double.init))
            )
        }
        let full = try frame("#ff0000")
        let center = try frame("#0000ff")
        #expect(abs(full.0 / center.0 - 4.0 / 3.0) < 0.001)
        #expect(abs(full.1 / center.1 - 1.5) < 0.001)
    }
}
