import AppKit
import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct TikZNamedIntersectionsRenderingTests {
    @Test("名前のついた線と曲線の交点を、後続する線の始点に使う", .timeLimit(.minutes(1)))
    func lineAndCurve() async throws {
        _ = NSApplication.shared
        let tex = #"""
            \documentclass{article}\usepackage{tikz}\usetikzlibrary{intersections}
            \begin{document}
            \begin{tikzpicture}
              \path[name path=curve] (0,0) .. controls (1,2) and (2,2) .. (3,0);
              \path[name path=line] (1.5,0)--(1.5,2);
              \path[name intersections={of=curve and line,by=J}];
              \draw[red] (J)--(1.5,0);
              \draw[blue] (1.5,1.5)--(1.5,0);
            \end{tikzpicture}
            \end{document}
            """#
        let result = try await DocumentRenderer().prepare(
            .init(data: Data(tex.utf8), format: .latex),
            settings: .init(
                layout: .a4Single, theme: .init(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: .init(id: "none", name: "None")))
        let diagram = try #require(result.diagrams.first)
        let xml = try XMLDocument(xmlString: diagram.svg, options: [])
        func coordinates(_ color: String) throws -> [Double] {
            let path = try #require(
                xml.nodes(forXPath: "//*[local-name()='path' and @stroke='\(color)']").first as? XMLElement)
            let d = try #require(path.attribute(forName: "d")?.stringValue)
            return d.split(whereSeparator: { "ML ,".contains($0) }).compactMap { Double($0) }
        }
        let red = try coordinates("#ff0000")
        let blue = try coordinates("#0000ff")
        try #require(red.count == 4 && blue.count == 4)
        for (a, b) in zip(red, blue) { #expect(abs(a - b) <= 0.025) }
    }
}
