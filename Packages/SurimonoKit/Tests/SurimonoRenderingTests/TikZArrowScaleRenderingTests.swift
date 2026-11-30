import AppKit
import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct TikZArrowScaleRenderingTests {
    @Test("矢尻のscaleは長さと幅を同じ倍率にし、軸の太さは変えない", .timeLimit(.minutes(1)))
    func explicitTipSizes() async throws {
        _ = NSApplication.shared
        let tex = #"""
            \documentclass{article}\usepackage{tikz}\usetikzlibrary{arrows.meta}
            \begin{document}
            \begin{tikzpicture}\draw[-{Latex[length=4mm,width=3mm,scale=2]}] (0,0)--(3,0);\end{tikzpicture}

            \begin{tikzpicture}\draw[-{Latex[length=8mm,width=6mm]}] (0,0)--(3,0);\end{tikzpicture}
            \end{document}
            """#
        let prepared = try await DocumentRenderer().prepare(
            .init(data: Data(tex.utf8), format: .latex),
            settings: .init(
                layout: .a4Single, theme: .init(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: .init(id: "none", name: "None")))
        try #require(prepared.diagrams.count == 2)
        let geometry = try prepared.diagrams.map { diagram in
            let xml = try XMLDocument(xmlString: diagram.svg, options: [])
            let marker = try #require(try xml.nodes(forXPath: "//*[local-name()='marker']").first as? XMLElement)
            let shape = try #require(try marker.nodes(forXPath: "./*[local-name()='path']").first as? XMLElement)
            let shaft = try #require(
                try xml.nodes(forXPath: "//*[local-name()='path'][@marker-end]").first as? XMLElement)
            return [
                shaft.attribute(forName: "stroke-width")?.stringValue,
                marker.attribute(forName: "markerWidth")?.stringValue,
                marker.attribute(forName: "markerHeight")?.stringValue,
                shape.attribute(forName: "d")?.stringValue,
            ]
        }
        #expect(geometry[0].allSatisfy { $0 != nil })
        #expect(geometry[0] == geometry[1])
    }
}
