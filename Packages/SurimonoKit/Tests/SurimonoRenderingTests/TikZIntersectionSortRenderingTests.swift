import AppKit
import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct TikZIntersectionSortRenderingTests {
    @Test(
        "sort byは指定したパスの進行方向に合わせて交点名を振る", .timeLimit(.minutes(1)),
        arguments: ["", ",name=hit"])
    func followsSecondPath(prefix: String) async throws {
        _ = NSApplication.shared
        let name = prefix.isEmpty ? "intersection" : "hit"
        let tex = #"""
            \documentclass{article}\usepackage{tikz}\usetikzlibrary{intersections}
            \begin{document}\begin{tikzpicture}
              \path[name path=flat] (0,0)--(4,0);
              \path[name path=zig] (3,-1)--(3,1)--(1,1)--(1,-1);
              \path[name intersections={of=flat and zig,sort by=zig\#(prefix)}];
              \draw[red] (\#(name)-1)--(3,2);
              \draw[blue] (\#(name)-2)--(1,2);
            \end{tikzpicture}\end{document}
            """#
        let result = try await DocumentRenderer().prepare(
            .init(data: Data(tex.utf8), format: .latex),
            settings: .init(
                layout: .a4Single, theme: .init(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: .init(id: "none", name: "None")))
        let diagram = try #require(result.diagrams.first)
        let xml = try XMLDocument(xmlString: diagram.svg, options: [])
        func endpoints(_ color: String) throws -> [Double] {
            let path = try #require(
                xml.nodes(forXPath: "//*[local-name()='path' and @stroke='\(color)']").first as? XMLElement)
            let d = try #require(path.attribute(forName: "d")?.stringValue)
            return d.split(whereSeparator: { "ML ,".contains($0) }).compactMap { Double($0) }
        }
        let first = try endpoints("#ff0000")
        let second = try endpoints("#0000ff")
        try #require(first.count == 4 && second.count == 4)
        #expect(abs(first[0] - first[2]) < 0.02)
        #expect(abs(second[0] - second[2]) < 0.02)
        #expect(abs(first[0] / second[0] - 3) < 0.002)
    }
}
