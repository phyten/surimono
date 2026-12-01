import CoreGraphics
import Foundation
import Testing

@testable import Snapshots

private let tolerance = Tolerance(channel: 8, areaRatio: 0.0005, tile: 8, luminance: 12, shiftPt: 0.5)

@Test("閾値内の画素差をノイズと区別する")
func noise() throws {
    let a = try Raster(width: 2, height: 1, bytes: [100, 100, 100, 255, 100, 100, 100, 255])
    var b = a
    b.bytes[0] = 108
    let (m, _) = try diffPixels(a, b, tolerance)
    #expect(m.anyDifference)
    #expect(m.different == 0)
    #expect(m.regions.isEmpty)
    #expect(m.maxLuminance < 1)
    #expect(Magnitude(anyPixelDifference: true).classify(tolerance) == .noise)
    #expect(Magnitude().classify(tolerance) == .identical)
}

@Test("離れた変更を別の矩形にまとめて原寸で重ねる")
func regions() throws {
    let a = try Raster(width: 40, height: 12, bytes: .init(repeating: 255, count: 40 * 12 * 4))
    var b = a
    for (x, y) in [(7, 3), (8, 4), (37, 10)] { b.bytes[(y * 40 + x) * 4] = 0 }
    let (m, overlay) = try diffPixels(a, b, tolerance)
    #expect(m.different == 3)
    #expect(m.regions == [Region(x: 7, y: 3, width: 2, height: 2), Region(x: 37, y: 10, width: 1, height: 1)])
    #expect(m.ratio == 3.0 / 480)
    #expect(overlay.channel(37, 10, 1) == 85)
    let smaller = try Raster(width: 39, height: 12, bytes: .init(repeating: 255, count: 39 * 12 * 4))
    #expect(try diffPixels(a, smaller, tolerance).0.dimensionsChanged)
}

private func doc(_ lines: [(String, Double)]) -> Document {
    let page = Page(
        width: 80, height: 120, lineCount: lines.count,
        lines: lines.map {
            Line(text: $0.0, x: 4, y: $0.1, width: 30, height: 8)
        })
    var d = Document(pages: [page], pageCount: 1, textSHA256: "", fonts: [])
    d.textSHA256 = digest(Data(d.text.utf8))
    return d
}

@Test("同じ文が二度出ても別々に位置を照合し追加と削除を残す")
func movement() {
    let old = doc([("same", 10), ("old", 25), ("same", 40)])
    let new = doc([("same", 10), ("new", 25), ("same", 41.2)])
    let diff = compareLayout(old, new)
    #expect(diff.moves == [Move(text: "same", fromPage: 1, toPage: 1, dx: 0, dy: 1.2)])
    #expect(diff.edits.map(\.operation) == ["-", "+"])
    #expect(diff.metrics.textEdits == 2)
    #expect(diff.metrics.classify(tolerance) == .changed)
    #expect(Magnitude(maxShiftPt: 0.5, layoutChanged: true).classify(tolerance) == .noise)
    #expect(Magnitude(maxShiftPt: 0.6).classify(tolerance) == .changed)
    #expect(Magnitude(pageDelta: 1).classify(tolerance) == .changed)
    #expect(Magnitude(maxLuminance: 13).classify(tolerance) == .changed)
}

@Test("実TeXとの照合では行番号を柱や表の数字と取り違えず本文の改ページは数える")
func referenceNumbers() {
    func page(_ entries: [(String, Double, Double)]) -> Page {
        Page(
            width: 600, height: 840, lineCount: entries.count,
            lines: entries.map { Line(text: $0.0, x: $0.1, y: $0.2, width: 10, height: 9) })
    }
    let old = Document(
        pages: [page([("3", 375, 440), ("1", 295, 787), ("x = 27", 90, 750)]), page([])],
        pageCount: 2, textSHA256: "", fonts: [])
    let new = Document(
        pages: [
            page([("1", 78, 166), ("3", 78, 195), ("3", 375, 438), ("1", 295, 790)]),
            page([("x = 27", 90, 70), ("1", 78, 120)]),
        ], pageCount: 2, textSHA256: "", fonts: [])
    let result = compareLayout(old, new, texReference: true)
    #expect(
        result.moves == [
            Move(text: "3", fromPage: 1, toPage: 1, dx: 0, dy: -2),
            Move(text: "1", fromPage: 1, toPage: 1, dx: 0, dy: 3),
            Move(text: "x = 27", fromPage: 1, toPage: 2, dx: 0, dy: -680),
        ])
    #expect(result.metrics.maxShiftPt == 680 && result.metrics.repaginatedLines == 1)
    #expect(result.edits.map(\.text) == compareLayout(old, new).edits.map(\.text))
    #expect(compareLayout(new, old, texReference: true).metrics.maxShiftPt == 680)
}

@Test("参照PDFで再現する旧方式の行移動だけを換算して承認済み画像の差を保つ")
func approvedReferenceNumbers() {
    let reference = doc([("1", 116)])
    var approved = doc([("1", 30), ("1", 117)])
    var stored = compareLayout(reference, approved).metrics
    stored.changedAreaRatio = 0.02
    approved.fidelity = stored
    #expect(comparableFidelity(of: approved, against: reference)?.maxShiftPt == 1)
    #expect(comparableFidelity(of: approved, against: reference)?.changedAreaRatio == 0.02)
    #expect(comparableFidelity(of: approved, against: doc([("1", 102)])) == stored)
}

@Test("マニフェストの重複・出力引数・パス逸脱を拒む")
func manifest() throws {
    let item = SnapshotCase(id: "test", kind: .document, input: "Samples/sample.md", arguments: [], tags: ["sample"])
    let parsed = try SnapshotCase.parse(encoded([item]))
    #expect(try select(parsed, only: ["tag:sample", "test"]).count == 1)
    #expect(throws: SnapshotError.self) { try SnapshotCase.parse(encoded([item, item])) }
    var bad = item
    bad.arguments = ["-SurimonoService", "print"]
    #expect(throws: SnapshotError.self) { try SnapshotCase.parse(encoded([bad])) }
    bad.arguments = []
    bad.input = "Samples/../../private"
    #expect(throws: SnapshotError.self) { try SnapshotCase.parse(encoded([bad])) }
    #expect(throws: SnapshotError.self) { try select(parsed, only: ["missing"]) }
}

@Test("レポートの JSON は安定し忠実度の変化だけでは失敗しない")
func reportJSON() throws {
    var row = CaseReport(id: "latex-001", kind: .document, tags: ["latex"], status: .identical)
    row.fidelity = Comparison(metrics: Magnitude(pageDelta: 2))
    let report = Report(cases: [row], tolerances: tolerance, runScale: 2, baselineScale: 2)
    #expect(!report.fails)
    let first = try encoded(report)
    let next = try JSONDecoder().decode(Report.self, from: first)
    #expect(try encoded(next) == first)
    #expect(next.cases.first?.fidelity?.metrics.pageDelta == 2)
    #expect(trend(Magnitude(maxShiftPt: 3), Magnitude(maxShiftPt: 1)) == "better")
}

let macOS27 = "Version 27.2.1 (Build 26B131)"
let macOS26 = "Version 26.6.2 (Build 25G83)"

/// A one-page PDF case captured into `<base>/runs/test`, with a real-TeX reference.
private struct PaperFixture {
    let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var dir: URL { base.appendingPathComponent("runs/test") }
    var visual: URL { base.appendingPathComponent("store/27/2x") }
    let item = SnapshotCase(
        id: "paper", kind: .document, input: "Samples/sample.md", arguments: [], tags: [], reference: "001")
    var entry: RunCase { RunCase(item: item) }

    init() throws {
        let out = dir.appendingPathComponent("paper")
        try fm.createDirectory(at: out, withIntermediateDirectories: true)
        let file = out.appendingPathComponent("document.pdf")
        var box = CGRect(x: 0, y: 0, width: 72, height: 144)
        let context = try #require(CGContext(file as CFURL, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 108, width: 36, height: 36))
        context.endPDFPage()
        context.closePDF()
        let pdf = try PDFInput(file)
        try Imaging.save(pdf.raster(0), out.appendingPathComponent(pageFile(0)))
        let doc = try pdf.document()
        try write(try encoded(doc), out.appendingPathComponent("document.json"))
        try write(Data(doc.text.utf8), out.appendingPathComponent("document.txt"))
        try write(Data(contentsOf: file), base.appendingPathComponent("reference/latex/001.pdf"))
    }
    func run(_ macOS: String = macOS27, scale: Double = 2) -> Run {
        Run(commit: "abc", dirty: false, appVersion: "1", macOS: macOS, displayScale: scale, cases: [entry])
    }
    func report(_ run: Run, visual: URL?) throws -> Report {
        try makeReport(
            base: base, dir: dir, run: run, tolerance: tolerance,
            against: .approved(
                numeric: NumericBaseline(base: base, scale: run.displayScale), visual: visual, ref: "refs/test"))
    }
    func approval(_ run: Run, rebaseline: Bool, existing: URL?) throws -> Approval {
        Approval(
            numeric: try NumericBaseline(base: base, scale: run.displayScale), existingVisual: existing,
            visual: visual, rebaseline: rebaseline, manifest: [item], manifestSHA256: "manifest")
    }
    /// Approves the whole manifest from macOS 27 and returns the approved visual folder.
    func approveAll() throws -> URL {
        let run = run()
        _ = try promote(
            approval(run, rebaseline: true, existing: nil), dir: dir, run: run, rows: [entry],
            report: report(run, visual: nil))
        return visual
    }
}

@Test("合成 PDF のページ寸法と色の位置を保ち、全件の承認の前後で同じ画像になる")
func pdfLifecycle() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.base) }
    let raster = try PDFInput(fixture.dir.appendingPathComponent("paper/document.pdf")).raster(0)
    #expect(raster.width == 100 && raster.height == 200)
    #expect(raster.channel(8, 8, 0) == 0 && raster.channel(8, 192, 0) == 255)
    let initial = try fixture.report(fixture.run(), visual: nil)
    #expect(initial.exitCode == 3 && initial.runScale == 2 && initial.baselineScale == nil)
    #expect(initial.cases[0].status == .unbaselined)
    #expect(initial.cases[0].fidelity?.metrics.pageDelta == 0)
    let visual = try fixture.approveAll()
    let next = try fixture.report(fixture.run(), visual: visual)
    #expect(next.exitCode == 0 && next.cases[0].status == .identical)
    #expect(next.cases[0].regression?.pages[0].pixels?.different == 0)
    #expect(next.cases[0].fidelity?.pages[0].pixels?.ratio == 0)
    #expect(next.cases[0].trend == "unchanged")
    #expect(next.baselineOS?.contains("27.2.1") == true && next.visualOS?.contains("27.2.1") == true)
}

@Test("承認すると同じ macOS・倍率・元のコミットの meta.json を master 側と画像側に書く")
func approvalWritesMeta() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.base) }
    let visual = try fixture.approveAll()
    let numeric = try read(BaselineMeta.self, fixture.base.appendingPathComponent("baseline/2x/meta.json"))
    let stored = try read(BaselineMeta.self, visual.appendingPathComponent("meta.json"))
    #expect(numeric == stored)
    #expect(numeric.major == 27 && numeric.macOS == "27.2.1" && numeric.build == "26B131")
    #expect(numeric.scale == 2 && numeric.sourceCommit == "abc" && numeric.cases == ["paper"])
    let environment = try read(
        [String: EnvironmentRecord].self, fixture.base.appendingPathComponent("baseline/2x/environment.json"))
    #expect(environment["paper"]?.macOS == macOS27)
    #expect(fm.fileExists(atPath: visual.appendingPathComponent("paper.pdf").path))
}

@Test("画像の基準がなければ数値の比較は残して missingVisual にし終了コード3を返す")
func missingVisual() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.base) }
    let visual = try fixture.approveAll()
    try fm.removeItem(at: visual.appendingPathComponent("paper.pdf"))
    let partial = try fixture.report(fixture.run(), visual: visual)
    #expect(partial.cases[0].status == .missingVisual && partial.exitCode == 3 && partial.fails)
    #expect(partial.cases[0].regression?.pages[0].before == nil)
    let none = try fixture.report(fixture.run(), visual: nil)
    #expect(none.cases[0].status == .missingVisual && none.exitCode == 3 && none.baselineMissing == true)
    #expect(none.banners?.contains { $0.contains("No visual baseline") } == true)
}

@Test("基準と違う macOS の run は数値を参考に残して osMismatch にし終了コード4を返す")
func osMismatch() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.base) }
    let visual = try fixture.approveAll()
    let report = try fixture.report(fixture.run(macOS26), visual: visual)
    #expect(report.osMismatch == true && report.exitCode == 4)
    #expect(report.cases[0].status == .osMismatch && report.cases[0].regression != nil)
    #expect(report.runOS == "macOS 26.6.2 (25G83)")
}

@Test("基準と違う macOS の部分承認は拒み、全件の撮り直しは全ケースがそろったときだけ受け付ける")
func approvalAcrossOS() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.base) }
    let visual = try fixture.approveAll()
    let old = fixture.run(macOS26)
    let report = try fixture.report(old, visual: visual)
    let partial = try fixture.approval(old, rebaseline: false, existing: visual)
    let refusal = #expect(throws: ExitError.self) {
        try promote(partial, dir: fixture.dir, run: old, rows: [fixture.entry], report: report)
    }
    #expect(refusal?.code == 4)
    let other = SnapshotCase(id: "other", kind: .document, input: "Samples/other.md", arguments: [], tags: [])
    var incomplete = try fixture.approval(old, rebaseline: true, existing: visual)
    incomplete = Approval(
        numeric: incomplete.numeric, existingVisual: visual, visual: visual, rebaseline: true,
        manifest: [fixture.item, other], manifestSHA256: "manifest")
    let short = #expect(throws: ExitError.self) {
        try promote(incomplete, dir: fixture.dir, run: old, rows: [fixture.entry], report: report)
    }
    #expect(short?.code == 2)
    let full = try fixture.approval(old, rebaseline: true, existing: visual)
    let meta = try promote(full, dir: fixture.dir, run: old, rows: [fixture.entry], report: report)
    #expect(meta.major == 26)
    let environment = try read(
        [String: EnvironmentRecord].self, fixture.base.appendingPathComponent("baseline/2x/environment.json"))
    #expect(environment.values.map(\.macOS) == [macOS26])
}

@Test("その倍率の数値の基準がなければ終了コード3を返し、ほかの倍率の基準を変えない")
func otherScale() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.base) }
    let visual = try fixture.approveAll()
    let before = try Data(contentsOf: fixture.base.appendingPathComponent("baseline/2x/paper.json"))
    let report = try fixture.report(fixture.run(scale: 1), visual: nil)
    #expect(report.exitCode == 3 && report.baselineScale == nil && report.cases[0].previousFidelity == nil)
    #expect(report.cases[0].fidelity?.pages[0].pixels?.different == 0)
    #expect(try Data(contentsOf: fixture.base.appendingPathComponent("baseline/2x/paper.json")) == before)
    #expect(fm.fileExists(atPath: visual.appendingPathComponent("paper.pdf").path))
}

@Test("UI の表示倍率が異なる画像は比較せず、部分承認でも同じ macOS のほかの画像を保つ")
func scales() throws {
    let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: base) }
    let dir = base.appendingPathComponent("runs/scale")
    let out = dir.appendingPathComponent("window")
    let visual = base.appendingPathComponent("store/27/1x")
    try fm.createDirectory(at: out, withIntermediateDirectories: true)
    let item = SnapshotCase(
        id: "window", kind: .ui, input: nil, arguments: ["-SurimonoSnapshotWelcome", "YES"], tags: ["ui"])
    var capture = RunCase(item: item, scale: 1)
    var run = Run(commit: "123", dirty: false, appVersion: "1", macOS: macOS27, displayScale: 1, cases: [capture])
    let pixel = try Raster(width: 1, height: 1, bytes: [50, 100, 150, 255])
    try Imaging.save(pixel, out.appendingPathComponent(visualName(item, scale: 1)))
    func report() throws -> Report {
        try makeReport(
            base: base, dir: dir, run: run, tolerance: tolerance,
            against: .approved(
                numeric: NumericBaseline(base: base, scale: 1),
                visual: fm.fileExists(atPath: visual.path) ? visual : nil, ref: "refs/test"))
    }
    func approval(rebaseline: Bool) throws -> Approval {
        Approval(
            numeric: try NumericBaseline(base: base, scale: 1),
            existingVisual: fm.fileExists(atPath: visual.path) ? visual : nil, visual: visual,
            rebaseline: rebaseline, manifest: [item], manifestSHA256: "manifest")
    }
    _ = try promote(approval(rebaseline: true), dir: dir, run: run, rows: [capture], report: report())
    #expect(try report().cases[0].status == .identical)
    capture.scale = 2
    run.cases = [capture]
    try Imaging.save(pixel, out.appendingPathComponent(visualName(item, scale: 2)))
    let next = try report()
    #expect(next.cases[0].status == .missingVisual)
    #expect(next.cases[0].regression?.pages[0].pixels == nil)
    _ = try promote(approval(rebaseline: false), dir: dir, run: run, rows: [capture], report: next)
    for scale in [1.0, 2.0] {
        #expect(fm.fileExists(atPath: visual.appendingPathComponent(visualName(item, scale: scale)).path))
    }
}

@Test("別の run との比較は同じ macOS と倍率だけを受け付け、旧版にない機能のケースは unavailable で失敗にしない")
func againstRun() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.base) }
    let current = fixture.run()
    let otherDir = fixture.base.appendingPathComponent("runs/ref-v1-27-2x")
    try fm.copyItem(at: fixture.dir, to: otherDir)
    func compare(_ other: Run, _ run: Run = current) throws -> Report {
        try makeReport(
            base: fixture.base, dir: fixture.dir, run: run, tolerance: tolerance,
            against: .run(name: "ref-v1-27-2x", directory: otherDir, run: other))
    }
    let same = try compare(fixture.run())
    #expect(same.cases[0].status == .identical && same.exitCode == 0 && same.against == "ref-v1-27-2x")
    #expect(same.cases[0].regression?.pages[0].before == "paper/against-page-0001.png")
    let os = #expect(throws: ExitError.self) { try compare(fixture.run(macOS26)) }
    #expect(os?.code == 4)
    let scale = #expect(throws: ExitError.self) { try compare(fixture.run(scale: 1)) }
    #expect(scale?.code == 2)
    var old = fixture.run()
    old.cases[0].unavailable = "Not available at this ref: -SurimonoPage"
    let missing = try compare(old)
    #expect(missing.cases[0].status == .unavailable && missing.exitCode == 0 && !missing.fails)
}

@Test("run.json の macOS の文字列から版とビルドを読み、構造化した記録を優先する")
func systemVersion() {
    #expect(
        SystemVersion.parse(macOS27) == SystemVersion(major: 27, minor: 2, patch: 1, build: "26B131"))
    #expect(SystemVersion.parse("Version 26.0 (Build 25A354)")?.version == "26.0")
    #expect(SystemVersion.parse("fixture") == nil)
    var run = Run(commit: "a", dirty: false, appVersion: "1", macOS: macOS26, displayScale: 2, cases: [])
    #expect(run.system?.major == 26)
    run.os = SystemVersion(major: 27, minor: 2, patch: 1, build: "26B131")
    #expect(run.system?.major == 27)
}

@Test("カタログ全テーマと全サンプルに入力があり実 TeX の参照は読める")
func coverage() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let base = root.appendingPathComponent("Snapshots")
    let cases = try SnapshotCase.parse(Data(contentsOf: base.appendingPathComponent("cases.json")))
    let capabilities = try Capabilities(at: root)
    #expect(Set(cases.filter { $0.tags.contains("theme") }.map { String($0.id.dropFirst(6)) }) == capabilities.themes)
    let samples = try fm.contentsOfDirectory(
        at: root.appendingPathComponent("Samples"), includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
    #expect(
        Set(samples.map { "Samples/" + $0.lastPathComponent })
            == Set(cases.filter { $0.tags.contains("sample") }.compactMap(\.input)))
    let corpus = try read([CorpusEntry].self, base.appendingPathComponent("corpus/latex/manifest.json"))
    #expect(Set(corpus.map(\.id)) == Set(cases.compactMap(\.reference)))
    for item in cases {
        #expect(capabilities.missing(item) == nil)
        if let input = item.input { #expect(fm.fileExists(atPath: root.appendingPathComponent(input).path)) }
    }
    for url in try fm.contentsOfDirectory(
        at: base.appendingPathComponent("reference/latex"), includingPropertiesForKeys: nil)
    where url.pathExtension == "pdf" {
        let document = try PDFInput(url).document()
        #expect(document.pageCount > 0)
        #expect(!document.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}

@Test("過去版の単一ファイルと新版の分割メタデータで対応形式を正しく判定する", arguments: [0, 1, 2])
func historicalFormatSources(layout: Int) throws {
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let kit = root.appendingPathComponent("Packages/SurimonoKit/Sources")
    let module = kit.appendingPathComponent(layout == 0 ? "SurimonoCore" : "SurimonoFormats")
    let registered = #""md", "html", "tex", "pdf", "png""#
    let appOptions = #""SurimonoExportPath" "SurimonoHidePrinters" "SurimonoSnapshotQuit""#
    try write(Data(appOptions.utf8), root.appendingPathComponent("App/Capture.swift"))
    let sourceCodeExtension = #""rs""#
    let document = layout == 2 ? sourceCodeExtension : registered + sourceCodeExtension
    try write(Data(document.utf8), module.appendingPathComponent("DocumentFormat.swift"))
    if layout == 2 {
        try write(Data(registered.utf8), module.appendingPathComponent("FormatDescriptor.swift"))
    }
    let capabilities = try Capabilities(at: root)
    for ext in ["md", "HTML", "tex", "pdf", "png", "rs", "unknown"] {
        let input = "Samples/test." + ext
        let item = SnapshotCase(id: "sample", kind: .document, input: input, arguments: [], tags: [])
        #expect(capabilities.missing(item) == (ext == "unknown" ? "input format for " + input : nil))
    }
}
