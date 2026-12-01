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
}

@Test("終了コードは差なし 0、差か失敗あり 1、比べる相手がなければ 3")
func exitCodes() {
    func doc(_ verdict: Verdict) -> DocumentComparison {
        DocumentComparison(
            id: "x", path: "x", verdict: verdict, window: StepPair(before: .ok, after: .ok),
            reading: StepPair(before: .ok, after: .ok), secondsAfter: 1)
    }
    #expect(exitCode([doc(.unchanged), doc(.noReference)]) == 0)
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

@Test("2026-11 の撮影フォルダーの名前と log.csv の状態を読み替える")
func legacy() {
    let doc = ShowcaseDocument(id: "MD12", path: "01_Markdown/12_x.md")
    #expect(legacyStem(.set1, doc) == "01_Markdown__12_x.md")
    #expect(legacyStem(.set2, doc) == "MD12__01_Markdown__12_x.md")
    let rows = legacyStatuses("01/a.md,ok,4.3,timeout,180.2\nMD01,01/b.md,crash,3,nothing-written,2\n")
    #expect(rows["01/a.md"]?.window == .ok && rows["01/a.md"]?.pdf == .timeout && rows["01/a.md"]?.pdfSeconds == 180.2)
    #expect(rows["MD01"]?.window == .crash && rows["MD01"]?.pdf == .failed)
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
