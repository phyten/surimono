import AppKit
import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct InlineTikZRenderingTests {
    @Test("LaTeX本文中のTikZ短縮形をSVGと紙面の本文に残す", .timeLimit(.minutes(1)))
    func inlinePicture() async throws {
        _ = NSApplication.shared
        let source = #"""
            \documentclass{article}
            \usepackage{tikz}
            \begin{document}
            Before \tikz[scale=1.2]{\draw (0,0)--(1,0) node[right] {Visible label};} after.
            \end{document}
            """#
        let result = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(source.utf8), format: .latex),
            settings: RenderSettings(
                layout: .a4Single,
                theme: PrintTheme(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: HTMLCleanupPreset(id: "none", name: "None")))
        try #require(result.diagrams.count == 1)
        let diagram = try #require(result.diagrams.first)
        #expect(diagram.svg.contains("Visible label"))
        let paper = result.viewDocument.string ?? ""
        #expect(paper.contains("Before") && paper.contains("after."))
        #expect(!paper.contains("Figure (TikZ)"))
    }
}
