import AppKit
import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

/// Drawing forms counted in real manuscripts: loops with `looseness`, sized arrow tips and picture environments.
@MainActor
struct TikZFigureCoverageRenderingTests {
    private func render(_ latex: String) async throws -> PreparedRender {
        _ = NSApplication.shared
        return try await DocumentRenderer().prepare(
            DocumentSource(data: Data(latex.utf8), format: .latex),
            settings: RenderSettings(
                layout: .a4Single, theme: PrintTheme(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: HTMLCleanupPreset(id: "none", name: "None")))
    }

    private func viewBox(_ svg: String) throws -> [Double] {
        let xml = try XMLDocument(xmlString: svg, options: [])
        let root = try #require(xml.rootElement()?.attribute(forName: "viewBox")?.stringValue)
        return root.split(separator: " ").compactMap { Double($0) }
    }

    @Test("描けない図の札は、resizebox で列の幅に広げず、札の大きさのまま置く", .timeLimit(.minutes(1)))
    func standInIsNotResized() async throws {
        let picture = #"\resizebox{\columnwidth}{!}{\begin{tikzpicture}\surimonoUnknownDrawing\end{tikzpicture}}"#
        let source =
            "\\documentclass{article}\\usepackage{tikz}\n\\begin{document}\n"
            + (1...8).map { "Figure \($0) follows.\n\n\(picture)\n\n" }.joined()
            + "End of the figures.\n\\end{document}\n"
        let result = try await render(source)
        // Eight labels the size of a line of text and their sentences fit on the first page.
        #expect(result.logicalDocument.pageCount == 1)
    }

    @Test("ノードから同じノードへ戻る to は looseness に応じて大きな輪を描く", .timeLimit(.minutes(1)))
    func loopLooseness() async throws {
        let source = #"""
            \documentclass{article}\usepackage{tikz}
            \begin{document}
            \begin{tikzpicture}\node[draw,circle] (a) at (0,0) {A};\draw (a) to[out=200, in=250] (a);\end{tikzpicture}

            \begin{tikzpicture}\node[draw,circle] (a) at (0,0) {A};\draw (a) to[out=200, in=250, looseness=5] (a);\end{tikzpicture}
            \end{document}
            """#
        let result = try await render(source)
        try #require(result.diagrams.count == 2)
        let tight = try viewBox(result.diagrams[0].svg)
        let loose = try viewBox(result.diagrams[1].svg)
        try #require(tight.count == 4 && loose.count == 4)
        // The loop leaves the circle toward the lower left; a looser one reaches further out of the circle.
        #expect(loose[0] < tight[0] - 6)
        #expect(loose[2] > tight[2] + 6)
    }

    @Test("atanを使った図は明示座標と同じSVG経路になる", .timeLimit(.minutes(1)))
    func arcTangentPath() async throws {
        let source = #"""
            \documentclass{article}\usepackage{tikz}
            \begin{document}
            \begin{tikzpicture}\draw plot[domain=-1:1,samples=3] (\x,{atan(\x)/45});\end{tikzpicture}

            \begin{tikzpicture}\draw (-1,-1)--(0,0)--(1,1);\end{tikzpicture}
            \end{document}
            """#
        let result = try await render(source)
        try #require(result.diagrams.count == 2)
        func path(_ svg: String) throws -> String {
            let xml = try XMLDocument(xmlString: svg, options: [])
            let node = try #require(
                try xml.nodes(forXPath: "//*[local-name()='path' and @d]").first as? XMLElement)
            return try #require(node.attribute(forName: "d")?.stringValue)
        }
        #expect(try path(result.diagrams[0].svg) == path(result.diagrams[1].svg))
    }

    @Test("矢尻の幅の指定はその幅の矢尻になる", .timeLimit(.minutes(1)))
    func tipWidth() async throws {
        let source = #"""
            \documentclass{article}\usepackage{tikz}\usetikzlibrary{arrows.meta}
            \begin{document}
            \begin{tikzpicture}\draw[-{Latex[length=4mm]}] (0,0)--(3,0);\end{tikzpicture}

            \begin{tikzpicture}\draw[-{Latex[length=4mm,width=1mm]}] (0,0)--(3,0);\end{tikzpicture}
            \end{document}
            """#
        let result = try await render(source)
        try #require(result.diagrams.count == 2)
        func markerHeight(_ svg: String) throws -> Double {
            let xml = try XMLDocument(xmlString: svg, options: [])
            let marker = try #require(
                try xml.nodes(forXPath: "//*[local-name()='marker']").first as? XMLElement)
            return try #require(marker.attribute(forName: "markerHeight")?.stringValue.flatMap(Double.init))
        }
        let standard = try markerHeight(result.diagrams[0].svg)
        let narrow = try markerHeight(result.diagrams[1].svg)
        // The default Latex width is three quarters of its length: 3mm against the requested 1mm.
        #expect(abs(narrow / standard - 1.0 / 3.0) < 0.02)
    }

    @Test("picture 環境の線・矢印・円・文字を、LaTeX が取る大きさの一つの図に描く", .timeLimit(.minutes(1)))
    func pictureEnvironment() async throws {
        let source = #"""
            \documentclass{article}
            \begin{document}
            \setlength{\unitlength}{1mm}
            \begin{picture}(40,20)
            \put(0,0){\vector(1,0){30}}
            \put(20,10){\circle{8}}
            \put(2,15){Label}
            \put(30,5){\makebox(0,0)[r]{$x$}}
            \end{picture}
            \end{document}
            """#
        let result = try await render(source)
        let diagram = try #require(result.diagrams.first)
        let xml = try XMLDocument(xmlString: diagram.svg, options: [])
        let box = try viewBox(diagram.svg)
        try #require(box.count == 4)
        // 40mm by 20mm is 151.2 by 75.6 CSS px; the painter adds a little room for the pen and the arrow tip.
        #expect(box[2] > 151 && box[2] < 170)
        #expect(box[3] > 75 && box[3] < 95)
        let runs = try xml.nodes(forXPath: "//*[local-name()='text']").compactMap { $0.stringValue }
        #expect(runs.joined().contains("Label"))
        #expect(diagram.svg.contains("<marker"))
    }
}
