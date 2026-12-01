import Foundation
import Testing

@testable import SurimonoFormats

struct TikZIntersectionParserTests {
    @Test(
        "交点の宣言にも every path を当て、TeX のコードや名前の上書きがあれば図全体を退ける",
        arguments: [
            #"\path[name path=a] (0,0)--(1,1);\path[name path=b] (0,1)--(1,0);"#
                + #"\tikzset{every path/.style={mark},mark/.code={\message{used}}}"#
                + #"\path[name intersections={of=a and b}];"#,
            #"\tikzset{name intersections/.style={red}}\path[name path=a] (0,0)--(1,1);"#
                + #"\path[name path=b] (0,1)--(1,0);\path[name intersections={of=a and b}];"#,
            #"\tikzset{name path/.code={\message{#1}}}\path[name path=a] (0,0)--(1,1);"#,
        ])
    func refused(_ source: String) {
        #expect(throws: (any Error).self) {
            try TikZParser.scene(source, styles: "", colors: [:]) { $0 }
        }
    }

    @Test("使われない name path・name intersections の定義だけでは、ふつうの線を退けない")
    func unusedDefinitions() throws {
        let scene = try TikZParser.scene(
            #"\tikzset{name path/.style={red},name intersections/.style={blue}}\draw (0,0)--(1,0);"#,
            styles: "", colors: [:]
        ) { $0 }
        #expect((scene["items"] as? [[String: Any]])?.count == 1)
    }
}
