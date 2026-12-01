import Foundation
import Testing

@testable import SurimonoFormats

struct TikZDeclaredBoundsParserTests {
    @Test(
        "scope の中の境界矩形は、命令でもパスのオプションでも図全体を退ける",
        arguments: [
            #"\begin{scope}\useasboundingbox (0,0) rectangle (1,1);\end{scope}\draw (0,0)--(3,0);"#,
            #"\begin{scope}\path[use as bounding box] (0,0) rectangle (1,1);\end{scope}\draw (0,0)--(3,0);"#,
            #"\begin{scope}[xshift=1cm]\path[use as bounding box] (0,0) rectangle (1,1);\end{scope}"#,
        ])
    func insideScope(_ source: String) {
        #expect(throws: (any Error).self) { try TikZParser.scene(source, styles: "", colors: [:]) { $0 } }
    }

    @Test(
        "図の最上位の境界矩形は、命令でもパスのオプションでも読む",
        arguments: [#"\useasboundingbox"#, #"\path[use as bounding box]"#])
    func topLevel(_ command: String) throws {
        let source = command + #" (0,0) rectangle (1,1);\draw (-1,0)--(3,0);"#
        let scene = try TikZParser.scene(source, styles: "", colors: [:]) { $0 }
        #expect((scene["items"] as? [[String: Any]])?.count == 2)
    }
}
