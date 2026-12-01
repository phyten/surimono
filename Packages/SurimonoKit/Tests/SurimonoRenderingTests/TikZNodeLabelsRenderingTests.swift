import AppKit
import Foundation
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct TikZNodeLabelsRenderingTests {
    @Test("方向を指定したノードのラベルは、枠の外に独立した文字として置く", .timeLimit(.minutes(1)))
    func optionsAndPositions() async throws {
        _ = NSApplication.shared
        let tex = #"""
            \documentclass{article}\usepackage{tikz}
            \begin{document}\begin{tikzpicture}
            \node[draw,minimum size=12mm,label={above:{TopTag}},label={0:SideTag}]
              at (0,0) {MainTag};
            \end{tikzpicture}\end{document}
            """#
        let rendered = try await DocumentRenderer().prepare(
            .init(data: Data(tex.utf8), format: .latex),
            settings: .init(
                layout: .a4Single, theme: .init(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: .init(id: "none", name: "None")))
        let diagram = try #require(rendered.diagrams.first)
        let svg = try XMLDocument(xmlString: diagram.svg, options: [])
        func origin(_ term: String) throws -> (Double, Double) {
            let el = try #require(svg.nodes(forXPath: "//*[local-name()='text' and contains(.,'\(term)')]").first)
            var parent = el.parent as? XMLElement
            while let group = parent {
                if let transform = group.attribute(forName: "transform")?.stringValue,
                    transform.contains("rotate(")
                {
                    let fields = transform.split(whereSeparator: { "(), ".contains($0) }).compactMap { Double($0) }
                    if fields.count >= 2 { return (fields[0], fields[1]) }
                }
                parent = group.parent as? XMLElement
            }
            Issue.record("ラベルの位置をSVGに記録していない")
            return (.nan, .nan)
        }
        let main = try origin("MainTag")
        let upper = try origin("TopTag")
        let right = try origin("SideTag")
        #expect(upper.1 < main.1 - 18)
        #expect(right.0 > main.0 + 18)
        #expect(try svg.nodes(forXPath: "//*[local-name()='rect' and @stroke='#000000']").count == 1)
    }
}

extension TikZNodeLabelsRenderingTests {
    @Test("ラベルは図とスコープの文字の大きさと色を受け継ぎ、親ノードの指定は受け継がない", .timeLimit(.minutes(1)))
    func inheritsPictureFont() async throws {
        _ = NSApplication.shared
        let tex = #"""
            \documentclass{article}\usepackage{tikz}
            \begin{document}\begin{tikzpicture}[font=\scriptsize,text=blue]
            \node[draw,fill=yellow,text=red,label={below:BelowTag}] at (0,0) {MainTag};
            \node at (3,0) {PlainTag};
            \end{tikzpicture}\end{document}
            """#
        let rendered = try await DocumentRenderer().prepare(
            .init(data: Data(tex.utf8), format: .latex),
            settings: .init(
                layout: .a4Single, theme: .init(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: .init(id: "none", name: "None")))
        let diagram = try #require(rendered.diagrams.first)
        let svg = try XMLDocument(xmlString: diagram.svg, options: [])
        func text(_ term: String) throws -> XMLElement {
            try #require(
                svg.nodes(forXPath: "//*[local-name()='text' and contains(.,'\(term)')]").first as? XMLElement)
        }
        func property(_ name: String, of element: XMLElement) -> String? {
            var current: XMLElement? = element
            while let node = current {
                if let value = node.attribute(forName: name)?.stringValue { return value }
                let style = node.attribute(forName: "style")?.stringValue ?? ""
                for declaration in style.split(separator: ";") {
                    let pair = declaration.split(separator: ":", maxSplits: 1).map {
                        $0.trimmingCharacters(in: .whitespaces)
                    }
                    if pair.count == 2, pair[0] == name { return pair[1] }
                }
                current = node.parent as? XMLElement
            }
            return nil
        }
        let label = try text("BelowTag")
        let plain = try text("PlainTag")
        #expect(property("font-size", of: label) != nil)
        #expect(property("font-size", of: label) == property("font-size", of: plain))
        #expect(property("fill", of: label) == property("fill", of: plain))
        #expect(property("fill", of: label) != property("fill", of: try text("MainTag")))
        #expect(try svg.nodes(forXPath: "//*[local-name()='rect' and @stroke='#000000']").count == 1)
    }
}

extension TikZNodeLabelsRenderingTests {
    private func render(_ picture: String) async throws -> XMLDocument {
        _ = NSApplication.shared
        let tex = #"""
            \documentclass{article}\usepackage{tikz}
            \begin{document}\#(picture)\end{document}
            """#
        let rendered = try await DocumentRenderer().prepare(
            .init(data: Data(tex.utf8), format: .latex),
            settings: .init(
                layout: .a4Single, theme: .init(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: .init(id: "none", name: "None")))
        return try XMLDocument(xmlString: #require(rendered.diagrams.first).svg, options: [])
    }

    private func translation(of term: String, in svg: XMLDocument) throws -> (Double, Double) {
        let el = try #require(svg.nodes(forXPath: "//*[local-name()='text' and contains(.,'\(term)')]").first)
        var parent = el.parent as? XMLElement
        while let group = parent {
            if let transform = group.attribute(forName: "transform")?.stringValue, transform.contains("rotate(") {
                let fields = transform.split(whereSeparator: { "(), ".contains($0) }).compactMap { Double($0) }
                if fields.count >= 2 { return (fields[0], fields[1]) }
            }
            parent = group.parent as? XMLElement
        }
        Issue.record("ノードの位置をSVGに記録していない")
        return (.nan, .nan)
    }

    @Test("every node の枠と塗りは外側のラベルに付けない（PGF の every label）", .timeLimit(.minutes(1)))
    func everyNodeFrameStaysOnParent() async throws {
        let svg = try await render(
            #"""
            \begin{tikzpicture}[every node/.style={draw,fill=yellow}]
            \node[label={above:Tag}] at (0,0) {Main};
            \end{tikzpicture}
            """#)
        #expect(try svg.nodes(forXPath: "//*[local-name()='rect' and @stroke='#000000']").count == 1)
        #expect(try svg.nodes(forXPath: "//*[local-name()='rect' and @fill='#ffff00']").count == 1)
    }

    @Test("回転したノードのラベルの方向は、親の回転に合わせて回る", .timeLimit(.minutes(1)))
    func rotatedParent() async throws {
        let svg = try await render(
            #"""
            \begin{tikzpicture}
            \node[draw,rotate=90,label={above:Tag}] at (0,0) {Main};
            \end{tikzpicture}
            """#)
        let main = try translation(of: "Main", in: svg)
        let tag = try translation(of: "Tag", in: svg)
        // pdflatex puts the label to the left of a node rotated by 90 degrees, on the same height.
        #expect(tag.0 < main.0 - 10)
        #expect(abs(tag.1 - main.1) < 1)
    }
}

extension TikZNodeLabelsRenderingTests {
    @Test("ノードに書いた label distance は使わない（PGF でも図・パスに書いたときだけ効く）", .timeLimit(.minutes(1)))
    func nodeLabelDistanceIgnored() async throws {
        let svg = try await render(
            #"""
            \begin{tikzpicture}
            \node[draw,label distance=10mm,label={above:FarTag}] at (0,0) {MainA};
            \node[draw,label={above:NearTag}] at (4,0) {MainB};
            \end{tikzpicture}
            """#)
        let far = try translation(of: "FarTag", in: svg)
        let mainA = try translation(of: "MainA", in: svg)
        let near = try translation(of: "NearTag", in: svg)
        let mainB = try translation(of: "MainB", in: svg)
        // pdflatex: the label's south meets the node's north in both cases.
        #expect(abs((far.1 - mainA.1) - (near.1 - mainB.1)) < 0.5)
    }

    @Test("every node の配置キーはラベルの置き方を変えない（PGF はラベルの anchor を後から決める）", .timeLimit(.minutes(1)))
    func everyNodePlacementKeepsLabelAnchor() async throws {
        let svg = try await render(
            #"""
            \begin{tikzpicture}
            \begin{scope}[every node/.style={above}]
            \node[draw,label={left:LeftA}] at (0,0) {MainA};
            \end{scope}
            \node[draw,label={left:LeftB}] at (4,0) {MainB};
            \end{tikzpicture}
            """#)
        let a = try translation(of: "LeftA", in: svg)
        let mainA = try translation(of: "MainA", in: svg)
        let b = try translation(of: "LeftB", in: svg)
        let mainB = try translation(of: "MainB", in: svg)
        // The two texts differ by a letter, so their widths differ by about a pixel; the fault moved it ~25 px.
        #expect(abs((a.0 - mainA.0) - (b.0 - mainB.0)) < 3)
        #expect(abs((a.1 - mainA.1) - (b.1 - mainB.1)) < 0.5)
    }
}
