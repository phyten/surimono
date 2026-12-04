import Foundation
import Testing

@testable import SurimonoCore

@Suite
struct CodeIdentifierMatchesTests {
    @Test("同じ大文字小文字の識別子だけを返す。部分一致・数字始まり・区切りなしは除外")
    func exactTokens() {
        let source = "item _item item_count 9item item2 Item item.item item"
        let text = source as NSString
        let ranges = CodeIdentifierMatches.ranges(of: "item", in: source)
        #expect(ranges.map { text.substring(with: $0) } == Array(repeating: "item", count: 4))
        #expect(ranges.map(\.location) == [0, 39, 44, 49])
    }

    @Test("識別子全体を選んだ時のみ候補にする。日本語、結合文字、UTF-16位置を扱う")
    func entireSelection() {
        let source = "🔧 cafe\u{301} 項目 項目数 変数_1"
        let text = source as NSString
        let whole = text.range(of: "項目")
        let decomposed = text.range(of: "cafe\u{301}")
        #expect(CodeIdentifierMatches.selectedToken(in: source, range: whole) == "項目")
        #expect(CodeIdentifierMatches.selectedToken(in: source, range: decomposed) == "cafe\u{301}")
        #expect(CodeIdentifierMatches.selectedToken(in: source, range: text.range(of: "変数")) == nil)
        #expect(CodeIdentifierMatches.selectedToken(in: source, range: text.range(of: "🔧")) == nil)
        #expect(CodeIdentifierMatches.ranges(of: "項目", in: source) == [whole])
    }

    @Test("長い選択・境界外は作業しない")
    func rejectsInvalidOrExpensiveSelections() {
        let oversized = String(repeating: "a", count: 513)
        #expect(CodeIdentifierMatches.selectedToken(in: oversized, range: NSRange(location: 0, length: 513)) == nil)
        #expect(CodeIdentifierMatches.selectedToken(in: "ok", range: NSRange(location: Int.max, length: 5)) == nil)
        #expect(CodeIdentifierMatches.ranges(of: "line break", in: "line break") == [])
    }
}
