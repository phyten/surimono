import Foundation
import SurimonoFormats
import Testing

struct OrgTaskNotationTests {
    @Test("見出し先頭の状態語を用途で組み分け、本文には印を付けない")
    func familiarStates() {
        for (style, words) in [
            ("org-todo", ["TODO"]),
            ("org-todo org-progress", ["NEXT", "STARTED", "INPROGRESS", "IN-PROGRESS", "STRT", "DOING", "WIP"]),
            ("org-todo org-waiting", ["WAIT", "WAITING", "HOLD", "SOMEDAY", "DELEGATED"]),
            ("org-todo org-review", ["REVIEW", "FEEDBACK", "VERIFY"]),
            ("org-done", ["DONE"]),
            ("org-done org-cancelled", ["CANCELED", "CANCELLED", "KILL"]),
        ] {
            for word in words {
                let html = OrgConverter.convert("* \(word) 展示\n\(word) は本文の語。").body
                // Framed words also note the Japanese title they line up with.
                let title = style.hasPrefix("org-todo") ? " data-org-cjk-title" : ""
                #expect(html.contains("<span\(title) class=\"\(style)\">\(word)</span> 展示"))
                #expect(html.contains("<p>\(word) は本文の語。</p>"))
            }
        }
        for word in ["YES", "NO", "PROJECT", "PROJ", "IDEA", "TO-DO", "started"] {
            #expect(OrgConverter.convert("* \(word) 展示").body == "<h1>\(word) 展示</h1>\n")
        }
    }

    @Test("枠付きの状態語と題に漢字や仮名があれば、それぞれ東アジアの字の印を付け、英字だけなら付けない")
    func eastAsianKeywords() {
        let html = OrgConverter.convert(
            """
            #+TODO: 未決 あとで TODO 再確認A | 決定
            * 未決 議題
            * あとで 議題
            * TODO 議題
            * 再確認A 議題
            * 決定 議題
            * 未決 API
            * TODO API
            * TODO 𛀁
            * TODO [[https://example.org/資料][API]]
            * TODO [[https://example.org/doc][資料]]
            * TODO ᄀ
            """
        ).body
        #expect(html.contains("<span data-org-cjk data-org-cjk-title class=\"org-todo\">未決</span> 議題"))
        #expect(html.contains("<span data-org-cjk data-org-cjk-title class=\"org-todo\">あとで</span> 議題"))
        #expect(html.contains("<span data-org-cjk-title class=\"org-todo\">TODO</span> 議題"))
        #expect(html.contains("<span data-org-cjk data-org-cjk-title class=\"org-todo\">再確認A</span> 議題"))
        // Finished words print without the frame.
        #expect(html.contains("<span class=\"org-done\">決定</span> 議題"))
        #expect(html.contains("<span data-org-cjk class=\"org-todo\">未決</span> API"))
        #expect(html.contains("<span class=\"org-todo\">TODO</span> API"))
        // Rare historical kana sit in the Kana Supplement block.
        #expect(html.contains("<span data-org-cjk-title class=\"org-todo\">TODO</span> 𛀁"))
        // Only the letters the title shows count, not a link's target.
        #expect(html.contains("<span class=\"org-todo\">TODO</span> <a href=\"https://example.org/資料\">API</a>"))
        #expect(
            html.contains(
                "<span data-org-cjk-title class=\"org-todo\">TODO</span> <a href=\"https://example.org/doc\">資料</a>"))
        // Conjoining Hangul jamo.
        #expect(html.contains("<span data-org-cjk-title class=\"org-todo\">TODO</span> ᄀ"))
    }

    @Test("複数の後置宣言とログ修飾を読み、既知の語でも原稿が定めた完了側を優先する")
    func declaredStates() {
        let html = OrgConverter.convert(
            """
            * DONE これから
            * VERIFY 確認済み
            * KILL 取消
            * YES 応答
            * NO 辞退
            * REVIEW 普通の見出し
            #+SEQ_TODO: DONE(d) KILL(k) | VERIFY(v!)
            #+TYP_TODO: YES(y@/!) | NO(n!) KILL(k!)
            """
        ).body
        #expect(html.contains("<h1><span data-org-cjk-title class=\"org-todo\">DONE</span>"))
        #expect(html.contains("<h1 class=\"org-done-heading\"><span class=\"org-done\">VERIFY</span>"))
        #expect(html.contains("<h1 class=\"org-done-heading\"><span class=\"org-done org-cancelled\">KILL</span>"))
        #expect(html.contains("<span data-org-cjk-title class=\"org-todo\">YES</span>"))
        #expect(html.contains("<span class=\"org-done\">NO</span>"))
        #expect(html.contains("<h1>REVIEW 普通の見出し</h1>"))
    }

    @Test("TO-DO は独立した綴りとして扱い、未宣言なら TODO の設定や部分木の選別に影響されない")
    func spellingAndFilters() {
        let source = "* TO-DO 会場\n* TODO 受付\n#+TODO: TODO | DONE"
        let selected = OrgConverter.convert("#+OPTIONS: tasks:nil\n" + source).body
        #expect(selected == "<h1>TO-DO 会場</h1>\n")
        let hidden = OrgConverter.convert("#+OPTIONS: todo:nil\n" + source).body
        #expect(hidden.contains("<h1>TO-DO 会場</h1>") && !hidden.contains(">TODO"))
    }

    @Test(
        "状態語の綴りを保ち、同じ語でも宣言の区切りに応じて未完了・完了を切り替える",
        arguments: ["TO-DO", "To-do", "DELEGATED", "PROJ", "IDEA", "SOMEDAY", "WIP"])
    func declaredPlacement(word: String) {
        let heading = "* " + word + " 引き継ぎ"
        let active = OrgConverter.convert("#+TODO: " + word + "(a@/!) | FIN\n" + heading).body
        let done = OrgConverter.convert("#+TODO: OPEN | " + word + "(d!)\n" + heading).body
        let activeMark: String
        switch word {
        case "DELEGATED", "SOMEDAY": activeMark = "org-todo org-waiting"
        case "WIP": activeMark = "org-todo org-progress"
        default: activeMark = "org-todo"
        }
        #expect(active.contains("<h1><span data-org-cjk-title class=\"\(activeMark)\">\(word)</span> 引き継ぎ</h1>"))
        #expect(done.contains("<h1 class=\"org-done-heading\"><span class=\"org-done\">\(word)</span> 引き継ぎ</h1>"))
    }

    @Test("独自の優先度宣言と数値には既定の強弱を付けず、札に原稿の綴りを残す")
    func priorityScale() {
        let ranks = ["A", "B", "C", "E", "01"] + (0...64).map(String.init)
        let headings = ranks.map { "* NEXT [#\($0)] 作業" }.joined(separator: "\n")
        for declaration in ["C A B", "A E C", "0 64 32", "64 0 32"] {
            let body = OrgConverter.convert("#+OPTIONS: pri:t\n" + headings + "\n#+PRIORITIES: " + declaration).body
            for rank in ranks {
                #expect(body.contains("<span class=\"org-priority\">[#\(rank)]</span>"), "\(declaration): \(rank)")
            }
        }
        let body = OrgConverter.convert("#+OPTIONS: pri:t\n" + headings).body
        for rank in ["A", "C"] {
            #expect(body.contains("data-org-priority=\"\(rank)\" class=\"org-priority\">[#\(rank)]</span>"))
        }
        #expect(body.contains("<span class=\"org-priority\">[#1]</span>"))
    }

    @Test("交換会の見本で用意・確認・取消と宣言した日本語の状態を読み、下書きと履歴は隠す")
    func sampler() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Samples/org-badges.org"), encoding: .utf8)
        let body = OrgConverter.convert(source).body
        #expect(body.contains("受付台の準備"))
        for mark in [
            "org-todo\">TODO", "org-progress\">IN-PROGRESS", "org-waiting\">SOMEDAY", "org-done\">DELEGATED",
            "org-progress\">STARTED", "org-waiting\">HOLD", "org-review\">REVIEW",
            "org-done\">DONE", "org-cancelled\">KILL", "org-todo\">校正中", "org-done\">校了",
        ] {
            #expect(body.contains(mark))
        }
        #expect(body.contains("++1w --2d</time>") && body.contains("org-tag\">@home"))
        #expect(!body.contains("仮番号") && !body.contains("CLOCK:") && !body.contains("くらし"))
    }

    @Test("予定の日付範囲を区切っても、日時内の二重ハイフンの警告期間を分割しない")
    func planningRange() {
        let html = OrgConverter.convert(
            """
            #+OPTIONS: p:t
            * 校正
            SCHEDULED: <2026-12-10 Thu 09:00-10:00 .+1w> DEADLINE: <2026-12-11 Fri ++1m --2d>--<2026-12-12 Sat> CLOSED: [2026-12-09 Wed]
            """
        ).body
        #expect(html.contains("org-scheduled\"><span class=\"org-planning-label\">SCHEDULED</span>"))
        #expect(html.contains("09:00-10:00 .+1w</time>"))
        #expect(html.contains("org-deadline\"><span class=\"org-planning-label\">DEADLINE</span>"))
        #expect(html.contains("Fri ++1m --2d</time>–<time class=\"org-timestamp\">2026-12-12 Sat</time>"))
        #expect(html.contains("org-closed\"><span class=\"org-planning-label\">CLOSED</span>"))
        #expect(html.contains("org-timestamp-inactive\">2026-12-09 Wed</time>"))
    }
}
