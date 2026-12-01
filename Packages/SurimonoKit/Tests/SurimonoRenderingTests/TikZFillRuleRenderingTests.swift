import AppKit
import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct TikZFillRuleRenderingTests {
    @Test("同方向の輪郭はevenoddだけ穴になり、クリップにも同じ規則を使う", .timeLimit(.minutes(1)))
    func centerOfNestedRectangles() async throws {
        _ = NSApplication.shared
        let rectangles = "(0,0) rectangle (2,2) (0.5,0.5) rectangle (1.5,1.5);"
        let cases = [
            (#"\fill[red,even odd rule] "# + rectangles, "fill-rule=\"evenodd\"", true),
            (#"\fill[red,nonzero rule] "# + rectangles, "fill-rule=\"nonzero\"", false),
            (
                #"\clip[even odd rule] "# + rectangles + #"\fill[red] (-1,-1) rectangle (3,3);"#,
                "clip-rule=\"evenodd\"", true
            ),
        ]
        for (actions, attribute, isHole) in cases {
            let tex = #"""
                \documentclass{article}\usepackage{tikz}
                \begin{document}
                \begin{tikzpicture}\#(actions)\end{tikzpicture}
                \end{document}
                """#
            let rendered = try await DocumentRenderer().prepare(
                .init(data: Data(tex.utf8), format: .latex),
                settings: .init(
                    layout: .a4Single, theme: .init(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                    preset: .init(id: "none", name: "None")))
            let diagram = try #require(rendered.diagrams.first)
            #expect(diagram.svg.contains(attribute))
            let page = try #require(rendered.logicalDocument.page(at: 0))
            let pixels = try PagePixels(page)
            let red = try #require(pixels.bounds { r, g, b in r > 190 && g < 90 && b < 90 })
            let center = pixels.color(atX: red.midX, y: red.midY)
            #expect((center.green > 200 && center.blue > 200) == isHole)
        }
    }
}
