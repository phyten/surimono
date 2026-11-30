import Testing

@testable import SurimonoFormats

struct TikZSmoothPlotTests {
    @Test("局所指定、パス指定、接続plotでPGFの補助点を作る")
    func smoothPath() throws {
        let plots = [
            #"\draw plot[smooth] coordinates {(0,0) (10,10) (20,0)};"#,
            #"\draw[smooth] plot coordinates {(0,0) (10,10) (20,0)};"#,
            #"\draw (-1,0) -- plot[smooth] coordinates {(0,0) (10,10) (20,0)};"#,
        ]
        for (index, plot) in plots.enumerated() {
            let scene = try TikZParser.scene(plot, styles: "", colors: [:]) { $0 }
            let items = try #require(scene["items"] as? [[String: Any]])
            let ops = try #require(items.first?["ops"] as? [[String: Any]])
            #expect(ops.compactMap { $0["op"] as? String } == (index == 2 ? ["M", "L", "C", "C"] : ["M", "C", "C"]))
            let first = ops[ops.count - 2]
            let c2 = try #require(first["c2"] as? [String: Any])
            #expect(c2["calc"] as? String == "plot-support")
            #expect(c2["t"] as? Double == -0.13875)
        }
    }

    @Test("PGFPlotsはsmoothを折れ線に置換せず曲線の操作に渡す")
    func smoothAxis() throws {
        let drawing = try PGFPlots.lower(
            environment: "axis", options: "",
            body: #"\addplot[smooth,tension=0.8] coordinates {(0,0)(1,1)(2,0)};"#)
        #expect(drawing.source.contains("plot[smooth,tension=0.8] coordinates"))
    }
}
