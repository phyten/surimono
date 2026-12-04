import Testing

@testable import SurimonoCore

struct UnifiedDiffTests {
    @Test("結合文字で変更記号が変わらず、Git見出しでは空白を含む同一パスを丸ごと残す")
    func matchesASCIIAndUnambiguousMetadataPaths() {
        let patch =
            "diff --git a/x b/y b/x b/y\nold mode 100644\nnew mode 100755\n"
            + "@@ -1 +1 @@\n-\u{0301}a\n+b"
        let diff = UnifiedDiff(patch)
        #expect(diff.rows[5] == .init(old: 1, new: nil))
        #expect(diff.rows[6] == .init(old: nil, new: 1))
        #expect(diff.sections.first?.title == "x b/y")
    }

    @Test("空白を省いたコンテキスト行も数え、本文のないGit差分も目次に残す")
    func handlesEmptyContextAndGitMetadata() {
        let patch =
            "diff --git a/old.txt b/new.txt\nrename from old.txt\nrename to new.txt\n"
            + "diff --git a/code.txt b/code.txt\n@@ -1,2 +1,2 @@\n\n-old\n+new"
        let diff = UnifiedDiff(patch)
        #expect(diff.rows[6] == .init(old: 1, new: 1))
        #expect(diff.rows[7] == .init(old: 2, new: nil))
        #expect(diff.rows[8] == .init(old: nil, new: 2))
        #expect(diff.sections.filter { $0.level == 1 }.map(\.title) == ["new.txt", "code.txt"])
    }

    @Test("本文のUnicode区切り文字はパッチの行を分割しない")
    func usesOnlyPhysicalPatchLines() {
        let patch = "@@ -7,2 +9,2 @@\n line\u{2028}separator\u{0085}as text\n-older\n+newer"
        let diff = UnifiedDiff(patch)
        #expect(diff.rows[2] == .init(old: 7, new: 9))
        #expect(diff.rows[3] == .init(old: 8, new: nil))
        #expect(diff.rows[4] == .init(old: nil, new: 10))
    }

    @Test("長いハンク見出しでも番号を読み、本文が高密度なら紙面の装飾だけを省く")
    func boundsOnlyDecorations() {
        let heading = "@@ -29 +52 @@ " + String(repeating: "description ", count: 320)
        let long = UnifiedDiff(heading + "\n-old\n+new\n@@ -36 +59 @@ next\n-a\n+b")
        #expect(long.rows[2] == .init(old: 29, new: nil))
        #expect(long.rows[6] == .init(old: nil, new: 59))
        #expect(long.sections.map(\.line) == [1, 4])
        let dense = "@@ -0,0 +1,65000 @@\n" + String(repeating: "+\n", count: 65_000)
        let limited = UnifiedDiff(dense)
        #expect(limited.rows.isEmpty)
        #expect(limited.sections.map(\.line) == [1])
    }

    @Test("次・前は同じ紙面でも別々の変更へ進み、ファイル行と座標のない項目を飛ばす")
    func stepsBetweenMeasuredChanges() {
        let entries: [OutlineEntry] = [
            .init(level: 1, title: "One", pageIndex: 0, topFraction: 0.05),
            .init(level: 2, title: "First", pageIndex: 0, topFraction: 0.3),
            .init(level: 2, title: "Unmeasured", pageIndex: nil),
            .init(level: 1, title: "Two", pageIndex: 0, topFraction: 0.5),
            .init(level: 2, title: "Second", pageIndex: 0, topFraction: 0.6),
        ]
        #expect(DiffChangeNavigation.next(in: entries, from: nil, forward: true) == 1)
        #expect(DiffChangeNavigation.next(in: entries, from: 1, forward: true) == 4)
        #expect(DiffChangeNavigation.next(in: entries, from: 4, forward: false) == 1)
        #expect(DiffChangeNavigation.next(in: entries, from: 4, forward: true) == nil)
    }

    @Test("紙面の差分は元の行を変えず、旧・新の番号と別の目次アンカーを付ける")
    func marksPrintedDiffRows() {
        let patch = "--- a/main.swift\n+++ b/main.swift\n@@ -21 +42 @@\n-before\n+after"
        let fragment = PlainTextConverter.convert(patch, fileName: "example.patch")
        let theme = PrintTheme(id: "test", name: "Test", css: "body { font-size: 12pt; }")
        let page = HTMLDocumentBuilder.build(fragment: fragment, format: .plainText, theme: theme)
        #expect(page.contains(#"data-diff-old="21""#))
        #expect(page.contains(#"data-diff-new="42""#))
        #expect(page.contains(#"id="surimono-diff-1""#))
        #expect(page.contains(#"id="surimono-diff-3""#))
        #expect(page.contains("-before"))
        #expect(page.contains("+after"))
    }

    @Test("差分は前後の行番号を別々に保ち、ファイルと変更の見出しは原稿の行に対応する")
    func tracksUnifiedRowsAndSections() {
        let patch = """
            diff --git a/main.swift b/main.swift
            index 1234567..456789a 100644
            --- a/main.swift
            +++ b/main.swift
            @@ -21,3 +21,4 @@ func run()
             before
            -old one
            -old two
            +new one
            +new two
            +new three
            \\ No newline at end of file
            """
        let diff = UnifiedDiff(patch)
        #expect(diff.rows[6] == .init(old: 21, new: 21))
        #expect(diff.rows[7] == .init(old: 22, new: nil))
        #expect(diff.rows[8] == .init(old: 23, new: nil))
        #expect(diff.rows[9] == .init(old: nil, new: 22))
        #expect(diff.rows[11] == .init(old: nil, new: 24))
        #expect(diff.rows[12] == nil)
        #expect(diff.sections.map(\.line) == [1, 5])
        #expect(diff.sections.map(\.level) == [1, 2])
        #expect(diff.sections.first?.title == "main.swift")
    }

    @Test("0行からの追加と、行数省略の削除を別々のファイルとして扱う")
    func handlesZeroAndSingleLines() {
        let patch = """
            --- /dev/null
            +++ b/new.txt
            @@ -0,0 +1,2 @@
            +new line
            +again
            --- a/old.txt
            +++ /dev/null
            @@ -4 +0,0 @@
            -last line
            """
        let diff = UnifiedDiff(patch)
        #expect(diff.rows[4] == .init(old: nil, new: 1))
        #expect(diff.rows[5] == .init(old: nil, new: 2))
        #expect(diff.rows[9] == .init(old: 4, new: nil))
        #expect(diff.sections.filter { $0.level == 1 }.map(\.title) == ["new.txt", "old.txt"])
    }

    @Test("巨大な範囲・複合差分には行番号を捏造せず、次の通常変更を読める")
    func ignoresUnsupportedRanges() {
        let patch = """
            @@ -9223372036854775807,2 +1,2 @@
             not a bounded range
            @@@ -1,1 -5,1 +1,1 @@@
             not a unified range
            @@ -11 +13 @@
             valid
            """
        let diff = UnifiedDiff(patch)
        #expect(diff.rows[2] == nil)
        #expect(diff.rows[4] == nil)
        #expect(diff.rows[6] == .init(old: 11, new: 13))
    }
}
