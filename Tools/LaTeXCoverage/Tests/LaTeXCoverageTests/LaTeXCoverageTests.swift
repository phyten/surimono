import Foundation
import Testing

@testable import LaTeXCoverageCore

struct LaTeXCoverageTests {
    private func withFolder(_ files: [String: String], check: (URL) throws -> Void) throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appending(path: "latex-coverage-" + UUID().uuidString)
        defer { try? manager.removeItem(at: folder) }
        for (name, text) in files {
            let url = folder.appending(path: name)
            try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        try check(folder)
    }

    @Test("主ファイルは文書クラスと本文の始まりを持つファイルで、入力するだけの入口のファイルは選ばない")
    func mainFile() throws {
        try withFolder([
            "main.tex": #"\input{latex/paper.tex}"#,
            "latex/paper.tex": #"\documentclass{article}\begin{document}Body\end{document}"#,
            "latex/figure.tex": #"\documentclass{standalone}"#,
            "notes.tex": "% \\documentclass{article}\n\\begin{document}",
        ]) { folder in
            #expect(Manuscripts.mainFile(in: folder) == .found("latex/paper.tex"))
        }
    }

    @Test("同じ条件の候補では大きい方を選ぶ")
    func largerMain() throws {
        try withFolder([
            "a.tex": #"\documentclass{article}\begin{document}A\end{document}"#,
            "b.tex": #"\documentclass{article}\begin{document}A longer body\end{document}"#,
        ]) { folder in
            #expect(Manuscripts.mainFile(in: folder) == .found("b.tex"))
        }
    }

    @Test("論文ごとの記録の manifest を読み、tex でない論文を除き、src の下のフォルダーを指す")
    func keyedManifest() throws {
        try withFolder([
            "manifest.json": #"""
            {"2601.00001": {"group": "math", "year": 2026, "main": "ms.tex", "status": "tex"},
             "2601.00002": {"group": "math", "year": 2026, "status": "pdfonly"}}
            """#,
            "src/2601.00001/ms.tex": "",
        ]) { folder in
            let papers = try Manuscripts.list(corpus: folder, manifest: nil)
            #expect(
                papers == [
                    Manuscript(id: "2601.00001", folder: "src/2601.00001", main: "ms.tex", group: "math", year: 2026)
                ])
        }
    }

    @Test("manifest がなければ主ファイルを持つフォルダーごとに 1 本の論文とする")
    func discovered() throws {
        try withFolder([
            "one/main.tex": #"\documentclass{article}\begin{document}\end{document}"#,
            "two/sub/paper.tex": #"\documentclass{article}\begin{document}\end{document}"#,
            "empty/readme.txt": "",
        ]) { folder in
            let papers = try Manuscripts.list(corpus: folder, manifest: nil)
            #expect(papers.map(\.id) == ["one", "two"])
            #expect(papers.map(\.main) == ["main.tex", "sub/paper.tex"])
        }
    }

    @Test("紙面の数え方: 論文のフォルダーの外の画像とない画像は見つからない画像、EPS は別に数える")
    func pageCounts() throws {
        try withFolder(["paper/fig.eps": "", "paper/fig.png": "", "outside.png": ""]) { folder in
            let paper = folder.appending(path: "paper")
            let body = #"""
                <img src="fig.png"><img src="fig.eps"><img src="missing.png"><img src="../outside.png">
                <img src="data:image/png;base64,AA"><span class="math-error">x</span>
                <div class="latex-unsupported" data-latex-picture data-issue="Figure 1 — tikz: option 3 is not drawn"></div>
                """#
            let counts = PageCounts(html: body, mainFolder: paper, paperFolder: paper)
            #expect(counts.imagesMissing == 2)
            #expect(counts.imagesEPS == 1)
            #expect(counts.formulasAsSource == 1)
            #expect(counts.frames == 1)
            #expect(counts.pictureReasons == ["Figure 1 — tikz: option 3 is not drawn"])
            #expect(PageCounts.reasonKey(counts.pictureReasons[0]) == "tikz: option N is not drawn")
        }
    }

    @Test("描けた図の中に控えとして入る代替の枠は、代替の理由として数えない")
    func drawnPictureFallbackIsNotANote() throws {
        try withFolder(["paper/main.tex": ""]) { folder in
            let paper = folder.appending(path: "paper")
            let body = #"""
                <span class="tikz-block" data-scene="{&quot;items&quot;:[]}"><span class="latex-unsupported" data-latex-picture data-issue="Figure 1 (TikZ)" data-source="x">Figure (TikZ)</span><template>a</template></span>
                <span class="latex-unsupported" data-latex-picture data-issue="Figure 2 (TikZ) — node" data-source="y">Figure (TikZ)</span>
                """#
            let counts = PageCounts(html: body, mainFolder: paper, paperFolder: paper)
            #expect(counts.pictureReasons == ["Figure 2 (TikZ) — node"])
            #expect(counts.picturesDrawn == 1)
        }
    }

    private func record(_ id: String, notes: [DocumentRecord.Diagnostic], outcome: DocumentRecord.Outcome = .ok)
        -> DocumentRecord
    {
        var record = DocumentRecord(id: id, main: "main.tex", outcome: outcome)
        record.diagnostics = notes
        return record
    }

    @Test("注記は名前・ファイル・数式・上限を 1 件ずつ数え、図の代わりの画像の注記は理由で 1 件にする")
    func notes() {
        var paper = record(
            "p",
            notes: [
                .init(kind: "unknownCommand", name: #"\affil"#), .init(kind: "unknownEnvironment", name: "algorithm"),
                .init(kind: "unreadFile", name: "refs.bib", detail: "refs.bib could not be read"),
                .init(kind: "fileNote", name: "Figure 2 — drawn from an image"),
                .init(kind: "formula", name: "$x$", cause: "parse"), .init(kind: "expansionLimit", name: "math"),
            ])
        paper.page.pictureReasons = ["Figure 2 — drawn from an image"]
        paper.page.imagesEPS = 2
        #expect(
            paper.noteKeys == [
                #"cmd:\affil"#, "env:algorithm", "file:bib", "math", "limit", "tikz:drawn from an image", "img:eps",
                "img:eps",
            ])
        #expect(record("t", notes: [.init(kind: "formula", name: "$x$")], outcome: .timeout).notes == 0)
    }

    @Test("解けない引用・参照は論文ごとに 1 件、出なかった表題は 1 件、出なかった表は 1 表ずつ注記に数える")
    func missingContentNotes() {
        var paper = record("p", notes: [])
        paper.page.citationsMissing = 35
        paper.page.titleMissing = true
        paper.page.tablesMissing = 2
        #expect(paper.noteKeys == ["unresolved:cite-or-ref", "title:missing", "table:missing", "table:missing"])
        // Runs written before these counts existed read as having none.
        var old = record("o", notes: [])
        old.page.titleMissing = nil
        old.page.tablesMissing = nil
        #expect(old.noteKeys.isEmpty)
    }

    @Test("原稿が表題を書いて紙面に表題がなければ欠け、コメントと逐語を除いた原稿の表の数より紙面の表が少なければその差を欠けとする")
    func missingContentCounts() {
        let source = #"""
            \documentclass{article}
            % \title{Commented out}
            \icmltitle{Shown}
            \begin{document}
            \begin{table}\begin{tabular}{ll}a&b\end{tabular}\end{table}
            \begin{deluxetable}{cc}\end{deluxetable}
            % \begin{tabular}{l}x\end{tabular}
            Text. % \begin{tabular}{l}trailing\end{tabular}
            \begin{verbatim}
            \begin{tabular}{l}shown as code\end{tabular}
            \end{verbatim}
            \end{document}
            """#
        #expect(PageCounts.missingContent(source: source, body: "<p>x</p>") == (true, 2))
        #expect(
            PageCounts.missingContent(
                source: source, body: #"<h1 class="latex-title latex-front-title">Shown</h1><table></table>"#)
                == (false, 1))
        #expect(
            PageCounts.missingContent(source: #"\documentclass{article}\begin{document}x\end{document}"#, body: "")
                == (false, 0))
    }

    @Test("集計は時間切れの論文を分母に残し、注記ゼロや 3 件以内には数えない")
    func summary() {
        let formula = DocumentRecord.Diagnostic(kind: "formula", name: "$x$", cause: "bound-refused", command: #"\ell"#)
        let records = [
            record("a", notes: []), record("b", notes: [formula, formula]),
            record("c", notes: Array(repeating: formula, count: 5)), record("d", notes: [], outcome: .timeout),
        ]
        let summary = CoverageSummary(records)
        #expect(summary.papers == 4)
        #expect(summary.zeroNotes == 1)
        #expect(summary.atMostThree == 2)
        #expect(summary.medianNotes == 2)
        #expect(summary.outcomes == ["ok": 3, "timeout": 1])
        #expect(summary.refusedMathCommands.first == .init(name: #"\ell"#, documents: 2, occurrences: 7))
        #expect(summary.formulaCauses.first?.name == "bound-refused")
    }

    @Test("比較は同じ論文の注記の増減と、終わり方の変化を挙げる")
    func comparison() {
        let note = DocumentRecord.Diagnostic(kind: "unknownCommand", name: #"\x"#)
        let before = [record("a", notes: [note, note]), record("b", notes: []), record("c", notes: [])]
        let after = [record("a", notes: [note]), record("b", notes: [note]), record("c", notes: [], outcome: .timeout)]
        let comparison = CoverageComparison(before: before, after: after)
        #expect(comparison.better.map(\.id) == ["a"])
        #expect(comparison.worse.map(\.id) == ["b"])
        #expect(comparison.outcomes == ["c: ok → timeout"])
        #expect(!comparison.formatsDiffer)
    }

    @Test("書き出した実行を読み直すと同じ記録になる")
    func roundTrip() throws {
        try withFolder([:]) { folder in
            let records = [
                record("b", notes: [.init(kind: "formula", name: "$y$", cause: "layout")]), record("a", notes: []),
            ]
            try CoverageFiles.write(records, to: folder)
            #expect(try CoverageFiles.read(folder) == records.sorted { $0.id < $1.id })
            let table = try String(contentsOf: folder.appending(path: "notes.csv"), encoding: .utf8)
            #expect(table.split(separator: "\n").map { $0.split(separator: ",")[2] } == ["notes", "0", "1"])
        }
    }

    @Test("manifest のフォルダーがコーパスの外を指せば、読む前に断る")
    func outsideFolder() throws {
        try withFolder([
            "corpus/manifest.json": #"[{"id":"escape","folder":"../outside","main":"main.tex"}]"#,
            "outside/main.tex": #"\documentclass{article}"#,
        ]) { folder in
            #expect(throws: ManuscriptError.outsideCorpus("escape")) {
                try Manuscripts.list(corpus: folder.appending(path: "corpus"), manifest: nil)
            }
        }
    }

    @Test("外を指すシンボリックリンクのフォルダーも断る")
    func outsideLink() throws {
        try withFolder(["corpus/inside/main.tex": "", "outside/main.tex": ""]) { folder in
            let corpus = folder.appending(path: "corpus")
            try FileManager.default.createSymbolicLink(
                at: corpus.appending(path: "link"), withDestinationURL: folder.appending(path: "outside"))
            let paper = Manuscript(id: "link", folder: "link", main: "main.tex")
            #expect(throws: ManuscriptError.outsideCorpus("link")) { try Manuscripts.root(of: paper, corpus: corpus) }
        }
    }

    @Test("コーパスそのものと、その中のフォルダーは読む範囲にできる")
    func insideFolders() throws {
        try withFolder(["corpus/sub/main.tex": "", "corpus-other/main.tex": ""]) { folder in
            let corpus = folder.appending(path: "corpus")
            let real = try #require(try? corpus.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath)
            #expect(try Manuscripts.root(of: Manuscript(id: "a", folder: ".", main: "x"), corpus: corpus) == real)
            #expect(
                try Manuscripts.root(of: Manuscript(id: "b", folder: "sub", main: "x"), corpus: corpus) == real + "/sub"
            )
            // A sibling whose name starts with the corpus's own name is still outside.
            #expect(throws: ManuscriptError.outsideCorpus("c")) {
                try Manuscripts.root(of: Manuscript(id: "c", folder: "../corpus-other", main: "x"), corpus: corpus)
            }
        }
    }

    @Test("候補が大きさの上限を超えれば、主ファイルの探索失敗として残す")
    func oversizedCandidate() throws {
        try withFolder([
            "paper/main.tex": #"\documentclass{article}\begin{document}"# + String(repeating: "x", count: 200)
        ]) { folder in
            let search = Manuscripts.mainFile(in: folder.appending(path: "paper"), maximumBytes: 64)
            #expect(search == .failed("main.tex is larger than 64 bytes"))
            let papers = try Manuscripts.list(corpus: folder, manifest: nil, maximumBytes: 64)
            #expect(papers.map(\.problem) == ["main.tex is larger than 64 bytes"])
        }
    }

    @Test("直下に本体があれば、サブフォルダーの単独の図より本体を 1 本の論文として選ぶ")
    func paperWithFigures() throws {
        try withFolder([
            "main.tex": #"\documentclass{article}\begin{document}Body\end{document}"#,
            "figures/plot.tex": #"\documentclass{standalone}\begin{document}"# + String(repeating: "x", count: 400)
                + #"\end{document}"#,
        ]) { folder in
            let papers = try Manuscripts.list(corpus: folder, manifest: nil)
            #expect(papers.map(\.folder) == ["."])
            #expect(papers.map(\.main) == ["main.tex"])
        }
    }

    @Test("指定した manifest がなければ、探して進まずに失敗する")
    func missingManifest() throws {
        try withFolder(["one/main.tex": #"\documentclass{article}"#]) { folder in
            let manifest = folder.appending(path: "absent.json")
            #expect(throws: ManuscriptError.missingManifest(manifest.path)) {
                try Manuscripts.list(corpus: folder, manifest: manifest)
            }
        }
    }

    @Test("比較は、主ファイルが違う論文と片方にしかない論文を、増減と分けて挙げる")
    func mismatchedPapers() {
        let note = DocumentRecord.Diagnostic(kind: "unknownCommand", name: #"\x"#)
        var changed = record("a", notes: [])
        changed.main = "sample.tex"
        let before = [record("a", notes: [note, note]), record("b", notes: [])]
        let after = [changed, record("c", notes: [])]
        let comparison = CoverageComparison(before: before, after: after)
        #expect(comparison.better.isEmpty)
        #expect(comparison.mismatched == ["a: main.tex → sample.tex"])
        #expect(comparison.onlyBefore == ["b"])
        #expect(comparison.onlyAfter == ["c"])
    }

    @Test("文字どおりの % を含む画像の名前を二重に復号しない")
    func percentInImageName() throws {
        try withFolder(["paper/file%20name.png": ""]) { folder in
            let paper = folder.appending(path: "paper")
            let counts = PageCounts(html: #"<img src="file%2520name.png">"#, mainFolder: paper, paperFolder: paper)
            #expect(counts.imagesMissing == 0)
        }
    }

    @Test("並列数と時間の上限に使えない値を断る")
    func invalidSettings() throws {
        for (jobs, timeout) in [(0, 60.0), (-1, 60), (2, 0), (2, -5), (2, .infinity), (2, .nan)] {
            #expect(throws: RunSettings.Invalid.self) { try RunSettings(jobs: jobs, timeout: timeout) }
        }
        #expect(try RunSettings(jobs: 1, timeout: 0.5).jobs == 1)
    }

    @Test("読み取りの方針が違う実行どうしは、比べられないと示す")
    func differentPolicies() throws {
        try withFolder([:]) { folder in
            let one = folder.appending(path: "one")
            let two = folder.appending(path: "two")
            try CoverageFiles.write([record("a", notes: [])], to: one, run: RunInfo(readPolicy: "paper-folder"))
            try CoverageFiles.write([record("a", notes: [])], to: two, run: RunInfo(readPolicy: "main-folder"))
            #expect(try CoverageFiles.readInfo(one)?.readPolicy == "paper-folder")
            let comparison = CoverageComparison(
                before: try CoverageFiles.read(one), after: try CoverageFiles.read(two),
                beforeRun: try CoverageFiles.readInfo(one), afterRun: try CoverageFiles.readInfo(two))
            #expect(comparison.policiesDiffer)
            #expect(comparison.markdown.contains("read with different policies"))
        }
    }

    @Test("自動で読む manifest がコーパスの外を指すシンボリックリンクなら、読まずに断る")
    func autoManifestLink() throws {
        try withFolder([
            "corpus/one/main.tex": #"\documentclass{article}"#,
            "outside.json": #"[{"id":"x","folder":"one","main":"main.tex"}]"#,
        ]) { folder in
            let corpus = folder.appending(path: "corpus")
            try FileManager.default.createSymbolicLink(
                at: corpus.appending(path: "manifest.json"), withDestinationURL: folder.appending(path: "outside.json"))
            #expect(throws: (any Error).self) { try Manuscripts.list(corpus: corpus, manifest: nil) }
        }
    }

    @Test("直下の本体が上限を超えれば、サブフォルダーの図を別の論文にせず、探索失敗の 1 本として残す")
    func oversizedOwnMain() throws {
        try withFolder([
            "main.tex": #"\documentclass{article}\begin{document}"# + String(repeating: "x", count: 200),
            "figures/plot.tex": #"\documentclass{standalone}\begin{document}\end{document}"#,
        ]) { folder in
            let papers = try Manuscripts.list(corpus: folder, manifest: nil, maximumBytes: 120)
            #expect(papers.map(\.folder) == ["."])
            #expect(papers.map(\.problem) == ["main.tex is larger than 120 bytes"])
        }
    }

    @Test("CRLF の原稿でも、先頭のコメントの後の文書クラスを見つける")
    func crlfMain() throws {
        try withFolder(["main.tex": "% A comment\r\n\\documentclass{article}\r\n\\begin{document}\r\n"]) { folder in
            #expect(Manuscripts.mainFile(in: folder) == .found("main.tex"))
        }
    }

    @Test("同じ ID が 2 度ある実行では、その論文を増減に数えず、重ねて挙げる")
    func duplicateIDs() {
        let note = DocumentRecord.Diagnostic(kind: "unknownCommand", name: #"\x"#)
        let before = [record("a", notes: [note, note]), record("a", notes: [])]
        let after = [record("a", notes: [])]
        let comparison = CoverageComparison(before: before, after: after)
        #expect(comparison.duplicated == ["a"])
        #expect(comparison.better.isEmpty)
    }

    @Test("方針の違う実行どうしは、増減も差の表も出さない")
    func noDifferenceAcrossPolicies() {
        let note = DocumentRecord.Diagnostic(kind: "unknownCommand", name: #"\x"#)
        let comparison = CoverageComparison(
            before: [record("a", notes: [note])], after: [record("a", notes: [])],
            beforeRun: RunInfo(readPolicy: "paper-folder"), afterRun: RunInfo(readPolicy: "main-folder"))
        #expect(comparison.better.isEmpty)
        #expect(!comparison.markdown.contains("| change |"))
    }

    @Test("同じ ID でも論文のフォルダーが違えば、別の原稿として比べない")
    func differentFolders() {
        var old = record("a", notes: [])
        old.folder = "src/a"
        var new = record("a", notes: [])
        new.folder = "src/b"
        let comparison = CoverageComparison(before: [old], after: [new])
        #expect(comparison.mismatched == ["a: src/a/main.tex → src/b/main.tex"])
    }

    @Test("出力先はコーパスの中と基準の実行を指せず、ID の違う論文は記録の名前も違う")
    func outputPlaces() throws {
        try withFolder(["corpus/p/main.tex": "", "runs/base/documents.jsonl": ""]) { folder in
            let corpus = folder.appending(path: "corpus")
            let base = folder.appending(path: "runs/base")
            #expect(throws: RunPaths.Refused.self) {
                try RunPaths.check(out: corpus.appending(path: "out"), corpus: corpus, baseline: nil)
            }
            #expect(throws: RunPaths.Refused.self) { try RunPaths.check(out: base, corpus: corpus, baseline: base) }
            #expect(throws: RunPaths.Refused.self) {
                try RunPaths.check(out: base, corpus: corpus, baseline: base.appending(path: "documents.jsonl"))
            }
            try RunPaths.check(out: folder.appending(path: "runs/new"), corpus: corpus, baseline: base)
        }
        #expect(RunPaths.pageName("a/b") != RunPaths.pageName("a_b"))
    }

    @Test("読み取りの上限を渡された添えるファイルは、上限より大きければ読まない")
    func companionLimit() throws {
        try withFolder(["paper/mymacros.sty": String(repeating: "x", count: 100)]) { folder in
            let real = try #require(realpath(folder.appending(path: "paper").path, nil))
            defer { free(real) }
            let root = String(cString: real)
            let url = folder.appending(path: "paper/mymacros.sty")
            #expect(Manuscripts.companion(url, root: root, limit: 99) == nil)
            #expect(Manuscripts.companion(url, root: root, limit: 100)?.count == 100)
            #expect(Manuscripts.companion(url, root: root)?.count == 100)
        }
    }
}
