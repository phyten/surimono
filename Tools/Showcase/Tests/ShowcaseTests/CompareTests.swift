import CoreGraphics
import Foundation
import Testing

@testable import Showcase

private func step(_ statuses: Status...) -> Step {
    Step(status: statuses.last ?? .ok, attempts: statuses.map { Attempt(status: $0, seconds: 1) })
}

private func result(_ id: String = "D1", window: Step = step(.ok), reading: Step = step(.ok)) -> DocumentResult {
    DocumentResult(id: id, path: id + ".md", window: window, reading: reading)
}

private func record(_ name: String, _ purpose: RunRecord.Purpose = .normal, started: String) -> RunRecord {
    RunRecord(
        set: .set1, run: name, purpose: purpose, ref: nil, commit: "c", dirty: false, appVersion: "1", macOS: "27",
        source: "/s", started: started, finished: nil, documents: [])
}

@Test("比べる run は最新の通常 run、相手はそれより前の最新の run")
func runResolution() throws {
    let records = [
        record("a", started: "2026-12-01T01:00:00Z"),
        record("ref-v1-macos27", .reference, started: "2026-12-01T02:00:00Z"),
        record("b", started: "2026-12-01T03:00:00Z"),
    ]
    let (current, previous) = try resolveRuns(records, run: nil, against: nil, ref: nil, macOSMajor: 27)
    #expect(current.run == "b")
    #expect(previous?.run == "ref-v1-macos27")
    #expect(try resolveRuns(records, run: nil, against: "a", ref: nil, macOSMajor: 27).previous?.run == "a")
    #expect(
        try resolveRuns(records, run: nil, against: nil, ref: "v1", macOSMajor: 27).previous?.run == "ref-v1-macos27")
    #expect(try resolveRuns(records, run: "a", against: nil, ref: nil, macOSMajor: 27).previous == nil)
    let imported = record("import-old", .imported, started: "2026-12-01T02:30:00Z")
    #expect(
        try resolveRuns(records + [imported], run: nil, against: nil, ref: nil, macOSMajor: 27).previous?.run
            == "ref-v1-macos27")
    #expect(throws: ShowcaseError.self) { try resolveRuns(records, run: nil, against: nil, ref: "v2", macOSMajor: 27) }
    #expect(throws: ShowcaseError.self) { try resolveRuns([], run: nil, against: nil, ref: nil, macOSMajor: 27) }
}

@Test("参照 run の名前はタグと macOS のメジャー版から作り、安全でない文字を置き換える")
func referenceName() {
    #expect(referenceRunName(ref: "v0.70.0", macOSMajor: 27) == "ref-v0.70.0-macos27")
    #expect(referenceRunName(ref: "origin/master", macOSMajor: 15) == "ref-origin_master-macos15")
}

@Test("成功していた文書が失敗すれば悪化、失敗が続けば失敗、再試行で通れば不安定、失敗から成功なら直った")
func verdicts() {
    let ok = result()
    func v(_ before: DocumentResult?, _ after: DocumentResult, changed: Bool = false) -> Verdict {
        verdict(
            before: before, after: after, pagesDiffer: changed, textDiffers: false, imagesDiffer: false,
            windowDiffers: false)
    }
    #expect(v(ok, result(reading: step(.timeout, .timeout))) == .regressed)
    #expect(v(result(reading: step(.crash)), result(reading: step(.crash, .crash))) == .failing)
    #expect(v(ok, result(window: step(.crash, .ok))) == .flaky)
    #expect(v(result(window: step(.timeout)), ok) == .fixed)
    #expect(v(ok, ok, changed: true) == .changed)
    #expect(v(ok, ok) == .unchanged)
    #expect(v(nil, ok) == .noReference)
    #expect(v(nil, result(reading: step(.timeout, .timeout))) == .failing)
    #expect(v(nil, result(window: step(.crash, .ok))) == .flaky)
}

@Test("終了コードは差なし 0、差・失敗・相手のない文書があれば 1、記録と合わない出力は 2、何も比べられなければ 3")
func exitCodes() {
    func doc(_ verdict: Verdict) -> DocumentComparison {
        DocumentComparison(
            id: "x", path: "x", verdict: verdict, window: StepPair(before: .ok, after: .ok),
            reading: StepPair(before: .ok, after: .ok), secondsAfter: 1)
    }
    #expect(exitCode([doc(.unchanged)]) == 0)
    #expect(exitCode([doc(.unchanged), doc(.noReference)]) == 1)
    var broken = doc(.unchanged)
    broken.artifactErrors = ["after: window.png is empty"]
    #expect(exitCode([doc(.changed), broken]) == 2)
    #expect(exitCode([doc(.unchanged), doc(.failing)]) == 1)
    #expect(exitCode([doc(.changed)]) == 1)
    #expect(exitCode([doc(.noReference)]) == 3)
    #expect(exitCode([]) == 3)
}

@Test("一覧は悪化・失敗を先に、同じ判定では変化の大きい順に並べる")
func ordering() {
    func doc(_ id: String, _ verdict: Verdict, pages: Int) -> DocumentComparison {
        var d = DocumentComparison(
            id: id, path: id, verdict: verdict, window: StepPair(before: .ok, after: .ok),
            reading: StepPair(before: .ok, after: .ok), secondsAfter: 1)
        d.changedPages = Array(repeating: PageChange(before: 1, after: 1, ratio: 0.1, sizeChanged: false), count: pages)
        return d
    }
    let sorted = ordered([
        doc("u", .unchanged, pages: 0), doc("c1", .changed, pages: 1), doc("r", .regressed, pages: 0),
        doc("c3", .changed, pages: 3), doc("f", .failing, pages: 0),
    ])
    #expect(sorted.map(\.id) == ["r", "f", "c3", "c1", "u"])
}

@Test("本文の差は行の追加と削除を数え、改行位置だけの違いを見分ける")
func textDiff() throws {
    #expect(compareText(["a b\nc"], ["a  b\n c "]) == nil)
    let wrapped = try #require(compareText(["one two three\nfour"], ["one two\nthree four"]))
    #expect(wrapped.layoutOnly)
    let edited = try #require(compareText(["alpha\nbeta\ngamma"], ["alpha\ngamma\ndelta"]))
    #expect(!edited.layoutOnly)
    #expect(edited.inserted == 1 && edited.removed == 1)
    #expect(edited.insertedSample == ["delta"] && edited.removedSample == ["beta"])
}

@Test("画素の差は許容値を超えた画素だけを数え、大きさの違いも報告する")
func pixels() throws {
    let white = try Raster(width: 4, height: 2, bytes: .init(repeating: 255, count: 32))
    var b = white
    b.bytes[0] = 240  // within tolerance
    b.bytes[4] = 0  // one changed pixel
    let (diff, overlay) = try diffPixels(white, b, channel: 24)
    #expect(diff.different == 1)
    #expect(diff.ratio == 1.0 / 8)
    #expect(!diff.sizeChanged)
    #expect(overlay.bytes[4] == 230 && overlay.bytes[5] == 30)
    let tall = try Raster(width: 4, height: 3, bytes: .init(repeating: 255, count: 48))
    #expect(try diffPixels(white, tall).0.sizeChanged)
}

@Test("クラッシュレポートのヘッダーと本体からバンドル ID・pid・例外を読む")
func crashReport() {
    let text = #"""
        {"app_name":"Surimono","bundleID":"app.surimono.Surimono.debug"}
        {"pid": 41826, "exception": {"type": "EXC_BAD_ACCESS", "signal": "SIGBUS"}}
        """#
    #expect(
        CrashReportInfo.parse(text)
            == CrashReportInfo(bundleID: "app.surimono.Surimono.debug", pid: 41826, exception: "EXC_BAD_ACCESS SIGBUS"))
    #expect(CrashReportInfo.parse("not a report") == nil)
}

@Test("2026-11 の撮影フォルダーの名前と、初回と再試行の log.csv を試行の順に読み替える")
func legacy() {
    let doc = ShowcaseDocument(id: "MD12", path: "01_Markdown/12_x.md")
    #expect(legacyStem(.set1, doc) == "01_Markdown__12_x.md")
    #expect(legacyStem(.set2, doc) == "MD12__01_Markdown__12_x.md")
    let rows = legacySteps(
        first: "01/a.md,ok,4.3,timeout,180.2\nMD01,01/b.md,crash,3,nothing-written,2\n",
        retry: "01/a.md,ok,4.1,ok,2.5\n")
    let a = rows["01/a.md"]
    #expect(a?.window.attempts.map(\.status) == [.ok, .ok])
    #expect(a?.reading.attempts.map(\.status) == [.timeout, .ok])
    #expect(a?.reading.status == .ok && a?.reading.flaky == true)
    #expect(a?.reading.attempts.first?.seconds == 180.2)
    #expect(rows["MD01"]?.window.status == .crash && rows["MD01"]?.reading.status == .failed)
}

/// A PDF with one page per entry of `pages`; each page draws its text as dark bars and an image when asked.
private func makePDF(_ url: URL, pages: [(text: String, image: Bool)]) throws {
    var box = CGRect(x: 0, y: 0, width: 200, height: 280)
    let ctx = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
    for page in pages {
        ctx.beginPDFPage(nil)
        for (i, scalar) in page.text.unicodeScalars.enumerated() {
            ctx.setFillColor(gray: 0, alpha: 1)
            ctx.fill(
                CGRect(
                    x: 10 + Double(i % 18) * 10, y: 250 - Double(i / 18) * 12, width: Double(scalar.value % 7) + 2,
                    height: 8))
        }
        if page.image {
            let pixels = try Imaging.draw(4, 4) {
                $0.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
                $0.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
            }
            let provider = try #require(CGDataProvider(data: Data(pixels.bytes) as CFData))
            let image = try #require(
                CGImage(
                    width: 4, height: 4, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 16,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: Imaging.info),
                    provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
            ctx.draw(image, in: CGRect(x: 20, y: 20, width: 80, height: 80))
        }
        ctx.endPDFPage()
    }
    ctx.closePDF()
}

@Test("PDF の頁数と頁ごとの画像の数を数える")
func pdfFacts() throws {
    let folder = try scratchFolder()
    defer { try? fm.removeItem(at: folder) }
    let url = folder.appendingPathComponent("a.pdf")
    try makePDF(url, pages: [("abc", true), ("def", false)])
    let facts = try ReadingPDF(url).facts()
    #expect(facts.pageCount == 2)
    #expect(facts.pages.map(\.images) == [1, 0])
    #expect(facts.pages[0].width == 200 && facts.pages[0].height == 280)
}

@Test("頁が増えて中身が変わった文書を変化ありにし、変わった頁の前後と差の画像を書く")
func documentComparison() throws {
    let folder = try scratchFolder()
    defer { try? fm.removeItem(at: folder) }
    let before = folder.appendingPathComponent("before/docs/D1")
    let after = folder.appendingPathComponent("after/docs/D1")
    try fm.createDirectory(at: before, withIntermediateDirectories: true)
    try fm.createDirectory(at: after, withIntermediateDirectories: true)
    try makePDF(before.appendingPathComponent("reading.pdf"), pages: [("same page", false), ("old text", false)])
    try makePDF(
        after.appendingPathComponent("reading.pdf"),
        pages: [("same page", false), ("a much longer new text here", true), ("extra", false)])
    var a = result()
    a.facts = try ReadingPDF(before.appendingPathComponent("reading.pdf")).facts()
    var b = result()
    b.facts = try ReadingPDF(after.appendingPathComponent("reading.pdf")).facts()
    let report = folder.appendingPathComponent("report")
    let comparison = compareDocument(
        before: a, beforeFolder: before, after: b, afterFolder: after, reportFolder: report, thresholds: Thresholds())
    #expect(comparison.verdict == .changed)
    #expect(comparison.pagesBefore == 2 && comparison.pagesAfter == 3)
    #expect(comparison.imagesBefore == 0 && comparison.imagesAfter == 1)
    #expect(comparison.changedPages.map(\.after) == [2, 3])
    #expect(comparison.changedPages.map(\.before) == [2, nil])
    let first = try #require(comparison.changedPages.first)
    for image in [first.beforeImage, first.afterImage, first.diffImage] {
        #expect(fm.fileExists(atPath: report.appendingPathComponent(try #require(image)).path))
    }
    let same = compareDocument(
        before: a, beforeFolder: before, after: a, afterFolder: before, reportFolder: report, thresholds: Thresholds())
    #expect(same.verdict == .unchanged)
    #expect(same.changedPages.isEmpty)
}

@Test("レポートは現在の run のクラッシュとタイムアウトを、判定が変わらなくても挙げる")
func reportListsFailures() {
    var current = record("now", started: "2")
    current.documents = [
        result("A", window: step(.timeout, .crash)), result("B", window: step(.timeout, .ok)), result("C"),
    ]
    let comparisons = current.documents.map { doc in
        DocumentComparison(
            id: doc.id, path: doc.path, verdict: doc.id == "A" ? .failing : doc.id == "B" ? .flaky : .unchanged,
            window: StepPair(before: doc.window.status, after: doc.window.status),
            reading: StepPair(before: doc.reading.status, after: doc.reading.status), secondsAfter: 1)
    }
    let report = makeReport(
        set: .set1, current: current, against: record("then", started: "1"), thresholds: Thresholds(),
        comparisons: comparisons)
    #expect(report.crashes == ["A"])
    #expect(report.timeouts == ["A", "B"])
    #expect(report.exitCode == 1)
    #expect(report.documents.map(\.id) == ["A", "B", "C"])
    let html = reportHTML(report, sourceRoot: "/src")
    #expect(html.contains("クラッシュ 1 件"))
    #expect(html.contains("タイムアウト 2 件"))
}

/// A run folder for one document with a valid window image and reading PDF.
private func writeOutputs(_ folder: URL, pages: [(text: String, image: Bool)] = [("text", false)]) throws {
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    try makePDF(folder.appendingPathComponent("reading.pdf"), pages: pages)
    try Imaging.save(try Imaging.draw(20, 10) { _ in }, folder.appendingPathComponent("window.png"))
}

@Test("古い撮影を取り込むと初回のタイムアウトが残り、比較では不安定として終了コード 1 になる")
func legacyImportToReport() throws {
    let folder = try scratchFolder()
    defer { try? fm.removeItem(at: folder) }
    let old = folder.appendingPathComponent("old")
    try write(Data("SM-1,01/a.md,timeout,120,ok,2\n".utf8), old.appendingPathComponent("log.csv"))
    try write(Data("SM-1,01/a.md,ok,3,ok,2\n".utf8), old.appendingPathComponent("log-retry.csv"))
    try fm.createDirectory(at: old.appendingPathComponent("pdf"), withIntermediateDirectories: true)
    try makePDF(old.appendingPathComponent("pdf/SM-1__01__a.md.pdf"), pages: [("x", false)])
    try fm.createDirectory(at: old.appendingPathComponent("shots"), withIntermediateDirectories: true)
    try Imaging.save(try Imaging.draw(20, 10) { _ in }, old.appendingPathComponent("shots/SM-1__01__a.md.png"))
    let corpus = Corpus(set: .set2, source: folder, documents: [ShowcaseDocument(id: "SM-1", path: "01/a.md")])
    let imported = try importLegacy(corpus: corpus, from: old, into: folder.appendingPathComponent("run"), name: "old")
    let doc = try #require(imported.documents.first)
    #expect(doc.window.attempts.map(\.status) == [.timeout, .ok])
    var current = imported
    current.run = "now"
    let comparison = compareDocument(
        before: nil, beforeFolder: nil, after: doc, afterFolder: folder.appendingPathComponent("run/docs/SM-1"),
        reportFolder: folder.appendingPathComponent("report"), thresholds: Thresholds())
    #expect(comparison.verdict == .flaky)
    let report = makeReport(
        set: .set2, current: current, against: nil, thresholds: Thresholds(), comparisons: [comparison])
    #expect(report.timeouts == ["SM-1"])
    #expect(report.exitCode == 1)
}

@Test("成功と記録された出力が消えているか読めなければ、ほかに差がなくてもツールの誤り（2）にする")
func missingArtifacts() throws {
    let folder = try scratchFolder()
    defer { try? fm.removeItem(at: folder) }
    let before = folder.appendingPathComponent("before")
    let after = folder.appendingPathComponent("after")
    try writeOutputs(before)
    try writeOutputs(after)
    try Data().write(to: after.appendingPathComponent("window.png"))
    let comparison = compareDocument(
        before: result(), beforeFolder: before, after: result(), afterFolder: after,
        reportFolder: folder.appendingPathComponent("report"), thresholds: Thresholds())
    #expect(comparison.artifactErrors == ["after: window.png is empty"])
    let report = makeReport(
        set: .set1, current: record("now", started: "2"), against: record("then", started: "1"),
        thresholds: Thresholds(), comparisons: [comparison])
    #expect(report.artifactErrors == ["D1"])
    #expect(report.exitCode == 2)
}

@Test("相手の run にない文書が今回タイムアウトしていれば、ほかが一致していても終了コード 1 にする")
func unmatchedFailure() throws {
    let folder = try scratchFolder()
    defer { try? fm.removeItem(at: folder) }
    try writeOutputs(folder.appendingPathComponent("a"))
    try writeOutputs(folder.appendingPathComponent("b"))
    let same = compareDocument(
        before: result("A"), beforeFolder: folder.appendingPathComponent("a"), after: result("A"),
        afterFolder: folder.appendingPathComponent("a"), reportFolder: folder.appendingPathComponent("r"),
        thresholds: Thresholds())
    let hung = compareDocument(
        before: nil, beforeFolder: nil, after: result("B", reading: step(.timeout, .timeout)),
        afterFolder: folder.appendingPathComponent("b"), reportFolder: folder.appendingPathComponent("r"),
        thresholds: Thresholds())
    #expect(same.verdict == .unchanged)
    #expect(hung.verdict == .failing)
    var current = record("now", started: "2")
    current.documents = [result("A"), result("B", reading: step(.timeout, .timeout))]
    let report = makeReport(
        set: .set1, current: current, against: record("then", started: "1"), thresholds: Thresholds(),
        comparisons: [same, hung])
    #expect(report.exitCode == 1)
    #expect(report.timeouts == ["B"])
}

@Test("起動は、異常終了・出力なし・壊れた出力・期限・タイムアウト・クラッシュのどれもなければ成功にする")
func launchClassification() {
    func c(_ o: LaunchObservation) -> Status { classify(o, limit: 120, output: "window.png").0 }
    #expect(c(LaunchObservation(openStatus: 0)) == .ok)
    #expect(c(LaunchObservation(openStatus: 0, outputProblem: "no window.png was written")) == .failed)
    #expect(c(LaunchObservation(openStatus: 1)) == .failed)
    #expect(c(LaunchObservation(openStatus: 0, outputProblem: "window.png is empty")) == .failed)
    #expect(c(LaunchObservation(readiness: "issue: cannot open", openStatus: 0)) == .failed)
    #expect(c(LaunchObservation(readiness: "deadline: Typesetting", openStatus: 0)) == .timeout)
    #expect(c(LaunchObservation(timedOut: true, readiness: "Typesetting")) == .timeout)
    #expect(c(LaunchObservation(openStatus: 0, crashed: true)) == .crash)
    #expect(
        classify(LaunchObservation(openStatus: 0, crashed: true), limit: 120, output: "a.png").1
            == "crashed after writing a.png")
    #expect(c(LaunchObservation(timedOut: true, crashed: true)) == .crash)
}

@Test("出力は空でなく、画像か頁のある PDF として読めるときだけ使える")
func outputs() throws {
    let folder = try scratchFolder()
    defer { try? fm.removeItem(at: folder) }
    try writeOutputs(folder)
    #expect(outputProblem(folder.appendingPathComponent("window.png")) == nil)
    #expect(outputProblem(folder.appendingPathComponent("reading.pdf")) == nil)
    #expect(outputProblem(folder.appendingPathComponent("missing.png")) == "no missing.png was written")
    try Data("not a png".utf8).write(to: folder.appendingPathComponent("bad.png"))
    #expect(outputProblem(folder.appendingPathComponent("bad.png")) == "bad.png is not a readable image")
    try Data("%PDF-1.4 garbage".utf8).write(to: folder.appendingPathComponent("bad.pdf"))
    #expect(outputProblem(folder.appendingPathComponent("bad.pdf")) == "bad.pdf is not a readable PDF")
}

@Test("既存の run に足せるのは、同じコミット・原稿・条件で変更のないときだけ")
func resumable() throws {
    var a = record("r", started: "1")
    a.osMajor = 27
    try CLI.checkResumable(a, with: a)
    var other = a
    other.commit = "d"
    #expect(throws: ShowcaseError.self) { try CLI.checkResumable(a, with: other) }
    other = a
    other.dirty = true
    #expect(throws: ShowcaseError.self) { try CLI.checkResumable(a, with: other) }
    other = a
    other.source = "/elsewhere"
    #expect(throws: ShowcaseError.self) { try CLI.checkResumable(a, with: other) }
    other = a
    other.osMajor = 26
    #expect(throws: ShowcaseError.self) { try CLI.checkResumable(a, with: other) }
}

@Test("自動で選ぶ相手は同じ原稿・同じ macOS の run に限り、条件の違いはレポートの警告にする")
func conditions() throws {
    var old = record("old", started: "1")
    old.osMajor = 26
    var now = record("now", started: "2")
    now.osMajor = 27
    #expect(try resolveRuns([old, now], run: nil, against: nil, ref: nil, macOSMajor: 27).previous == nil)
    old.osMajor = 27
    old.displayScale = 1
    now.displayScale = 2
    var a = result("A")
    a.sourceSHA256 = "1"
    var b = result("A")
    b.sourceSHA256 = "2"
    old.documents = [a]
    now.documents = [b]
    #expect(try resolveRuns([old, now], run: nil, against: nil, ref: nil, macOSMajor: 27).previous?.run == "old")
    let warnings = conditionWarnings(now, old)
    #expect(warnings.count == 2)
    #expect(warnings.contains("Main files differ (input changed): A"))
}

@Test("起動したアプリの実体だけを、実行ファイルの実パスとトークンで選ぶ")
func processMatching() throws {
    let token = UUID().uuidString
    func spawn(_ path: String) throws -> Process {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        // A second command keeps the shell from replacing itself with sleep.
        p.arguments = ["-c", "sleep 20; true", "-SurimonoRunToken", token]
        try p.run()
        return p
    }
    let sh = try spawn("/bin/sh")
    let zsh = try spawn("/bin/zsh")
    defer {
        for p in [sh, zsh] where p.isRunning { p.terminate() }
    }
    Thread.sleep(forTimeInterval: 0.3)
    // /bin/sh is a launcher for another shell, so its command line never matches its real executable.
    let zshPath = try #require(executablePath(zsh.processIdentifier))
    #expect(appProcesses(executable: zshPath, token: token) == [zsh.processIdentifier])
    #expect(appProcesses(executable: zshPath, token: UUID().uuidString).isEmpty)
}

@Test("端末の要約は相手のない文書を1行の件数にまとめる")
func unmatchedSummary() {
    let docs = ["A", "B", "C"].map { id in
        DocumentComparison(
            id: id, path: id, verdict: .noReference, window: StepPair(before: nil, after: .ok),
            reading: StepPair(before: nil, after: .ok), secondsAfter: 1)
    }
    let report = makeReport(
        set: .set1, current: record("now", started: "2"), against: record("then", started: "1"),
        thresholds: Thresholds(), comparisons: docs)
    let lines = summaryLines(report)
    #expect(lines.contains("  3 documents have no result in the other run (pass AGAINST=<run> to choose one)"))
    #expect(!lines.contains { $0.contains("noReference  A") })
}
