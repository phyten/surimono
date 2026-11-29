import Foundation
import Testing

@testable import SurimonoFormats

/// Keys and path forms that generated and hand-written pictures use, found by counting real manuscripts.
struct TikZParserKeyTests {
    private func items(_ body: String, styles: String = "") throws -> [[String: Any]] {
        let scene = try TikZParser.scene(body, styles: styles, colors: [:]) { $0 }
        return try #require(scene["items"] as? [[String: Any]])
    }

    @Test("定義しただけで使わない /.code のキーは図を退けず、使えば退ける")
    func unusedCodeKeys() throws {
        let styles = #"onslide/.code args={<#1>#2}{\only<#1>{\pgfkeysalso{#2}}},mark/.code={\relax}"#
        let values = try items(#"\draw (0,0)--(1,0);"#, styles: styles)
        #expect(values.count == 1)
        #expect(throws: TikZError.self) { try items(#"\draw[onslide=<2>{red}] (0,0)--(1,0);"#, styles: styles) }
        #expect(throws: TikZError.self) { try items(#"\draw[mark] (0,0)--(1,0);"#, styles: styles) }
    }

    @Test("古い書き方の below of は基準のノードの中心から node distance だけ離して置く")
    func legacyRelativePlacement() throws {
        let values = try items(
            #"\node[draw] (a) at (0,0) {a};\node[node distance=25mm] (b) [below of=a] {b};\node (c) [above right of=a] {c};"#
        )
        let nodes = values.filter { $0["kind"] as? String == "node" }
        #expect(nodes.count == 3)
        let below = try #require(nodes[1]["at"] as? [String: Any])
        #expect(below["calc"] as? String == "add")
        #expect((below["a"] as? [String: String]) == ["name": "a", "anchor": "center"])
        #expect((below["b"] as? [String: String]) == ["x": "0mm", "y": "-25mm"])
        let diagonal = try #require((nodes[2]["at"] as? [String: Any])?["b"] as? [String: String])
        #expect(diagonal == ["x": "0.707107cm", "y": "0.707107cm"])
        #expect(nodes[1]["style"].map { ($0 as? [String: Any])?["below of"] == nil } == true)
        #expect(throws: TikZError.self) { try items(#"\node (b) at (1,1) [below of=a] {b};"#) }
        #expect(throws: TikZError.self) { try items(#"\node[draw] (a) {a};\draw[below of=a] (0,0)--(1,0);"#) }
    }

    @Test("経路の先頭のノードは原点に置く")
    func nodeBeforeFirstPoint() throws {
        let values = try items(#"\draw node[left] {start} (0,0) -- (1,1) node[right] {end};"#)
        let ops = try #require(values.first?["ops"] as? [[String: Any]])
        #expect(ops.first?["op"] as? String == "M")
        #expect((ops.first?["p"] as? [String: String]) == ["x": "0", "y": "0"])
        #expect(ops[1]["op"] as? String == "node")
    }

    @Test("to の looseness と矢尻の幅を描画器へ渡す")
    func loosenessAndTipWidth() throws {
        let loop = try items(#"\node (a) {a};\draw (a) to[out=200, in=250, looseness=5] (a);"#)
        let ops = try #require(loop.last?["ops"] as? [[String: Any]])
        #expect((ops[1]["style"] as? [String: Any])?["looseness"] as? Double == 5)
        #expect(throws: TikZError.self) { try items(#"\draw (0,0) to[looseness=-1] (1,0);"#) }

        let tip = try items(#"\draw[-{Latex[length=2.2mm,width=1.5mm]}] (0,0)--(1,0);"#)
        let style = try #require(tip.first?["style"] as? [String: Any])
        #expect(style["tip length"] as? String == "2.2mm")
        #expect(style["tip width"] as? String == "1.5mm")
        #expect(throws: TikZError.self) { try items(#"\draw[-{Latex[width=1mm,open]}] (0,0)--(1,0);"#) }
    }
}
