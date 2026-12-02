import Foundation
import SurimonoFormats
import Testing

struct OrgTaskNotationTests {
    @Test("見出し先頭の状態語を用途で組み分け、本文には印を付けない")
    func familiarStates() {
        for (style, words) in [
            ("org-todo", ["TODO", "TO-DO"]),
            ("org-todo org-progress", ["NEXT", "STARTED", "INPROGRESS", "STRT"]),
            ("org-todo org-waiting", ["WAIT", "WAITING", "HOLD"]),
            ("org-todo org-review", ["REVIEW", "FEEDBACK", "VERIFY"]),
            ("org-done", ["DONE"]),
            ("org-done org-cancelled", ["CANCELED", "CANCELLED", "KILL"]),
        ] {
            for word in words {
                let html = OrgConverter.convert("* \(word) 展示\n\(word) は本文の語。").body
                #expect(html.contains("<span class=\"\(style)\">\(word)</span> 展示"))
                #expect(html.contains("<p>\(word) は本文の語。</p>"))
            }
        }
        for word in ["YES", "NO", "PROJECT", "PROJ", "IDEA", "started"] {
            #expect(OrgConverter.convert("* \(word) 展示").body == "<h1>\(word) 展示</h1>\n")
        }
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
        #expect(html.contains("<h1><span class=\"org-todo\">DONE</span>"))
        #expect(html.contains("<h1 class=\"org-done-heading\"><span class=\"org-done\">VERIFY</span>"))
        #expect(html.contains("<h1 class=\"org-done-heading\"><span class=\"org-done org-cancelled\">KILL</span>"))
        #expect(html.contains("<span class=\"org-todo\">YES</span>"))
        #expect(html.contains("<span class=\"org-done\">NO</span>"))
        #expect(html.contains("<h1>REVIEW 普通の見出し</h1>"))
    }

    @Test("TO-DO の見た目を TODO に合わせても部分木の選別には原稿の語だけを使う")
    func spellingAndFilters() {
        let source = "* TO-DO [#64] 会場\n* TODO 受付\n#+TODO: TODO | DONE"
        let visible = OrgConverter.convert("#+OPTIONS: pri:t tasks:nil\n" + source).body
        #expect(visible.contains("<span class=\"org-todo\">TO-DO</span> <span class=\"org-priority\">[#64]</span> 会場"))
        #expect(!visible.contains("受付"))
        let hidden = OrgConverter.convert("#+OPTIONS: todo:nil\n" + source).body
        #expect(hidden.contains("TO-DO [#64] 会場") && !hidden.contains(">TODO"))
        #expect(OrgConverter.convert("#+TODO: OPEN | FIN\n* TO-DO 会場").body == "<h1>TO-DO 会場</h1>\n")
        let explicit = OrgConverter.convert("#+TODO: TODO | TO-DO\n* TO-DO 会場").body
        #expect(explicit.contains("<span class=\"org-done\">TO-DO</span>"))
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
            "org-todo\">TO-DO", "org-progress\">STARTED", "org-waiting\">HOLD", "org-review\">REVIEW",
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
