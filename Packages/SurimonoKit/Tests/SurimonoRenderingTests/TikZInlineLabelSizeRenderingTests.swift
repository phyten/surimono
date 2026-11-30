import AppKit
import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct TikZInlineLabelSizeRenderingTests {
    @Test(
        "ノード本文の scriptsize を残し、通常サイズとともに PDF に出す",
        .timeLimit(.minutes(1)),
        arguments: ["article", "ltjsarticle"])
    func inlineScriptSize(documentClass: String) async throws {
        _ = NSApplication.shared
        let source = #"""
            \documentclass{\#(documentClass)}\usepackage{tikz}
            \begin{document}\begin{tikzpicture}[font=\small]
              \draw[->] (0,0)--(3,0);
              \node[above] at (1,0) {曲線};
              \node[above] at (2,0) {\scriptsize 法線};
            \end{tikzpicture}\end{document}
            """#
        let result = try await DocumentRenderer().prepare(
            .init(data: Data(source.utf8), format: .latex),
            settings: .init(
                layout: .a4Single, theme: .init(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: .init(id: "none", name: "None")))
        #expect(result.diagrams.count == 1)
        let diagram = try #require(result.diagrams.first)
        let xml = try XMLDocument(xmlString: diagram.svg, options: [])
        func fontSize(_ text: String) throws -> Double {
            let node = try #require(
                xml.nodes(forXPath: "//*[local-name()='text' and text()='\(text)']").first as? XMLElement)
            let style = try #require(node.attribute(forName: "style")?.stringValue)
            let font = try #require(
                style.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
                    .first { $0.hasPrefix("font-size:") })
            return try #require(
                Double(font.dropFirst("font-size:".count).dropLast(2).trimmingCharacters(in: .whitespaces)))
        }
        #expect(try fontSize("法線") < fontSize("曲線"))
        let pdf = try #require(result.logicalDocument.string)
        #expect(pdf.contains("法線"))
        #expect(pdf.contains("曲線"))
    }
}
