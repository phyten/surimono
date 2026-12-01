import Testing

@testable import SurimonoFormats

struct PGFPlotSamplesTests {
    @Test("samples atの明示点と省略範囲は順序・上限を守る")
    func explicitSamples() throws {
        func list(_ value: String) throws -> [Double] {
            try PGFPlotSamples.explicit(value, evaluate: PGFPlotsInput.number)
        }
        #expect(try list("{3, 0, -2}") == [3, 0, -2])
        #expect(try list("1,...,-2") == [1, 0, -1, -2])
        #expect(try list("0,2,...,5") == [0, 2, 4])
        #expect(try list("2,1,...,-1") == [2, 1, 0, -1])
        #expect(throws: TikZError.self) { try list("0,1,...,2000") }
        #expect(throws: TikZError.self) { try list("1,1,...,5") }
        #expect(throws: TikZError.self) { try list("1,...") }
    }

    @Test("TikZのsamples atは指定位置を使い、後からdomainを指定すれば置き換わる")
    func tikzSamples() throws {
        func xs(_ source: String) throws -> [String] {
            let scene = try TikZParser.scene(source, styles: "", colors: [:]) { $0 }
            let items = try #require(scene["items"] as? [[String: Any]])
            let ops = try #require(items.first?["ops"] as? [[String: Any]])
            return ops.compactMap { ($0["p"] as? [String: String])?["x"] }
        }
        #expect(try xs(#"\draw plot[domain=0:2,samples=3,samples at={0,0.25,2}] (\x,{\x^2});"#) == ["0", "0.25", "2"])
        #expect(try xs(#"\draw plot[samples at={0,9},domain=0:2,samples=3] (\x,{\x^2});"#) == ["0", "1", "2"])
        #expect(
            try xs(#"\draw (-1,-1) -- plot[samples at={0,0.25,2}] (\x,{\x^2});"#)
                == ["-1", "0", "0.25", "2"])
    }

    @Test("PGFPlotsのsamples atはdomainとsamplesより優先し、点の選択を変える")
    func axisSamples() throws {
        let axis = ["domain": "0:2", "samples": "3", "samples at": "0,0.25,2"]
        var series = try PGFPlotsSeries(index: 0, options: "", cycle: false, axis: axis, colors: [:])
        var expression = TikZScanner("{x^2};")
        try series.read(&expression)
        #expect(series.points.map(\.x) == [0, 0.25, 2])
        #expect(series.points.map(\.y) == [0, 0.0625, 4])
    }
}
