import AppKit
import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct TikZNodeLabelsRenderingTests {
    @Test("方向を指定したノードのラベルは、枠の外に独立した文字として置く", .timeLimit(.minutes(1)))
    func optionsAndPositions() async throws {
        _ = NSApplication.shared
        let tex = #"""
            \documentclass{article}\usepackage{tikz}
            \begin{document}\begin{tikzpicture}
            \node[draw,minimum size=12mm,label distance=2mm,label={above:{TopTag}},label={0:SideTag}]
              at (0,0) {MainTag};
            \end{tikzpicture}\end{document}
            """#
        let rendered = try await DocumentRenderer().prepare(
            .init(data: Data(tex.utf8), format: .latex),
            settings: .init(
                layout: .a4Single, theme: .init(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: .init(id: "none", name: "None")))
        let diagram = try #require(rendered.diagrams.first)
        let svg = try XMLDocument(xmlString: diagram.svg, options: [])
        func origin(_ term: String) throws -> (Double, Double) {
            let el = try #require(svg.nodes(forXPath: "//*[local-name()='text' and contains(.,'\(term)')]").first)
            var parent = el.parent as? XMLElement
            while let group = parent {
                if let transform = group.attribute(forName: "transform")?.stringValue,
                    transform.contains("rotate(")
                {
                    let fields = transform.split(whereSeparator: { "(), ".contains($0) }).compactMap { Double($0) }
                    if fields.count >= 2 { return (fields[0], fields[1]) }
                }
                parent = group.parent as? XMLElement
            }
            Issue.record("ラベルの位置をSVGに記録していない")
            return (.nan, .nan)
        }
        let main = try origin("MainTag")
        let upper = try origin("TopTag")
        let right = try origin("SideTag")
        #expect(upper.1 < main.1 - 18)
        #expect(right.0 > main.0 + 18)
        #expect(try svg.nodes(forXPath: "//*[local-name()='rect' and @stroke='#000000']").count == 1)
    }
}
