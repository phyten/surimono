import AppKit
import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct TikZSamplePositionsRenderingTests {
    @Test("samples atで描いた曲線は明示した同じ点のSVG経路と一致する", .timeLimit(.minutes(1)))
    func samplePositions() async throws {
        _ = NSApplication.shared
        let tex = #"""
            \documentclass{article}\usepackage{tikz}
            \begin{document}
            \begin{tikzpicture}\draw plot[samples at={0,0.25,2}] (\x,{\x^2});\end{tikzpicture}

            \begin{tikzpicture}\draw (0,0)--(0.25,0.0625)--(2,4);\end{tikzpicture}
            \end{document}
            """#
        let prepared = try await DocumentRenderer().prepare(
            .init(data: Data(tex.utf8), format: .latex),
            settings: .init(
                layout: .a4Single, theme: .init(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: .init(id: "none", name: "None")))
        try #require(prepared.diagrams.count == 2)
        func path(_ svg: String) throws -> String {
            let xml = try XMLDocument(xmlString: svg, options: [])
            let entry = try #require(
                try xml.nodes(forXPath: "//*[local-name()='path' and @d]").first as? XMLElement)
            return try #require(entry.attribute(forName: "d")?.stringValue)
        }
        #expect(try path(prepared.diagrams[0].svg) == path(prepared.diagrams[1].svg))
    }
}
