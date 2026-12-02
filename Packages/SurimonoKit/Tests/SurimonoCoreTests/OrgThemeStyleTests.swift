import Foundation
import Testing

@testable import SurimonoCore

/// The rules common.css gives Org documents and plain text, read from the style sheet, so that a theme's type and
/// dress keep reaching them and the themes' accents for them stay readable.
struct OrgThemeStyleTests {
    private struct Rule {
        let selectors: [String]
        let body: String

        func value(of property: String) -> String? {
            body.matches(of: /(?:^|[\s;{])([\w-]+)\s*:\s*([^;]+)/).last { String($0.1) == property }
                .map { String($0.2).trimmingCharacters(in: .whitespacesAndNewlines) }
        }
    }

    private func rules(_ css: String) -> [Rule] {
        css.replacing(/\/\*[\s\S]*?\*\//, with: "").matches(of: /([^{}]+)\{([^{}]*)\}/).map { match in
            Rule(selectors: selectors(String(match.1)), body: String(match.2))
        }
    }

    /// A selector list split at its top-level commas, so `:is(a, b) > p` stays one selector.
    private func selectors(_ list: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var depth = 0
        for character in list {
            if character == "(" { depth += 1 }
            if character == ")" { depth -= 1 }
            if character == ",", depth == 0 {
                parts.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        parts.append(current)
        return parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private func common() throws -> String {
        try String(contentsOf: CoreResources.url("common", extension: "css"), encoding: .utf8)
    }

    /// Each built-in theme's own style sheet, without the common one it is laid over.
    private func themeSheets() throws -> [(id: String, css: String)] {
        try PrintThemeLibrary.load().filter(\.isBuiltIn).map { theme in
            (theme.id, try String(contentsOf: CoreResources.url(theme.id, extension: "css"), encoding: .utf8))
        }
    }

    @Test("Org の印と予定の規則は書体を決めず、テーマの書体を受け継ぐ")
    func orgMarksInheritTheType() throws {
        let orgRules = try rules(common()).filter { $0.selectors.contains { $0.contains(".org-") } }
        #expect(!orgRules.isEmpty)
        for rule in orgRules {
            for match in rule.body.matches(of: /font(?:-family)?\s*:\s*([^;]+)/) {
                #expect(String(match.1).trimmingCharacters(in: .whitespaces) == "inherit", "\(rule.selectors)")
            }
        }
    }

    @Test("状態の違いは墨一色でも枠と印に残り、取消には完了印を付けない")
    func taskShapes() throws {
        let all = try rules(common())
        func value(_ selector: String, _ property: String) -> String? {
            all.first { $0.selectors.contains(selector) }?.value(of: property)
        }
        #expect(value(".org-progress", "border") == "0")
        #expect(value(".org-progress::before", "content") == #""\25B8\2009""#)
        #expect(value(".org-review", "border") == "0")
        #expect(value(".org-cancelled", "text-decoration-line") == "line-through")
        #expect(value(".org-waiting", "border-style") == "dashed")
        #expect(value(".org-review", "border-block-end")?.contains("double") == true)
        #expect(value(".org-done:not(.org-cancelled)::before", "content") == #""\2713\2009""#)
        #expect(value(".org-cancelled::before", "content") == #""\00D7\2009""#)
        #expect(value(".org-done::before", "content") == nil)
    }

    @Test("期限には下線を付け、完了記録は予定より細く、非アクティブな日時は点線で示す")
    func dateShapes() throws {
        let all = try rules(common())
        func value(_ selector: String, _ property: String) -> String? {
            all.first { $0.selectors.contains(selector) }?.value(of: property)
        }
        #expect(value(".org-deadline > .org-planning-label", "text-decoration-line") == "underline")
        #expect(value(".org-planning-label", "font-weight") == "700")
        #expect(value(".org-closed > .org-planning-label", "font-weight") == "400")
        #expect(value("time.org-timestamp-inactive", "text-decoration-style") == "dotted")
    }

    @Test("読まなかった指示の行は、空白をそのまま見せて折り返す")
    func unreadDirectiveKeepsSpaces() throws {
        let rule = try #require(try rules(common()).first { $0.selectors.contains(".org-unread-directive") })
        #expect(rule.value(of: "white-space") == "pre-wrap")
    }

    @Test("見出しの印は見出しの字間・大文字・縁取り・影を持ち込まない")
    func headingMarksLeaveTheHeadingsDress() throws {
        let marks = [".org-todo", ".org-done", ".org-priority", ".org-cookie", ".org-tags"]
        let rule = try #require(try rules(common()).first { Set(marks).isSubset(of: $0.selectors) })
        #expect(rule.value(of: "text-transform") == "none")
        #expect(rule.value(of: "-webkit-text-stroke") == "0")
        #expect(rule.value(of: "text-shadow") == "none")
        #expect(rule.value(of: "letter-spacing") != nil)
    }

    @Test("タグは見出しの行末（左から右の文書では右端）へ寄り、大きさは見出しに比例しない")
    func tagsGoToTheLineEnd() throws {
        let all = try rules(common())
        let tags = try #require(all.first { $0.selectors == [".org-tags"] })
        #expect(tags.value(of: "float") == "inline-end")
        // A margin at the line's end keeps the last tag's frame inside the text width.
        let margin = try #require(tags.value(of: "margin-inline")).split(separator: " ")
        #expect(margin.count == 2 && margin[1] != "0")
        let tag = try #require(all.first { $0.selectors == [".org-tag"] })
        #expect(tag.value(of: "font-size") == "var(--org-tag-size)")
        let root = try #require(all.first { $0.selectors == [":root"] && $0.body.contains("--org-tag-size") })
        #expect(root.value(of: "--org-tag-size")?.contains("rem") == true)
    }

    @Test("タグを持つ見出しは浮いたタグを自分の箱に収め、見出しの表示を決めるテーマには譲る")
    func headingsHoldTheirTags() throws {
        let rule = try #require(
            try rules(common()).first { $0.selectors == [":where(:is(h1, h2, h3, h4, h5, h6):has(> .org-tags))"] })
        #expect(rule.value(of: "display") == "flow-root")
    }

    @Test("角括弧の日付は本文だけ少し薄め、予定行・引用・囲みでは濃さを保つ")
    func onlyBodyTextIsMadeQuieter() throws {
        let quieter = try rules(common()).filter { $0.body.contains("--org-quiet)") }
        #expect(!quieter.isEmpty)
        for rule in quieter {
            #expect(rule.selectors.allSatisfy { $0.hasPrefix("body > ") }, "\(rule.selectors)")
        }
    }

    @Test("完了の打ち消し線は緩いリストの項目では最初の段落だけに引く")
    func doneLinesStayOnTheirOwnParagraph() throws {
        for (id, css) in try themeSheets() {
            for rule in rules(css) where rule.body.contains("line-through") {
                for selector in rule.selectors where selector.contains(":checked") {
                    // A line on the item would run through the open items under it too.
                    #expect(!selector.contains(":has(") || !selector.contains("p:first-child >"), "\(id) \(selector)")
                }
            }
        }
    }

    @Test("表題ブロックの段落はテーマの両端揃えとドロップキャップを受けない")
    func titleBlocksKeepTheirLines() throws {
        let all = try rules(common())
        let paragraphs = try #require(
            all.first { $0.selectors == [":is(.org-title-block, .latex-title-block) > p"] })
        #expect(paragraphs.value(of: "text-align") == "inherit")
        let letters = try #require(
            all.first { $0.selectors.contains(":is(.org-title-block, .latex-title-block) > p::first-letter") })
        #expect(letters.selectors.contains("p.org-planning::first-letter"))
        #expect(letters.value(of: "float") == "none")
        #expect(letters.value(of: "font") == "inherit")
    }

    @Test("テキストはテーマのコードの地・枠・余白・小さい字を受けない")
    func plainTextIsNotACodeBox() throws {
        // As specific as one class: above a theme's bare `pre`, so it wins though common.css comes first.
        let rule = try #require(try rules(common()).first { $0.selectors == [":where(pre).surimono-plain"] })
        #expect(rule.value(of: "background") == "none")
        #expect(rule.value(of: "border") == "0")
        #expect(rule.value(of: "padding") == "0")
        #expect(rule.value(of: "font") == "inherit")
    }

    @Test("テーマはテキストの見え方を上書きせず、pre の規則はクラス一つより詳細にしない")
    func themesLeavePlainTextAlone() throws {
        for (id, css) in try themeSheets() {
            for rule in rules(css) {
                for selector in rule.selectors {
                    #expect(!selector.contains("surimono-plain"), "\(id) \(selector)")
                    // A selector whose subject is pre and that names a class, id, attribute or pseudo-class would
                    // outrank the plain-text rule.
                    let subject = selector.split(whereSeparator: { " >+~".contains($0) }).last.map(String.init) ?? ""
                    if subject.hasPrefix("pre") {
                        #expect(selector.firstMatch(of: /[.#\[:]/) == nil, "\(id) \(selector)")
                    }
                }
            }
        }
    }

    @Test("全スタイルでソースの紙には枠を描かず、書体は各スタイルのコードの指定に従う")
    func sourcePageIsNotAThemeBox() throws {
        let shared = try rules(String(contentsOf: CoreResources.url("source-page", extension: "css"), encoding: .utf8))
        for selector in ["pre.surimono-source", "pre.surimono-source > code"] {
            let rule = try #require(shared.first { $0.selectors == [selector] })
            #expect(rule.value(of: "border") == "0")
            #expect(rule.value(of: "box-shadow") == "none")
            #expect(rule.value(of: "background") == "none")
            #expect(rule.value(of: "font-family") == nil && rule.value(of: "font") == nil)
        }
        for (id, css) in try themeSheets() {
            for rule in rules(css) {
                #expect(!rule.selectors.contains { $0.contains("surimono-source") }, "\(id)")
                if rule.selectors.contains("code") || rule.selectors.contains("pre") {
                    if let family = rule.value(of: "font-family") { #expect(family.contains("monospace"), "\(id)") }
                    #expect(!rule.body.contains("!important"), "\(id)")
                }
            }
        }
    }

    @Test("利用者の CSS はクラスだけの指定でテキストの書体を変えられる")
    func usersCanRestylePlainText() throws {
        // The plain-text rule must not outrank `.surimono-plain` alone, which a user's style sheet uses after it.
        let selectors = try rules(common()).filter { $0.body.contains("font: inherit") }.flatMap(\.selectors)
            .filter { $0.contains("surimono-plain") }
        #expect(!selectors.isEmpty)
        for selector in selectors {
            #expect(selector.replacing(/:where\([^)]*\)/, with: "") == ".surimono-plain", "\(selector)")
        }
    }

    @Test("テーマが決めた TODO と DONE の色は紙の上で 4.5:1 以上ある")
    func keywordInksAreReadable() throws {
        var checked = 0
        for theme in try PrintThemeLibrary.load().filter(\.isBuiltIn) {
            let all = rules(theme.css)
            // The paper a theme paints on the root, when it names one as a six-digit colour.
            let paper = all.filter { $0.selectors.contains("html") }.compactMap { $0.value(of: "background") }
                .compactMap { $0.firstMatch(of: /#[0-9a-fA-F]{6}\b/).flatMap { Ink(hex: String($0.0)) } }.last
            for name in ["--org-todo-ink", "--org-done-ink"] {
                guard let value = all.compactMap({ $0.value(of: name) }).last, let ink = Ink(hex: value) else {
                    continue
                }
                checked += 1
                #expect(ink.contrast(with: paper ?? Ink.white) >= 4.5, "\(theme.id) \(name)")
            }
        }
        #expect(checked > 0)
    }

    @Test("Org を選べる全スタイルは紙に合うインクと札の形を持ち、TeX 専用には加えない")
    func catalogTaskDesigns() throws {
        let commonCSS = try common()
        let commonPaper = try #require(
            rules(commonCSS).filter { $0.selectors.contains(":root") }.compactMap { $0.value(of: "--callout-paper") }
                .last)
        let themes = try PrintThemeLibrary.load()
        let selectable = themes.filter { $0.supports(.org) }
        #expect(!selectable.isEmpty)
        for theme in themes {
            let sheet = String(theme.css.dropFirst(commonCSS.count))
            let own = rules(sheet)
            let tokens = own.filter { $0.selectors == [".format-org"] }
            if !theme.supports(.org) {
                #expect(tokens.isEmpty, "\(theme.id)")
                continue
            }
            let accent = try #require(tokens.compactMap { $0.value(of: "--org-accent") }.last, "\(theme.id)")
            let ink = try #require(Ink(hex: accent), "\(theme.id) \(accent)")
            let paperHex =
                own.filter { $0.selectors.contains(":root") }.compactMap { $0.value(of: "--callout-paper") }.last
                ?? commonPaper
            let paper = try #require(Ink(hex: paperHex), "\(theme.id) \(paperHex)")
            #expect(ink.contrast(with: paper) >= 4.5, "\(theme.id) \(accent) / \(paperHex)")
            #expect(tokens.contains { $0.value(of: "--org-badge-radius") != nil }, "\(theme.id)")
        }
    }

    @Test("代表的な紙面では色を消しても状態・タグ・記入欄の形が異なる")
    func familyShapes() throws {
        let themes = try PrintThemeLibrary.load()
        func value(_ id: String, _ selector: String, _ property: String) -> String? {
            themes.first { $0.id == id }.flatMap { theme in
                rules(theme.css).filter { $0.selectors.contains(selector) }.compactMap { $0.value(of: property) }.last
            }
        }
        #expect(value("ledger", ".format-org h2:has(> :is(.org-todo, .org-done))", "display") == "flow-root")
        #expect(
            value("mincho", ".format-org :is(h1, h2, h3, h4, h5, h6):has(> :is(.org-todo, .org-done))", "text-align")
                == "start")
        #expect(value("manual", ".format-org h2:has(> :is(.org-todo, .org-done))", "--org-mark-paper") == "transparent")
        #expect(
            value(
                "tategaki",
                ".format-org .surimono-vertical :is(h1, h2, h3, h4, h5, h6):has(> :is(.org-todo, .org-done)) > .org-priority",
                "text-orientation"
            ) == "sideways")
        #expect(
            value("minimal", ".format-org :is(h1, h2, h3, h4, h5, h6) > .org-progress", "border")?.contains("solid")
                == true)
        #expect(value("mincho", ".format-org .org-progress::before", "content") == #""【""#)
        #expect(value("ledger", ".format-org .org-todo", "min-inline-size") != nil)
        #expect(value("hiragana", ".format-org", "--org-check-size") == "1.2em")
        #expect(value("inksaver", ".format-org", "--org-next-fill") == "transparent")
        #expect(value("manga", ".format-org", "--org-badge-radius") == "0")
        #expect(value("standard", ".format-org", "--org-badge-radius") == "0.18em")
        #expect(value("candy", ".format-org", "--org-badge-radius") == "1em")
        #expect(value("terminal", ".format-org .org-progress::before", "content") == #"">\2009""#)
        #expect(value("planner", ".format-org .org-progress", "border-inline-start") != nil)
        #expect(value("planner", ".format-org", "--org-meter") == #""""#)
        #expect(value("kappan", ".format-org .org-review", "border")?.contains("double") == true)
    }

    @Test("虹色の見出しでもタスクの印は透明な文字塗りを受け継がない")
    func rainbowMarksKeepTheirInk() throws {
        let sheet = try String(contentsOf: CoreResources.url("rainbow", extension: "css"), encoding: .utf8)
        let marks = try #require(rules(sheet).first { $0.selectors.contains { $0.contains(".org-priority") } })
        #expect(marks.value(of: "-webkit-text-fill-color") == "currentColor")
    }

    private struct Ink {
        static let white = Ink(r: 255, g: 255, b: 255)
        let r: Double
        let g: Double
        let b: Double

        init(r: Double, g: Double, b: Double) {
            self.r = r
            self.g = g
            self.b = b
        }

        init?(hex: String) {
            guard hex.hasPrefix("#") else { return nil }
            let digits = hex.dropFirst()
            let rgb = digits.count == 3 ? digits.map { "\($0)\($0)" }.joined() : String(digits)
            guard rgb.count == 6, let value = Int(rgb, radix: 16) else { return nil }
            self.init(r: Double(value >> 16 & 255), g: Double(value >> 8 & 255), b: Double(value & 255))
        }

        private var luminance: Double {
            func linear(_ channel: Double) -> Double {
                let value = channel / 255
                return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }

        func contrast(with other: Ink) -> Double {
            (max(luminance, other.luminance) + 0.05) / (min(luminance, other.luminance) + 0.05)
        }
    }
}
