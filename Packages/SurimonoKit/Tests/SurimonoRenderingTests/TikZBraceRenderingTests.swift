import AppKit
import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct TikZBraceRenderingTests {
    @Test("かっこの山の高さ、位置と鏡映はPGFのPDFの座標に合う", .timeLimit(.minutes(1)))
    func braceAndMirror() async throws {
        let xml = try await render(
            #"""
            \draw[blue,decorate,decoration={brace,amplitude=4pt,aspect=.4}] (0,0)--(3,0);
            \draw[green,decorate,decoration={brace,amplitude=4pt,aspect=.4,mirror}] (0,0)--(3,0);
            """#)
        let blue = try path("#0000ff", in: xml)
        let green = try path("#00ff00", in: xml)
        try #require(blue.count == 30 && green.count == blue.count)
        let span = try #require(blue.dropLast().last)
        try #require(span > 0)
        #expect(abs((blue.min(axis: 1) ?? 0) / span + 3.98510 / 85.04042) < 0.0001)
        #expect(abs(blue[15] / span + 3.98510 / 85.04042) < 0.0001)
        #expect(abs(blue[14] / span - 34.01564 / 85.04042) < 0.0001)
        for index in blue.indices {
            #expect(abs(blue[index] - (index.isMultiple(of: 2) ? green[index] : -green[index])) < 0.0001)
        }
    }

    @Test("既存のbend leftはPGFのPDFの制御点に近い位置を保つ", .timeLimit(.minutes(1)))
    func existingBendMatchesPGF() async throws {
        let xml = try await render(#"\draw[red] (0,0) to[bend left=30] (3,0);"#)
        let p = try path("#ff0000", in: xml)
        try #require(p.count == 8 && p[6] > 0)
        let expected = [(2, 28.72028), (3, -16.5816), (4, 56.32014), (5, -16.5816)]
        for (index, value) in expected { #expect(abs(p[index] / p[6] - value / 85.04042) < 0.002) }
    }

    @Test("かっこの経路に置いたノードは、PGFと同じく元の直線の上の位置に置く", .timeLimit(.minutes(1)))
    func nodeOnBracePath() async throws {
        let xml = try await render(
            #"""
            \draw[blue,decorate,decoration={brace,amplitude=4pt}] (0,0)--(4,0) node[midway,above=6pt] {BraceTag};
            \draw[red] (2,0)--(2,1);
            """#)
        let brace = try path("#0000ff", in: xml)
        try #require(brace.count == 30)
        let text = try #require(
            xml.nodes(forXPath: "//*[local-name()='text' and contains(.,'BraceTag')]").first as? XMLElement)
        let marker = try path("#ff0000", in: xml)
        try #require(marker.count == 4)
        // The node keeps the midpoint of the straight segment and sits above it, not on the brace tip.
        var origin: [Double] = []
        var parent = text.parent as? XMLElement
        while let group = parent, origin.isEmpty {
            if let transform = group.attribute(forName: "transform")?.stringValue, transform.contains("rotate(") {
                origin = transform.split(whereSeparator: { "(), ".contains($0) }).compactMap { Double($0) }
            }
            parent = group.parent as? XMLElement
        }
        try #require(origin.count >= 2)
        #expect(abs(origin[0] - marker[0]) < 0.01)
        #expect(origin[1] < marker[1] - 6)
        // The brace tip, the vertical marker and the label all share the original segment's midpoint.
        #expect(abs(brace[14] - marker[0]) < 0.01)
    }

    @Test("decoration を重ねると、先の振幅と鏡映を残して後のキーだけを上書きする", .timeLimit(.minutes(1)))
    func layeredDecoration() async throws {
        let xml = try await render(
            #"""
            \draw[blue,decorate,decoration={brace,amplitude=8pt,mirror},decoration={brace,aspect=.25}] (0,0)--(4,0);
            \draw[green,decorate,decoration={brace,amplitude=8pt,mirror,aspect=.25}] (0,0)--(4,0);
            """#)
        let layered = try path("#0000ff", in: xml)
        let direct = try path("#00ff00", in: xml)
        try #require(layered.count == 30)
        #expect(layered == direct)
    }

    @Test("模様で塗る brace は、ほかの線があっても図全体を代替にする", .timeLimit(.minutes(1)))
    func patternRefused() async throws {
        _ = NSApplication.shared
        let tex = #"""
            \documentclass{article}\usepackage{tikz}\usetikzlibrary{decorations.pathreplacing,patterns}
            \begin{document}\begin{tikzpicture}
            \draw (0,1)--(4,1);
            \draw[decorate,decoration={brace},pattern=north east lines] (0,0)--(4,0);
            \end{tikzpicture}\end{document}
            """#
        let result = try await DocumentRenderer().prepare(
            .init(data: Data(tex.utf8), format: .latex),
            settings: .init(
                layout: .a4Single, theme: .init(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: .init(id: "none", name: "None")))
        #expect(result.diagrams.isEmpty)
    }

    private func render(_ paths: String) async throws -> XMLDocument {
        _ = NSApplication.shared
        let tex = #"""
            \documentclass{article}\usepackage{tikz}\usetikzlibrary{decorations.pathreplacing}
            \begin{document}\begin{tikzpicture}
            \#(paths)
            \end{tikzpicture}\end{document}
            """#
        let result = try await DocumentRenderer().prepare(
            .init(data: Data(tex.utf8), format: .latex),
            settings: .init(
                layout: .a4Single, theme: .init(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: .init(id: "none", name: "None")))
        return try XMLDocument(xmlString: #require(result.diagrams.first).svg, options: [])
    }

    private func path(_ color: String, in xml: XMLDocument) throws -> [Double] {
        let path = try #require(
            xml.nodes(forXPath: "//*[local-name()='path' and @stroke='\(color)']").first as? XMLElement)
        let d = try #require(path.attribute(forName: "d")?.stringValue)
        return d.split(whereSeparator: { "MLC ,".contains($0) }).compactMap { Double($0) }
    }
}

extension [Double] {
    fileprivate func min(axis: Int) -> Double? {
        enumerated().filter { $0.offset % 2 == axis }.map(\.element).min()
    }
}
