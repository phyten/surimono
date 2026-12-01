import AppKit
import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct TikZSmoothPlotRenderingTests {
    @Test("smoothはPGF式の明示ベジェ曲線と同じ図になる", .timeLimit(.minutes(1)))
    func smoothSVGPath() async throws {
        _ = NSApplication.shared
        let tex = #"""
            \documentclass{article}\usepackage{tikz}
            \begin{document}
            \begin{tikzpicture}\draw plot[smooth] coordinates {(0pt,0pt) (10pt,10pt) (20pt,0pt)};\end{tikzpicture}

            \begin{tikzpicture}
            \draw (0pt,0pt) .. controls (0pt,0pt) and (7.225pt,10pt) .. (10pt,10pt)
              .. controls (12.775pt,10pt) and (20pt,0pt) .. (20pt,0pt);
            \end{tikzpicture}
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
        let curved = try path(prepared.diagrams[0].svg)
        let explicit = try path(prepared.diagrams[1].svg)
        func coordinates(_ d: String) throws -> [Double] {
            let number = try NSRegularExpression(pattern: #"[-+]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][-+]?\d+)?"#)
            return number.matches(in: d, range: NSRange(d.startIndex..., in: d)).compactMap {
                Range($0.range, in: d).flatMap { Double(d[$0]) }
            }
        }
        #expect(curved.filter { "MCLZ".contains($0) } == explicit.filter { "MCLZ".contains($0) })
        let a = try coordinates(curved)
        let b = try coordinates(explicit)
        try #require(a.count == b.count && a.count == 14)
        #expect(zip(a, b).allSatisfy { abs($0.0 - $0.1) < 1e-9 })
    }
}
