import AppKit
import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct TikZConnectedPlotRenderingTests {
    @Test("つないだ plot の塗りつぶしは同じ座標を結んだ閉路と同じSVGになる", .timeLimit(.minutes(1)))
    func sameClosedOutline() async throws {
        _ = NSApplication.shared
        let source = #"""
            \documentclass{article}
            \usepackage{tikz}
            \begin{document}
            \begin{tikzpicture}
            \fill[gray!20] (0,0) -- plot[domain=1:2,samples=3] (\x,{(\x-1)^2}) -- (2,0) -- cycle;
            \end{tikzpicture}

            \begin{tikzpicture}
            \fill[gray!20] (0,0) -- (1,0) -- (1.5,.25) -- (2,1) -- (2,0) -- cycle;
            \end{tikzpicture}
            \end{document}
            """#
        let result = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(source.utf8), format: .latex),
            settings: RenderSettings(
                layout: .a4Single,
                theme: PrintTheme(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: HTMLCleanupPreset(id: "none", name: "None")))
        try #require(result.diagrams.count == 2)
        let paths = try result.diagrams.map { diagram in
            let xml = try XMLDocument(xmlString: diagram.svg, options: [])
            let path = try #require(xml.nodes(forXPath: "//*[local-name()='path'][@d]").first as? XMLElement)
            return try #require(path.attribute(forName: "d")?.stringValue)
        }
        #expect(paths[0] == paths[1])
        #expect(paths[0].hasSuffix("Z"))
        #expect(result.viewDocument.string?.contains("Figure (TikZ)") == false)
    }
}
