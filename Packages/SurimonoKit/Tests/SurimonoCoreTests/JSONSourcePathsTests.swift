import Foundation
import Testing

@testable import SurimonoCore

@Suite
struct JSONSourcePathsTests {
    @Test("ネストしたキーと配列の位置を選択オフセットから求める")
    func nested() {
        let json = #"{"a":{"b":[{"c":0},{"c":1},{"c":2}]}}"#
        let key = (json as NSString).range(of: #""c""#, options: .backwards)
        let value = (json as NSString).range(of: "2")
        #expect(JSONSourcePaths.path(in: json, selection: key) == "$.a.b[2].c")
        #expect(JSONSourcePaths.path(in: json, selection: value) == "$.a.b[2].c")
    }

    @Test("同じ見た目でもドット・引用符・空キーを曖昧にしない")
    func quotedKeys() {
        let json = #"{"a.b":{"x\"y":{"":true}}}"#
        let value = (json as NSString).range(of: "true")
        #expect(JSONSourcePaths.path(in: json, selection: value) == #"$["a.b"]["x\"y"][""]"#)
    }

    @Test("構文不正、重複キー、複数トークンをまたぐ選択にはパスを返さない")
    func ambiguous() {
        for json in [#"{"key":2,"key":3}"#, #"{"key":2"#, #"{"key":2,}"#] {
            let key = (json as NSString).range(of: "2")
            #expect(JSONSourcePaths.path(in: json, selection: key) == nil)
        }
        let valid = #"{"key":2,"other":3}"#
        let across = (valid as NSString).range(of: #"2,"other""#)
        #expect(JSONSourcePaths.path(in: valid, selection: across) == nil)
    }

    @Test("JSON Lines は他の不正行から独立し、各レコードをルートとする")
    func lines() {
        let records = "unstructured log\r\n{\"a\":[false,true]}\r\n{\"a\":0}\r\n"
        let text = records as NSString
        #expect(JSONSourcePaths.path(in: records, selection: text.range(of: "true"), mode: .records) == "$.a[1]")
        #expect(JSONSourcePaths.path(in: records, selection: text.range(of: "0"), mode: .records) == "$.a")
        #expect(JSONSourcePaths.path(in: records, selection: text.range(of: "log"), mode: .records) == nil)
        #expect(JSONSourcePaths.path(in: records, selection: text.range(of: "true")) == nil)
    }

    @Test("JSON Lines の値にあるUnicode区切り文字を改行と誤認しない")
    func literalSeparators() {
        let text = "{\"note\":\"before\u{2028}after\",\"target\":42}\n"
        #expect(
            JSONSourcePaths.path(in: text, selection: (text as NSString).range(of: "42"), mode: .records)
                == "$.target")
    }

    @Test("ファイル途中のBOMはJSON Linesのレコードとして認めない")
    func embeddedBOM() {
        let text = "{}\n\u{FEFF}{\"a\":1}\n"
        #expect(JSONSourcePaths.path(in: text, selection: (text as NSString).range(of: "1"), mode: .records) == nil)
        let scalar = "{}\n\u{FEFF}42\n"
        #expect(
            JSONSourcePaths.path(in: scalar, selection: (scalar as NSString).range(of: "42"), mode: .records) == nil)
    }

    @Test("長いキーの配下に多数の値があっても、一つのパスだけを復元する")
    func longParentPath() {
        let key = String(repeating: "a", count: 300_000)
        let json = "{\"" + key + "\":[" + String(repeating: "0,", count: 120_000) + "1]}"
        let selected = (json as NSString).range(of: "1")
        #expect(JSONSourcePaths.path(in: json, selection: selected) == "$." + key + "[120000]")
    }
}
