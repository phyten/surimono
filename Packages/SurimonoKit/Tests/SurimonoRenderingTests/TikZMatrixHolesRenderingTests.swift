import AppKit
import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct TikZMatrixHolesRenderingTests {
    @Test("空セルを通って列が並び、箱は明示的に指定したときだけ増える", .timeLimit(.minutes(1)))
    func emptyMiddleColumn() async throws {
        _ = NSApplication.shared
        let source = #"""
            \documentclass{article}\usepackage{tikz}\usetikzlibrary{matrix}
            \begin{document}
            \begin{tikzpicture}
              \matrix (m)[matrix of nodes,nodes={draw,minimum width=12mm},column sep=6mm]
                {A&&B\\};
              \draw[blue] (m-1-1.east)--(m-1-3.west);
            \end{tikzpicture}

            \begin{tikzpicture}
              \matrix (m)[matrix of nodes,nodes in empty cells,nodes={draw,minimum width=12mm},column sep=6mm]
                {A&&B\\};
              \draw[blue] (m-1-1.east)--(m-1-2.west);
            \end{tikzpicture}
            \end{document}
            """#
        let result = try await DocumentRenderer().prepare(
            .init(data: Data(source.utf8), format: .latex),
            settings: .init(
                layout: .a4Single, theme: .init(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: .init(id: "none", name: "None")))
        try #require(result.diagrams.count == 2)
        let counts = try result.diagrams.map { diagram in
            let xml = try XMLDocument(xmlString: diagram.svg, options: [])
            #expect(try xml.nodes(forXPath: "//*[local-name()='path' and @stroke='#0000ff']").count == 1)
            return try xml.nodes(forXPath: "//*[local-name()='rect' and @stroke='#000000']").count
        }
        #expect(counts == [2, 3])
    }
}
