import Foundation
import Testing

@testable import SurimonoFormats

/// LaTeX's own picture environment, read into the same scene as TikZ.
struct LaTeXPictureEnvironmentTests {
    private func scene(_ html: String) throws -> [[String: Any]] {
        let match = try #require(html.firstMatch(of: /data-scene="([^"]*)"/))
        let json = String(match.1).replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&amp;", with: "&")
        let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        return try #require(object["items"] as? [[String: Any]])
    }

    private func ops(_ item: [String: Any]) -> [[String: Any]] { item["ops"] as? [[String: Any]] ?? [] }

    @Test("線・矢印・円・箱・反復・二次ベジェ・文字を、単位長さを掛けた座標の図にする")
    func basicObjects() throws {
        let fragment = LaTeXConverter.convert(
            #"""
            \setlength{\unitlength}{1mm}
            \begin{picture}(40,20)(-5,0)
            \put(0,0){\line(1,0){30}}
            \put(10,5){\vector(0,1){10}}
            \put(20,10){\circle{8}}
            \put(30,10){\circle*{2}}
            \put(0,15){\makebox(10,5)[l]{Left}}
            \put(20,15){\framebox(15,5){Box}}
            \multiput(0,2)(5,0){3}{\line(0,1){2}}
            \qbezier(0,0)(20,20)(40,0)
            \put(5,3){text $x$}
            \end{picture}
            """#)
        #expect(fragment.readingIssues.isEmpty)
        let items = try scene(fragment.body)
        let paths = items.filter { $0["kind"] as? String == "path" }
        let nodes = items.filter { $0["kind"] as? String == "node" }
        // The frame, the line, the vector, two circles, the framebox, three repeated lines and the curve.
        #expect(paths.count == 10)
        #expect(nodes.count == 3)
        #expect(fragment.body.components(separatedBy: "<template>").count - 1 == 3)

        let frame = ops(paths[0])
        #expect((frame.first?["p"] as? [String: String]) == ["x": "-5mm", "y": "0mm"])
        #expect((frame.last?["p"] as? [String: String]) == ["x": "35mm", "y": "20mm"])
        #expect((paths[0]["style"] as? [String: Any])?["draw"] as? String == "none")

        #expect((ops(paths[1]).last?["p"] as? [String: String]) == ["x": "30mm", "y": "0mm"])
        let vector = try #require(paths[2]["style"] as? [String: Any])
        #expect(vector["arrows"] as? String == "->")
        #expect((ops(paths[2]).last?["p"] as? [String: String]) == ["x": "10mm", "y": "15mm"])
        #expect(ops(paths[3]).last?["rx"] as? String == "4mm")
        #expect((paths[4]["style"] as? [String: Any])?["fill"] as? String != "none")
        #expect((ops(paths[8]).first?["p"] as? [String: String]) == ["x": "10mm", "y": "2mm"])
        let curve = try #require(ops(paths[9]).last)
        #expect(curve["op"] as? String == "C")
        #expect((curve["c1"] as? [String: String]) == ["x": "13.333333mm", "y": "13.333333mm"])

        let anchors = nodes.compactMap { ($0["style"] as? [String: Any])?["anchor"] as? String }
        #expect(anchors == ["west", "center", "base west"])
        #expect((nodes[1]["at"] as? [String: String]) == ["x": "27.5mm", "y": "17.5mm"])
    }

    @Test("太線の宣言はそれ以降の線に効き、括弧を出ると元に戻る")
    func lineThickness() throws {
        let fragment = LaTeXConverter.convert(
            #"\begin{picture}(10,10){\thicklines\put(0,0){\line(1,1){10}}}\put(0,10){\line(1,0){10}}\linethickness{2pt}\put(0,5){\line(1,0){10}}\end{picture}"#
        )
        let widths = try scene(fragment.body).filter { $0["kind"] as? String == "path" }.dropFirst()
            .compactMap { ($0["style"] as? [String: Any])?["line width"] as? String }
        #expect(widths == ["0.8pt", "0.4pt", "2pt"])
    }

    @Test("画像を重ねた図・未対応の命令・多すぎる反復は図全体を代わりの枠にする")
    func unsupportedPictures() {
        for source in [
            #"\begin{picture}(10,10)\put(0,0){\includegraphics{plot}}\put(1,1){a}\end{picture}"#,
            #"\begin{picture}(10,10)\put(0,0){\oval(4,2)}\end{picture}"#,
            #"\begin{picture}(10,10)\multiput(0,0)(1,0){100000}{\line(1,0){1}}\end{picture}"#,
            #"\begin{picture}(10,10)\put(0,0){\line(1,0){5} text}\end{picture}"#,
            #"\begin{picture}(10,10)\put(a,0){x}\end{picture}"#,
        ] {
            let fragment = LaTeXConverter.convert(source)
            #expect(!fragment.body.contains(#"class="tikz-block""#), "\(source)")
            #expect(fragment.body.contains("data-latex-picture data-issue"), "\(source)")
        }
    }
}
