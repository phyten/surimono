import CoreGraphics
import Foundation
import SurimonoCore
import Testing

struct DocumentSettingsTests {
    @Test("古い記録は表見出しを繰り返し、文書と個別の指定を独立して保存する")
    func tableHeaderStorage() throws {
        let decoder = JSONDecoder()
        var rules = try decoder.decode(PageBreakRules.self, from: Data("{}".utf8))
        #expect(rules.repeatsTableHeaders)
        rules.repeatsTableHeaders = false
        var saved = try decoder.decode(DocumentSettings.self, from: Data("{}".utf8))
        #expect(saved.tableHeaderOverrides.isEmpty)
        saved.tableHeaderOverrides = ["bay": true, "ridge": false]
        var finish = PrintFinish()
        finish.breaks = rules
        saved.printFinish = finish
        let restored = try decoder.decode(DocumentSettings.self, from: JSONEncoder().encode(saved))
        #expect(restored.printFinish?.breaks.repeatsTableHeaders == false)
        #expect(restored.tableHeaderOverrides == ["bay": true, "ridge": false])
    }

    @Test("選んでいない送り方が従った文書の種類を書いて読み戻し、古い記録と未知の種類は選んだ送り方として読む")
    func transitionFollowsKind() throws {
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let followed = DocumentSettings(
            view: ViewOptions(layout: .spread, scrollAxis: .vertical, transition: .pageCurl, showsCoverAlone: false),
            transitionFollowsKind: .typeset)
        let data = try encoder.encode(followed)
        #expect(String(decoding: data, as: UTF8.self).contains(#""transitionFollowsKind":"typeset""#))
        #expect(try decoder.decode(DocumentSettings.self, from: data) == followed)
        // Records from before the key, and a kind a later version wrote, keep their saved page turn.
        let old = try decoder.decode(DocumentSettings.self, from: Data(#"{"zoom":1.5}"#.utf8))
        #expect(old.transitionFollowsKind == nil)
        let future = try decoder.decode(
            DocumentSettings.self, from: Data(#"{"zoom":1.5,"transitionFollowsKind":"hologram"}"#.utf8))
        #expect(future.transitionFollowsKind == nil && future.zoom == 1.5)
        // A chosen page turn writes no kind.
        #expect(!String(decoding: try encoder.encode(DocumentSettings(zoom: 1)), as: UTF8.self).contains("Kind"))
    }

    @Test("表示を含む古い記録と知らない種類の記録は、表示を保ち、送り方を選んだ物として読む")
    func olderViewRecords() throws {
        let view =
            #"{"layout":"spread","direction":"leftToRight","scrollAxis":"vertical","transition":"pageCurl","showsCoverAlone":false}"#
        let expected = ViewOptions(
            layout: .spread, scrollAxis: .vertical, transition: .pageCurl, showsCoverAlone: false)
        let old = try JSONDecoder().decode(DocumentSettings.self, from: Data(#"{"view":\#(view),"zoom":1.5}"#.utf8))
        #expect(old.view == expected && old.transitionFollowsKind == nil && old.zoom == 1.5)
        let future = try JSONDecoder().decode(
            DocumentSettings.self, from: Data(#"{"view":\#(view),"transitionFollowsKind":"hologram"}"#.utf8))
        #expect(future.view == expected && future.transitionFollowsKind == nil)
    }

    /// The fields of a record as a version before `transitionFollowsKind` knew them, for the round trip through it.
    private struct EarlierRecord: Codable {
        var view: ViewOptions?
        var zoom: Double?
    }

    @Test("新しい版の記録を古い版が読んで書き直しても、表示は残り、従った種類だけが消える")
    func roundTripThroughEarlierVersion() throws {
        let view = ViewOptions(layout: .spread, scrollAxis: .vertical, transition: .slide, showsCoverAlone: false)
        let written = try JSONEncoder().encode(DocumentSettings(view: view, zoom: 1.5, transitionFollowsKind: .slides))
        let rewritten = try JSONEncoder().encode(try JSONDecoder().decode(EarlierRecord.self, from: written))
        let read = try JSONDecoder().decode(DocumentSettings.self, from: rewritten)
        #expect(read.view == view && read.zoom == 1.5)
        #expect(read.transitionFollowsKind == nil)
    }

    @Test("Org の選択が空なら旧形式を保ち、変更と上書き許可は読み戻せる")
    func orgSettingsStorage() throws {
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let old = try decoder.decode(DocumentSettings.self, from: Data(#"{"zoom":1.5}"#.utf8))
        #expect(old.orgReading == nil)
        var empty = old
        empty.orgReading = .init()
        #expect(try encoder.encode(empty) == encoder.encode(old))
        var org = OrgReadingSettings()
        org.setAllowsFileChanges(true, file: .init())
        for changes in [false, true] {
            if changes { org.set(.all, for: .scripts, file: .init()) }
            let saved = DocumentSettings(orgReading: org.document)
            #expect(try decoder.decode(DocumentSettings.self, from: encoder.encode(saved)) == saved)
        }
        org.setAllowsFileChanges(false, file: .init())
        let fields = try #require(JSONSerialization.jsonObject(with: encoder.encode(org.document)) as? [String: String])
        #expect(fields == ["scripts": "all"])
    }

    @Test("古い表示用の判を無視し、印刷レイアウトを保って再保存では判を除く")
    func ignoresLegacyViewPaperSeries() throws {
        let data = Data(#"{"layoutID":"a4BookletA5","paperSeries":"b"}"#.utf8)
        let settings = try JSONDecoder().decode(DocumentSettings.self, from: data)
        #expect(settings.layoutID == "a4BookletA5")
        let encoded = try JSONEncoder().encode(settings)
        let fields = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(fields["paperSeries"] == nil)
        #expect(fields["layoutID"] as? String == "a4BookletA5")
    }

    @Test("すべての項目を JSON に書いて読み戻せる")
    func roundTrip() throws {
        let settings = DocumentSettings(
            view: ViewOptions(
                layout: .spread, direction: .rightToLeft, scrollAxis: .horizontal, transition: .pageCurl,
                showsCoverAlone: true),
            zoom: 1.5, windowSize: CGSize(width: 1190, height: 842), layoutID: "a3BookletA4", themeID: "mincho",
            presetID: "clean", smartRemoval: DocumentSettings.SmartRemoval(isEnabled: true, keptIDs: ["aside#ad"]),
            printOptions: PrintOptions(marginsInMillimeters: 12, showsPageNumbers: true, rotatesBackSides: true),
            imageOrder: ["b", "a"], htmlPresentation: .paper)
        let decoded = try JSONDecoder().decode(DocumentSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded == settings)
    }

    @Test("古い記録と未知の組み方は文書指定で開き、変更した組み方だけを書き戻す")
    func latexCompositionRecords() throws {
        for json in [#"{"zoom":1.5}"#, #"{"zoom":1.5,"latexComposition":"future"}"#] {
            let settings = try JSONDecoder().decode(DocumentSettings.self, from: Data(json.utf8))
            #expect(settings.zoom == 1.5 && settings.latexComposition == nil)
            let data = try JSONEncoder().encode(settings)
            #expect(!String(decoding: data, as: UTF8.self).contains("latexComposition"))
        }
        for choice in [LaTeXComposition.proof, .twoColumn] {
            let settings = DocumentSettings(latexComposition: choice)
            let data = try JSONEncoder().encode(settings)
            #expect(try JSONDecoder().decode(DocumentSettings.self, from: data).latexComposition == choice)
        }
    }

    @Test("ページの範囲を JSON に書いて読み戻せる")
    func pageRangeRoundTrip() throws {
        let settings = DocumentSettings(layoutID: "a3BookletA4", pageRange: PageRange([5...12, 20...20]))
        let data = try JSONEncoder().encode(settings)
        #expect(String(decoding: data, as: UTF8.self).contains(#""pageRange":"5-12, 20""#))
        #expect(try JSONDecoder().decode(DocumentSettings.self, from: data) == settings)
    }

    @Test("ページの範囲のない前の記録は全ページとして読み、読めない範囲は捨ててほかの項目を残す")
    func pageRangeOfOldRecords() throws {
        let old = try JSONDecoder().decode(DocumentSettings.self, from: Data(#"{"layoutID":"a4Duplex"}"#.utf8))
        #expect(old.pageRange == nil)
        let broken = try JSONDecoder().decode(
            DocumentSettings.self, from: Data(#"{"layoutID":"a4Duplex","pageRange":"9-7"}"#.utf8))
        #expect(broken == DocumentSettings(layoutID: "a4Duplex", bookletBinding: .left))
    }

    @Test("古い記録のとじ方は左とじとし他の省略項目はnilで読む")
    func partialAndUnknownFields() throws {
        let json = Data(#"{"layoutID":"a4Duplex","futureField":42}"#.utf8)
        let decoded = try JSONDecoder().decode(DocumentSettings.self, from: json)
        #expect(decoded == DocumentSettings(layoutID: "a4Duplex", bookletBinding: .left))
    }

    @Test("読めない表示の設定は捨て、ほかの項目は残す")
    func unknownTransitionKeepsOtherFields() throws {
        let json = Data(
            #"""
            {"zoom":1.5,"view":{"layout":"spread","direction":"leftToRight","scrollAxis":"vertical",
            "transition":"warp","showsCoverAlone":true}}
            """#.utf8)
        let decoded = try JSONDecoder().decode(DocumentSettings.self, from: json)
        #expect(decoded == DocumentSettings(zoom: 1.5, bookletBinding: .left))
    }

    @Test("スマート削除の残す一覧がなければ空として読む")
    func missingKeptIDs() throws {
        let json = Data(#"{"zoom":1.5,"smartRemoval":{"isEnabled":true}}"#.utf8)
        let decoded = try JSONDecoder().decode(DocumentSettings.self, from: json)
        #expect(
            decoded
                == DocumentSettings(
                    zoom: 1.5, smartRemoval: DocumentSettings.SmartRemoval(isEnabled: true), bookletBinding: .left))
    }

    @Test("型の違う項目だけを捨てる")
    func wrongTypeKeepsOtherFields() throws {
        let json = Data(#"{"zoom":"large","layoutID":"a4Duplex"}"#.utf8)
        let decoded = try JSONDecoder().decode(DocumentSettings.self, from: json)
        #expect(decoded == DocumentSettings(layoutID: "a4Duplex", bookletBinding: .left))
    }

    @Test("HTML の見え方はウェブか紙面で、読めない値は捨ててほかの項目を残す")
    func htmlPresentation() throws {
        let paper = try JSONDecoder().decode(DocumentSettings.self, from: Data(#"{"htmlPresentation":"paper"}"#.utf8))
        #expect(paper == DocumentSettings(htmlPresentation: .paper, bookletBinding: .left))
        let unknown = try JSONDecoder().decode(
            DocumentSettings.self, from: Data(#"{"htmlPresentation":"hologram","layoutID":"a4Duplex"}"#.utf8))
        #expect(unknown == DocumentSettings(layoutID: "a4Duplex", bookletBinding: .left))
    }

    @Test("「スライドとして扱わない」を読み書きし、読めない値は捨ててほかの項目を残す")
    func ignoresSlides() throws {
        let saved = try JSONEncoder().encode(DocumentSettings(ignoresSlides: true))
        #expect(try JSONDecoder().decode(DocumentSettings.self, from: saved) == DocumentSettings(ignoresSlides: true))
        let broken = try JSONDecoder().decode(
            DocumentSettings.self, from: Data(#"{"ignoresSlides":"yes","layoutID":"a4Duplex"}"#.utf8))
        #expect(broken == DocumentSettings(layoutID: "a4Duplex", bookletBinding: .left))
    }

    @Test("保存した画像の順番を内容のハッシュで戻す")
    func restoreImageOrder() {
        let items = [("fuji.png", "f"), ("sakura.png", "s"), ("neko.png", "n")]
        let ordered = ImageOrder.apply(["n", "f", "s"], to: items) { $0.1 }
        #expect(ordered?.map(\.0) == ["neko.png", "fuji.png", "sakura.png"])
    }

    @Test("同じ画像が2枚あっても、それぞれの位置に戻す")
    func restoreDuplicateImages() {
        let items = [("a.png", "x"), ("b.png", "y"), ("c.png", "x")]
        let ordered = ImageOrder.apply(["y", "x", "x"], to: items) { $0.1 }
        #expect(ordered?.map(\.0) == ["b.png", "a.png", "c.png"])
    }

    @Test("画像の組が違えば保存した順番を使わない", arguments: [["x", "y"], ["x", "x", "y"], ["x", "y", "w"]])
    func mismatchedImages(_ saved: [String]) {
        let items = [("a.png", "x"), ("b.png", "y"), ("c.png", "z")]
        #expect(ImageOrder.apply(saved, to: items) { $0.1 } == nil)
    }
}

extension DocumentSettingsTests {
    @Test("和文強調は以前の保存記録で全体設定を継承し、明示したオンとオフを書き戻せる")
    func cjkEmphasis() throws {
        let old = Data(#"{"formatReading":{"markdown":{"preserveBreaks":{"present":true}}}}"#.utf8)
        var saved = try JSONDecoder().decode(DocumentSettings.self, from: old)
        let inherited = saved.formatReading
        #expect(inherited.cjkEmphasis == nil)
        for choice in [false, true] {
            saved.formatReading.cjkEmphasis = choice
            let read = try JSONDecoder().decode(DocumentSettings.self, from: JSONEncoder().encode(saved))
            #expect(read == saved)
            for format in [DocumentFormat.markdown, .org, .rMarkdown, .quarto, .notebook] {
                #expect(read.formatReading.restricted(to: [format]).cjkEmphasis == choice)
            }
            #expect(read.formatReading.restricted(to: [.latex, .plainText]).isEmpty)
        }
        saved.formatReading.cjkEmphasis = nil
        #expect(saved.formatReading == inherited)
    }
}
