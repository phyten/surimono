import Testing

@testable import SurimonoFormats

struct CJKEmphasisTests {
    @Test("Org の本文では和文に接する強調と全角括弧に囲まれた斜体を読む")
    func org() {
        let source = "これは*重要*です。これは*「括弧付き」*です。（/斜体の補足/）です"
        #expect(
            OrgConverter.convert(source).body
                == "<p>これは<strong>重要</strong>です。これは<strong>「括弧付き」</strong>です。（<em>斜体の補足</em>）です</p>\n")
    }

    @Test("Markdown の見出し・表題・目次・本文で強調記号を残さず行番号を保つ")
    func markdown() {
        let source = "# これは**「重要」**です\n\n[TOC]\n\n## 海の*「記録」*から {#sea}\n\n本文"
        let result = MarkdownConverter.convertWithSourceMap(source)
        #expect(result.fragment.title == "これは「重要」です")
        #expect(result.fragment.body.contains("これは<strong>「重要」</strong>です"))
        #expect(result.fragment.body.contains("海の<em>「記録」</em>から"))
        #expect(result.fragment.body.contains("href=\"#sea\">海の「記録」から"))
        #expect(result.blocks.map(\.lines) == [[1], [3], [5], [7]])
    }
}

extension CJKEmphasisTests {
    @Test("厳密な読み方は形式本来の境界を使い、文書の選択は共通の既定より優先する")
    func settings() throws {
        var reading = FormatReadingSettings()
        reading.defaults.cjkEmphasis = false
        let source = "これは**「重要」**です。次は*通常*です。"
        func bodies() throws -> [String] {
            let json = #"{"nbformat":4,"cells":[{"cell_type":"markdown","source":"\#(source)"}]}"#
            return [
                MarkdownConverter.convert(source, reading: reading).body,
                ComputationalMarkdown.convert(source, format: .quarto, reading: reading).body,
                ComputationalMarkdown.convert(source, format: .rMarkdown, reading: reading).body,
                try NotebookConverter.convert(json, reading: reading).body,
            ]
        }
        for html in try bodies() {
            #expect(html.contains("これは**「重要」**です。次は<em>通常</em>です。"))
        }
        reading.document.cjkEmphasis = true
        for html in try bodies() { #expect(html.contains("これは<strong>「重要」</strong>です。次は<em>通常</em>です。")) }
        reading.document.cjkEmphasis = nil
        #expect(!reading.cjkEmphasis)
        #expect(
            OrgConverter.convert("これは*重要*です。 *通常*", cjkEmphasis: false).body
                == "<p>これは*重要*です。 <strong>通常</strong></p>\n")
    }

    @Test("既存の ASCII・リテラル・リンク先・HTML の意味が変わらない")
    func literals() {
        var strict = FormatReadingSettings()
        strict.defaults.cjkEmphasis = false
        let md = #"""
            /usr/local/bin foo_bar_baz 10*20*30 a+b+c /日本/は**「重要」**です.md

            これは\*\*「重要」\*\*です。 `これは**「重要」**です` $a*b*c$ $\text{は**「式」**です}$

            [宛先](https://example.org/は**「重要」**です) https://example.org/は**「重要」**です

            本文<span title="は**「重要」**です">は**「重要」**です</span>後

            ```
            これは**「重要」**です
            ```
            """#
        let strictBody = MarkdownConverter.convert(md, reading: strict).body
        #expect(MarkdownConverter.convert(md).body == strictBody)
        #expect(
            MarkdownConverter.convert(md + "\n\n末尾は**「図」**です").body
                == MarkdownConverter.convert(md + "\n\n末尾は**「図」**です", reading: strict).body
                .replacingOccurrences(of: "末尾は**「図」**です", with: "末尾は<strong>「図」</strong>です"))
        let org = #"""
            /usr/local/bin foo_bar_baz 10*20*30 a+b+c /資料/重要/本文.org

            これは\*重要\*です。 =これは*重要*です= $a*b*c$

            [[https://example.org/は*重要*です][宛先]] https://example.org/は*重要*です

            #+begin_src
            これは*重要*です
            #+end_src
            """#
        #expect(OrgConverter.convert(org).body == OrgConverter.convert(org, cjkEmphasis: false).body)
    }
}

extension CJKEmphasisTests {
    @Test(
        "Markdown の境界を混在させても各区間を閉じ、元の記号だけを使う",
        arguments: [
            ("は**「重要」**です。次は*「確認」*です", "は<strong>「重要」</strong>です。次は<em>「確認」</em>です"),
            ("は*「重要」*です。次は**「確認」**です", "は<em>「重要」</em>です。次は<strong>「確認」</strong>です"),
            ("これは**重要**。次は**「注記」**です", "これは<strong>重要</strong>。次は<strong>「注記」</strong>です"),
            ("ここは**「注記」**です。（*補足*）", "ここは<strong>「注記」</strong>です。（<em>補足</em>）"),
            ("これは**「前」***「後」*です", "これは<strong>「前」</strong><em>「後」</em>です"),
            ("これは**重要**。次は**「新規」**です。（*注記*）", "これは<strong>重要</strong>。次は<strong>「新規」</strong>です。（<em>注記</em>）"),
            ("これは_重要_です", "これは_重要_です"),
            ("これは**「記録の `ID`」**です", "これは<strong>「記録の <code>ID</code>」</strong>です"),
            ("これは/斜体/です。これは+削除+です", "これは/斜体/です。これは+削除+です"),
            ("これは**「開始」**です。これは**普通**です", "これは<strong>「開始」</strong>です。これは<strong>普通</strong>です"),
            (#"文字\*を残し、これは**「説明」**です"#, "文字*を残し、これは<strong>「説明」</strong>です"),
            ("本文<span>は**「無効」**です</span>後は**「有効」**です", "本文<span>は**「無効」**です</span>後は<strong>「有効」</strong>です"),
        ])
    func markdownRuns(source: String, expected: String) {
        #expect(MarkdownConverter.convert(source).body == "<p>" + expected + "</p>\n")
    }

    @Test("参照リンクは見せる文字だけを強調して宛先とタイトルを保つ", arguments: ["", "[]", "[資料]"])
    func reference(_ suffix: String) {
        let label = "これは**「重要」**です"
        let key = suffix == "[資料]" ? "資料" : label
        let text = "[\(label)]\(suffix)\n\n[\(key)]: /archive \"Title\""
        #expect(
            MarkdownConverter.convert(text).body
                == "<p><a href=\"/archive\" title=\"Title\">これは<strong>「重要」</strong>です</a></p>\n")
    }

    @Test("Org の宛先・パス・コード・数式内の印が手前の強調を閉じない")
    func orgProtectedSpans() {
        let html = OrgConverter.convert("前*参照[[file:資料*名.org][表]]と（=注*記=）まで*後").body
        #expect(html == "<p>前<strong>参照<a href=\"資料*名.org\">表</a>と（<code>注*記</code>）まで</strong>後</p>\n")
        #expect(
            OrgConverter.convert("/usr/local/bin /資料/原稿/ /斜体/です。 /通常/").body
                == "<p>/usr/local/bin /資料/原稿/ <em>斜体</em>です。 <em>通常</em></p>\n")
    }

    @Test("長い未閉鎖の行に末尾の別種の強調が埋もれない", .timeLimit(.minutes(1)))
    func longLine() {
        let prefix = String(repeating: "日* ", count: 12_000)
        #expect(MarkdownConverter.convert(prefix + "末尾__「強調」__です").body.hasSuffix("末尾<strong>「強調」</strong>です</p>\n"))
        #expect(OrgConverter.convert(prefix + "（/斜体/）です").body.hasSuffix("（<em>斜体</em>）です</p>\n"))
    }
}

extension CJKEmphasisTests {
    @Test("明示リンクと画像の説明は読み、宛先・タイトルは原文を保つ")
    func labels() {
        let link = MarkdownConverter.convert("[これは**「重要」**です](https://example.org/日本_*_ \"注**釈\")").body
        #expect(link.contains("title=\"注**釈\">これは<strong>「重要」</strong>です</a>"))
        #expect(MarkdownConverter.convert("![これは**「図」**です](map.png)").body.contains("alt=\"これは「図」です\""))
        #expect(
            OrgConverter.convert("前*参照[[file:/日本/資料*名.org][表]]まで*後").body
                == "<p>前<strong>参照<a href=\"/日本/資料*名.org\">表</a>まで</strong>後</p>\n")
    }

    @Test("Org の強調はファイルの許可と見出し・目次に従い、HTML 内に入り込まない")
    func orgOptions() {
        let body = OrgConverter.convert("#+OPTIONS: toc:2\n* 海の*「記録」*から\n\nこれは*大切*です").body
        #expect(body.components(separatedBy: "海の<strong>「記録」</strong>から").count == 3)
        #expect(OrgConverter.convert("#+OPTIONS: *:nil\nこれは*大切*です").body == "<p>これは*大切*です</p>\n")
        let raw = #"<span title="は*記号*です">は*記号*です</span>"#
        #expect(
            OrgConverter.convert(raw + "後は*太字*です").body == "<p>" + HTML.escape(raw) + "後は<strong>太字</strong>です</p>\n")
    }
}

extension CJKEmphasisTests {
    @Test("複数行の参照ラベルの目印は対応する定義と行を保つ")
    func multilineReference() {
        let label = "これは**「重要」**です\n続き"
        let source = "[\(label)]\n\n[これは**「重要」**です 続き]: /archive\n\n本文"
        let result = MarkdownConverter.convertWithSourceMap(source)
        #expect(result.fragment.body.contains("<a href=\"/archive\">これは<strong>「重要」</strong>です続き</a>"))
        #expect(result.blocks.map(\.lines) == [[1, 2], [6]])
    }

    @Test("日本語の句読点を含む裸の URL とパスでも強調の印を消さない")
    func unicodeAddresses() {
        let source = "https://example.org/資料（これは**「特集」**です）"
        var strict = FormatReadingSettings()
        strict.defaults.cjkEmphasis = false
        #expect(MarkdownConverter.convert(source).body == MarkdownConverter.convert(source, reading: strict).body)
    }

    @Test("脚注・全角約物に続く強調と行番号は厳密な読み方にも対応する")
    func footnotes() {
        let source = "（*注記*）[^s]\n\n[^s]: これは**「補足」**です"
        var strict = FormatReadingSettings()
        strict.document.cjkEmphasis = false
        let original = MarkdownConverter.convertWithSourceMap(source, reading: strict)
        let relaxed = MarkdownConverter.convertWithSourceMap(source)
        #expect(relaxed.fragment.body.contains("（<em>注記</em>）"))
        #expect(relaxed.fragment.body.contains("これは<strong>「補足」</strong>です"))
        #expect(original.fragment.body.contains("これは**「補足」**です"))
        #expect(original.blocks == relaxed.blocks)
    }
}

extension CJKEmphasisTests {
    @Test("一行に同じ強調が数千個あっても各組を閉じ、原文にない文字を残さない", .timeLimit(.minutes(1)))
    func manyPairs() {
        let count = 4_000
        let source = String(repeating: "これは**「星図」**です。", count: count)
        #expect(
            MarkdownConverter.convert(source).body == "<p>"
                + String(repeating: "これは<strong>「星図」</strong>です。", count: count) + "</p>\n")
    }
}

extension CJKEmphasisTests {
    @Test("GFM の表・引用・定義リストでも強調の外側の構造を保つ")
    func containers() {
        let source = """
            | 列 |
            | --- |
            | これは**「表」**です |

            > これは**「引用」**です

            用語
            : これは*「定義」*です
            """
        let html = MarkdownConverter.convert(source).body
        #expect(html.contains("<td>これは<strong>「表」</strong>です</td>"))
        #expect(html.contains("<blockquote><p>これは<strong>「引用」</strong>です"))
        #expect(html.contains("<dd>これは<em>「定義」</em>です</dd>"))
    }
}

extension CJKEmphasisTests {
    @Test("閉じない和文強調でも定義のコロンとエスケープしたコロンを区別する")
    func unmatchedInDefinition() {
        let source = "用語\n: これは**「未完」です"
        #expect(MarkdownConverter.convert(source).body.contains("<dd>これは**「未完」です</dd>"))
        #expect(!MarkdownConverter.convert("用語\n\\: これは**「未完」です").body.contains("<dd>"))
    }
}

extension CJKEmphasisTests {
    @Test(
        "厳密モードで成立する区切りは緩和しても同じ組のまま読む",
        arguments: [
            ("これは**重要**。", "これは<strong>重要</strong>。"),
            ("（*注記*）", "（<em>注記</em>）"),
            ("「**重要**」", "「<strong>重要</strong>」"),
            ("**重要**（補足）", "<strong>重要</strong>（補足）"),
            ("です。**次に確認**してください", "です。<strong>次に確認</strong>してください"),
            ("**重要は**「次」です", "<strong>重要は</strong>「次」です"),
            ("未閉鎖*「例」と （*注記*）", "未閉鎖*「例」と （<em>注記</em>）"),
            ("「**甲**「次」**乙**」", "「<strong>甲</strong>「次」<strong>乙</strong>」"),
            ("（***注記***）", "（<em><strong>注記</strong></em>）"),
        ])
    func existingPairs(source: String, expected: String) {
        var strict = FormatReadingSettings()
        strict.document.cjkEmphasis = false
        let original = MarkdownConverter.convert(source, reading: strict).body
        #expect(original == "<p>" + expected + "</p>\n")
        #expect(MarkdownConverter.convert(source).body == original)
    }

    @Test(
        "和文の直前のバックスラッシュを保ち、連続した区切りでも参照を出力しない",
        arguments: [
            (#"これは\*は**「重要」**です"#, "これは*は<strong>「重要」</strong>です"),
            (#"円記号\は**「重要」**です"#, #"円記号\は<strong>「重要」</strong>です"#),
            (#"円記号\\は**「重要」**です"#, #"円記号\は<strong>「重要」</strong>です"#),
            (#"円記号\\\は***「重要」***です"#, #"円記号\\は<em><strong>「重要」</strong></em>です"#),
        ])
    func escapedNeighbor(source: String, expected: String) {
        #expect(MarkdownConverter.convert(source).body == "<p>" + expected + "</p>\n")
    }

    @Test("自動の見出しIDと目次リンクは和文強調の読み方によらず一致する")
    func automaticAnchor() {
        let source = "[TOC]\n\n## 今月の**「星図」**から"
        var strict = FormatReadingSettings()
        strict.document.cjkEmphasis = false
        for reading in [strict, FormatReadingSettings()] {
            let result = MarkdownConverter.convertWithSourceMap(source, reading: reading)
            #expect(result.fragment.body.contains("id=\"今月の星図から\""))
            #expect(result.fragment.body.contains("href=\"#今月の星図から\""))
            #expect(result.blocks.map(\.lines) == [[1], [3]])
        }
    }

    @Test(
        "引用とリストの継続行ではコードを保ち、本文だけの区切りを読む",
        arguments: [
            "> 引用\n> ", "- 項目\n  ", "> - 項目\n>   ", ">引用\n>    ", "-   項目\n ",
        ])
    func continuation(_ prefix: String) {
        let html = MarkdownConverter.convert(prefix + "前は**「本文」**です。`これは**「コード」**です`後は*「注記」*です").body
        #expect(html.contains("前は<strong>「本文」</strong>です。<code>これは**「コード」**です</code>後は<em>「注記」</em>です"))
    }
}

extension CJKEmphasisTests {
    @Test(
        "従来の強調と緩和が必要な強調を同じ段落の前後に置ける",
        arguments: [
            ("（*注記*）", "（<em>注記</em>）", "*"),
            ("「**重要**」", "「<strong>重要</strong>」", "**"),
            ("です。**次に確認**してください", "です。<strong>次に確認</strong>してください", "**"),
            ("**重要は**「次」です", "<strong>重要は</strong>「次」です", "**"),
        ])
    func alongsideExisting(source: String, html: String, marker: String) {
        let added = "次は" + marker + "「星図」" + marker + "です"
        let tag = marker == "*" ? "em" : "strong"
        let rendered = "次は<" + tag + ">「星図」</" + tag + ">です"
        #expect(MarkdownConverter.convert(source + added).body == "<p>" + html + rendered + "</p>\n")
        #expect(MarkdownConverter.convert(added + source).body == "<p>" + rendered + html + "</p>\n")
    }
}

extension CJKEmphasisTests {
    @Test("リストでコードが字下げの異なる次の行まで続いても、閉じた直後の本文を読む")
    func afterMultilineCode() {
        let source = "-   項目の `は**「内部」**です\n  続き`後は**「外部」**です"
        let html = MarkdownConverter.convert(source).body
        #expect(html.contains("<code>は**「内部」**です   続き</code>後は<strong>「外部」</strong>です"))
    }
}

extension CJKEmphasisTests {
    @Test("Org の段落・見出し・リスト項目の先頭と空白・読点の後ろで斜体を開ける", arguments: ["", "* ", "- ", "注: ", "注、"])
    func orgLeadingItalic(_ prefix: String) {
        let source = prefix + "/斜体/です"
        #expect(OrgConverter.convert(source).body.contains("<em>斜体</em>です"))
        #expect(OrgConverter.convert(source, cjkEmphasis: false).body.contains("/斜体/です"))
    }

    @Test(
        "パスに似た語を含む Org の斜体は、厳密な境界で成立した組を保つ",
        arguments: ["TCP/IP の話", "README.md を読む", "入力/出力の関係", "図版.svg を開く", "前半/後半", "通信は TCP/IP"])
    func orgStrictItalic(_ phrase: String) {
        let source = "これは /" + phrase + "/ です"
        let expected = "<p>これは <em>" + phrase + "</em> です</p>\n"
        #expect(OrgConverter.convert(source, cjkEmphasis: false).body == expected)
        #expect(OrgConverter.convert(source).body == expected)
    }

    @Test("閉じ記号に句点が続いても斜体を保ち、パスの途中のドットは閉じ記号にしない")
    func orgItalicBeforePeriod() {
        let source = "注: /入力/出力の関係/. /設定/.config/原稿"
        let expected = "<p>注: <em>入力/出力の関係</em>. /設定/.config/原稿</p>\n"
        #expect(OrgConverter.convert(source).body == expected)
    }

    @Test(
        "空白で並ぶ独立したパスは一組の斜体にせず、後続の斜体も保つ",
        arguments: ["/usr/local/bin /資料/原稿/", "/文書/年度/索引 /画像/写真/", "/opt/lib/ /集計/見本/"])
    func orgAdjacentPaths(_ paths: String) {
        #expect(OrgConverter.convert(paths).body == "<p>" + paths + "</p>\n")
        let suffix = " /通常/ と /TCP/IP の話/"
        #expect(OrgConverter.convert(paths + suffix).body == "<p>" + paths + " <em>通常</em> と <em>TCP/IP の話</em></p>\n")
    }

    @Test("単独のパスで後続の斜体を開かず、裸の URL の末尾で手前の斜体を閉じない")
    func orgPathBesideItalic() {
        let source = "/保存/原稿/初稿 /通常/ と /参照は https://example.org/ まで/"
        #expect(
            OrgConverter.convert(source).body == "<p>/保存/原稿/初稿 <em>通常</em> と <em>参照は https://example.org/ まで</em></p>\n"
        )
    }

    @Test("拡張子のない二階層の和文パスはファイルリンクで明示できる")
    func ambiguousOrgPath() {
        let source = "/資料/原稿 と [[file:/資料/原稿][原稿]]"
        #expect(OrgConverter.convert(source).body == "<p><em>資料</em>原稿 と <a href=\"/資料/原稿\">原稿</a></p>\n")
    }

    @Test(
        "Org は地名・時刻・識別子・パス・計算式の区切りをそのまま出す",
        arguments: [
            "東京/大阪/名古屋", "日時+場所+費用", "10時~12時~14時", "開始~休憩~終了", "条件=値=結果", "ユーザー_ID_一覧", "売上_2024_最終版",
            "/usr/local/bin", "/usr/資料", "/資料/重要/本文", "/資料/本文.org", "snake_case", "10*20*30",
        ])
    func orgSeparators(_ source: String) {
        #expect(OrgConverter.convert(source).body == "<p>" + source + "</p>\n")
        #expect(OrgConverter.convert(source, cjkEmphasis: false).body == "<p>" + source + "</p>\n")
    }

    @Test("Markdown の識別子は前後に緩和した強調があっても区切りを残す", arguments: ["ユーザー_ID_一覧", "売上_2024_最終版", "snake_case"])
    func markdownIdentifiers(_ name: String) {
        let source = "前は**「図」**です。" + name + "。次は*「表」*です"
        #expect(
            MarkdownConverter.convert(source).body == "<p>前は<strong>「図」</strong>です。" + name + "。次は<em>「表」</em>です</p>\n")
    }
}
