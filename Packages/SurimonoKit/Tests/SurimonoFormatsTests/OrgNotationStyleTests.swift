import Foundation
import Testing

@testable import SurimonoFormats

struct OrgNotationStyleTests {
    private let plain = """
        {"styleTodo":false,"styleTags":false,"styleDates":false,"stylePriority":false,"styleProgress":false}
        """

    @Test("通常の文字は原稿の記号と改行を残し、見出し・日時・リストに装飾を残さない")
    func plainNotation() throws {
        let settings = OrgReadingSettings(
            defaults: try JSONDecoder().decode(OrgReadingDefaults.self, from: Data(plain.utf8)))
        let source = """
            #+TODO: CHECK | FILED
            #+OPTIONS: pri:t p:t tags:not-in-toc toc:t
            * FILED [#A] Tea & Ink [1/2] :校正:print:
            deadline: <2026-12-02 Wed +1w>--<2026-12-03 Thu> CLOSED: [2026-12-01 Tue]
            - [x] a & b
            - [-] c
            - [ ] d
            - [X] e
            * [#1] Rank
            A <2026-12-02 Wed>--<2026-12-03 Thu>
            * Secret :noexport:
            omitted
            """
        let html = OrgConverter.convert(source, settings: settings).body
        let parts = html.components(separatedBy: "</nav>")
        #expect(parts.count == 2)
        #expect(!parts[0].contains(":校正:print:"))
        #expect(html.contains(":校正:print:") && html.contains("[#A]") && html.contains("[#1]") && html.contains("FILED"))
        // Compare the paragraph and its punctuation across the spans that keep literal case.
        let text = html.replacing(/<span class="org-plain-notation">([^<]*)<\/span>/) { String($0.1) }
        #expect(text.contains("Tea &amp; Ink [1/2]"))
        #expect(
            text.contains(
                "<p data-org-planning>deadline: &lt;2026-12-02 Wed +1w&gt;--&lt;2026-12-03 Thu&gt; CLOSED: [2026-12-01 Tue]</p>"
            ))
        #expect(text.contains("A &lt;2026-12-02 Wed&gt;--&lt;2026-12-03 Thu&gt;"))
        for item in ["[x] a &amp; b", "[-] c", "[ ] d", "[X] e"] { #expect(text.contains(item)) }
        #expect(!html.contains(/class="[^"]*\borg-planning/))
        for marker in [
            "org-done", "org-priority", "org-tag", "org-timestamp", "org-cookie", "task-list-item",
            "<input", "omitted",
        ] {
            #expect(!html.contains(marker))
        }
        #expect(DocumentOutline.headings(inHTML: html).map(\.text) == ["Tea & Ink [1/2]", "Rank"])
    }

    @Test(
        "一種類だけ通常にするとその種類だけ装飾用の要素を外す",
        arguments: [
            "styleTodo", "styleTags", "styleDates", "stylePriority", "styleProgress",
        ])
    func independentGroups(key: String) throws {
        let source = """
            #+OPTIONS: pri:t p:t
            * NEXT [#A] Check [1/3] :tag:
            DEADLINE: <2026-12-02 Wed>
            - [-] item
            """
        let data = try JSONEncoder().encode([key: false])
        let defaults = try JSONDecoder().decode(OrgReadingDefaults.self, from: data)
        let html = OrgConverter.convert(source, defaults: defaults).body
        for (group, marker) in [
            ("styleTodo", "org-progress"), ("styleTags", "org-tag"), ("styleDates", "org-deadline"),
            ("stylePriority", "org-priority"), ("styleProgress", "org-cookie"), ("styleProgress", "task-list-item"),
        ] {
            #expect(html.contains(marker) == (key != group))
        }
    }

    @Test("通常の状態語も見出しへ状態を伝え、非表示の状態語は伝えない")
    func plainTaskHeadings() {
        var defaults = OrgReadingDefaults.surimono
        defaults.styleTodo = false
        let source = """
            #+TODO: Plan WAIT REVIEW | Filed
            * Plan 一
            * WAIT 二
            * REVIEW 三
            * Filed 四
            * 通常の見出し
            """
        let html = OrgConverter.convert(source, defaults: defaults).body
        for (word, state) in [
            ("Plan", "active"), ("WAIT", "active waiting"), ("REVIEW", "active review"), ("Filed", "done"),
        ] {
            #expect(
                html.contains(#"<h1 data-org-task="\#(state)"><span class="org-plain-heading-mark">\#(word)</span>"#))
        }
        #expect(html.contains("<h1>通常の見出し</h1>"))
        let hidden = OrgConverter.convert("#+OPTIONS: todo:nil\n" + source, defaults: defaults).body
        #expect(!hidden.contains("data-org-task") && !hidden.contains("org-plain-heading-mark"))
    }

    @Test("装飾を外しても非表示の語・日時・進捗と除外する木は戻らない")
    func visibilityWins() throws {
        let settings = OrgReadingSettings(
            defaults: try JSONDecoder().decode(OrgReadingDefaults.self, from: Data(plain.utf8)))
        let source = """
            #+OPTIONS: todo:nil tags:nil pri:nil stat:nil <:nil p:nil tasks:done
            * DONE [#A] Keep [1/2] :project:
            DEADLINE: <2026-12-02 Wed>
            [2026-12-01 Tue]

            * TODO Omit
            """
        #expect(
            OrgConverter.convert(source, settings: settings).body.trimmingCharacters(in: .whitespacesAndNewlines)
                == "<h1>Keep </h1>")
    }
}
