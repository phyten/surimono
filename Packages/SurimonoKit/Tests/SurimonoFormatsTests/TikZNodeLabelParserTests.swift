import Foundation
import Testing

@testable import SurimonoFormats

struct TikZNodeLabelParserTests {
    private func scene(_ source: String) throws -> [[String: Any]] {
        let scene = try TikZParser.scene(source, styles: "", colors: [:]) { $0 }
        return try #require(scene["items"] as? [[String: Any]])
    }

    @Test("label という名前のスタイルを定義した図では、label を組み込みのラベルではなくそのスタイルとして読む")
    func userStyleNamedLabel() throws {
        let items = try scene(#"\tikzset{label/.style={text=red}}\node[label] {Main};"#)
        let node = try #require(items.last)
        #expect(node["nodeLabels"] == nil)
        let style = try #require(node["style"] as? [String: Any])
        #expect(style["text"] as? String == "#ff0000")
    }

    @Test(
        "組み込みの label に追記したスタイルは、外側のラベルを描いたうえで親ノードにも当てる（PGF の .append style）",
        arguments: [
            #"\tikzset{label/.append style={text=#1}}\node[label=red] {Main};"#,
            #"\begin{scope}[label/.append style={text=#1}]\node[label=red] {Main};\end{scope}"#,
        ])
    func appendedLabelStyle(_ source: String) throws {
        let node = try #require(try scene(source).first { $0["kind"] as? String == "node" })
        let labels = try #require(node["nodeLabels"] as? [[String: Any]])
        #expect(labels.count == 1)
        #expect(labels.first?["html"] as? String == "red")
        let style = try #require(node["style"] as? [String: Any])
        #expect(style["text"] as? String == "#ff0000")
    }

    @Test(
        "label を TeX のコードとして定義した図、ラベルの中の指定、9個目のラベルは図全体を退ける",
        arguments: [
            #"\tikzset{label/.code={\message{#1}}}\node[label={above:Tag}] {Main};"#,
            #"\tikzset{label distance/.code={\message{#1}}}\node[label distance=2mm,label=Tag] {Main};"#,
            #"\node[label={[red]above:Tag}] {Main};"#,
            #"\begin{scope}[every node/.style={right=3mm}]\node[label={above:Tag}] {Main};\end{scope}"#,
            #"\tikzset{label/.append style={text=#1}}\draw (0,0)--(1,0) node[label=red] {Main};"#,
            #"\node[label=1,label=2,label=3,label=4,label=5,label=6,label=7,label=8,label=9] {Main};"#,
        ])
    func refused(_ source: String) {
        #expect(throws: (any Error).self) { try scene(source) }
    }
}
