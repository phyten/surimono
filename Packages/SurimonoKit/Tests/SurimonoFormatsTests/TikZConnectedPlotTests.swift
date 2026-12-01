import Testing

@testable import SurimonoFormats

struct TikZConnectedPlotTests {
    @Test(
        "パスにつないだ plot は最初の点も線分にし、後続の線と閉路を保つ",
        arguments: [
            #"plot[domain=1:2,samples=3] (\x,{(\x-1)^2})"#,
            #"plot coordinates {(1,0) (1.5,.25) (2,1)}"#,
        ])
    func connectedPlot(_ plot: String) throws {
        let scene = try TikZParser.scene(
            #"\fill[gray!20] (0,0) -- "# + plot + #" -- (2,0) -- cycle;"#, styles: "", colors: [:]
        ) { $0 }
        let items = try #require(scene["items"] as? [[String: Any]])
        let operations = try #require(items.first?["ops"] as? [[String: Any]])
        #expect(items.count == 1)
        #expect(operations.compactMap { $0["op"] as? String } == ["M", "L", "L", "L", "L", "Z"])
        let points = operations.compactMap { $0["p"] as? [String: String] }
        #expect(points.count == 5)
        #expect(points.compactMap { $0["x"].flatMap(Double.init) } == [0, 1, 1.5, 2, 2])
        #expect(points.compactMap { $0["y"].flatMap(Double.init) } == [0, 0, 0.25, 1, 0])
    }
}
