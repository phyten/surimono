import AppKit
import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct TikZDeclaredBoundsRenderingTests {
    @Test(
        "先頭の境界矩形はSVG幅を決め、外に出た線もPDFでは切らない", .timeLimit(.minutes(1)),
        arguments: [#"\useasboundingbox"#, #"\path[use as bounding box]"#])
    func explicitBoxIsNotClip(command: String) async throws {
        _ = NSApplication.shared
        let tex = #"""
            \documentclass{article}\usepackage{tikz}
            \begin{document}\begin{tikzpicture}
              \#(command) (0,0) rectangle (2,1);
              \draw[red,line width=1pt] (-.5,.5)--(2.5,.5);
            \end{tikzpicture}\end{document}
            """#
        let result = try await DocumentRenderer().prepare(
            .init(data: Data(tex.utf8), format: .latex),
            settings: .init(
                layout: .a4Single, theme: .init(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: .init(id: "none", name: "None")))
        let diagram = try #require(result.diagrams.first)
        let xml = try XMLDocument(xmlString: diagram.svg, options: [])
        let root = try #require(xml.rootElement())
        let width = try #require(root.attribute(forName: "width")?.stringValue)
        let numeric = width.hasSuffix("pt") || width.hasSuffix("px") ? String(width.dropLast(2)) : width
        let points = try #require(Double(numeric)) * (width.hasSuffix("pt") ? 1 : 0.75)
        #expect(abs(points - 56.69) < 0.3)
        let page = try #require(result.logicalDocument.page(at: 0))
        let pixels = try PagePixels(page)
        let red = try #require(pixels.bounds { r, g, b in r > 190 && g < 90 && b < 90 })
        #expect(red.width > 70)
    }
}

extension TikZDeclaredBoundsRenderingTests {
    @Test("scope の中の境界矩形は、外の線があっても図全体を代替にする", .timeLimit(.minutes(1)))
    func scopedBoundsFallBack() async throws {
        _ = NSApplication.shared
        let tex = #"""
            \documentclass{article}\usepackage{tikz}
            \begin{document}\begin{tikzpicture}
              \begin{scope}\path[use as bounding box] (0,0) rectangle (2,1);\end{scope}
              \draw[red] (-.5,.5)--(2.5,.5);
            \end{tikzpicture}\end{document}
            """#
        let result = try await DocumentRenderer().prepare(
            .init(data: Data(tex.utf8), format: .latex),
            settings: .init(
                layout: .a4Single, theme: .init(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: .init(id: "none", name: "None")))
        #expect(result.diagrams.isEmpty)
    }
}
