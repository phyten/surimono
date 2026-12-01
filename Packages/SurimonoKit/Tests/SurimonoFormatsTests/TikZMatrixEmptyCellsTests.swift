import Foundation
import Testing

@testable import SurimonoFormats

struct TikZMatrixEmptyCellsTests {
    @Test("空セルは列を保ち、明示指定した場合だけノードとして名前を持つ")
    func matrixCells() throws {
        let rows = #"{A&&B\\&C&\\};"#
        let holes = try TikZParser.scene(#"\matrix (m)[matrix of nodes]"# + rows, styles: "", colors: [:]) { $0 }
        let items = try #require(holes["items"] as? [[String: Any]])
        let cells = try #require(items.first?["cells"] as? [[Any]])
        #expect(cells.count == 2 && cells.allSatisfy { $0.count == 3 })
        #expect(cells[0][1] is NSNull && cells[1][0] is NSNull && cells[1][2] is NSNull)
        let filled = try TikZParser.scene(
            #"\matrix (m)[matrix of nodes,nodes in empty cells]"# + rows + #"\draw (m-1-2)--(m-2-3);"#,
            styles: "", colors: [:]
        ) { $0 }
        let more = try #require(filled["items"] as? [[String: Any]])
        let boxes = try #require(more.first?["cells"] as? [[String]])
        #expect(boxes[0][1].isEmpty && boxes[1][0].isEmpty && boxes[1][2].isEmpty)
        #expect(more.count == 2)
    }
}
