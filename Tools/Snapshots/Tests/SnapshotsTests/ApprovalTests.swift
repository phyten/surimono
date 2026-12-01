import CoreGraphics
import Foundation
import Testing

@testable import Snapshots

private let tolerance = Tolerance(channel: 8, areaRatio: 0.0005, tile: 8, luminance: 12, shiftPt: 0.5)
let macOS27 = "Version 27.2.1 (Build 26B131)"
let macOS27b = "Version 27.3 (Build 26C55)"
let macOS26 = "Version 26.6.2 (Build 25G83)"

/// A one-page PDF case captured into `<repo>/runs/test`, with a real-TeX reference, a repository for the baseline ref
/// and a store beside it. The repository folder doubles as the `Snapshots` base.
private struct PaperFixture {
    let base: URL
    let repository: BaselineRepository
    var scratch: URL { base.deletingLastPathComponent() }
    var dir: URL { base.appendingPathComponent("runs/test") }
    var visual: URL { repository.store.visual(major: 27, scale: 2) }
    let item = SnapshotCase(
        id: "paper", kind: .document, input: "Samples/sample.md", arguments: [], tags: [], reference: "001")
    var entry: RunCase { RunCase(item: item) }

    init(gitEnvironment: [String: String] = [:]) throws {
        base = try scratchRepository()
        repository = try BaselineRepository(
            git: Git(repo: base, environment: gitEnvironment),
            store: Store(root: base.deletingLastPathComponent().appendingPathComponent("store")))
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
        var run = Run(commit: "abc", dirty: false, appVersion: "1", macOS: macOS, displayScale: scale, cases: [entry])
        run.purpose = .normal
        return run
    }
    func currentVisual(_ run: Run) throws -> URL? {
        try repository.extract(major: run.system?.major ?? 0, scale: run.displayScale)
    }
    func report(_ run: Run, visual: URL?? = nil) throws -> Report {
        try makeReport(
            base: base, dir: dir, run: run, tolerance: tolerance,
            against: .approved(
                numeric: NumericBaseline(base: base, scale: run.displayScale),
                visual: try visual ?? currentVisual(run), ref: repository.ref))
    }
    func approval(
        _ run: Run, rebaseline: Bool, manifest: [SnapshotCase]? = nil, stopAfter: String? = nil
    ) throws -> Approval {
        var approval = Approval(
            numeric: try NumericBaseline(base: base, scale: run.displayScale), existingVisual: try currentVisual(run),
            rebaseline: rebaseline, manifest: manifest ?? [item], manifestSHA256: "manifest")
        approval.stopAfter = stopAfter
        return approval
    }
    @discardableResult
    func promote(
        _ run: Run, rebaseline: Bool, name: String = "test", report: Report? = nil, manifest: [SnapshotCase]? = nil,
        stopAfter: String? = nil
    ) throws -> ApprovalResult {
        try Snapshots.promote(
            approval(run, rebaseline: rebaseline, manifest: manifest, stopAfter: stopAfter), dir: dir, runName: name,
            run: run,
            rows: run.cases, report: report ?? self.report(run), repository: repository)
    }
    /// Approves the whole manifest from macOS 27 and returns the approved visual folder.
    @discardableResult
    func approveAll(_ macOS: String = macOS27) throws -> URL {
        try promote(run(macOS), rebaseline: true)
        return visual
    }
    var numericFolder: URL { base.appendingPathComponent("baseline/2x") }
}

@Test("合成 PDF のページ寸法と色の位置を保ち、全件の承認の前後で同じ画像になる")
func pdfLifecycle() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.scratch) }
    let raster = try PDFInput(fixture.dir.appendingPathComponent("paper/document.pdf")).raster(0)
    #expect(raster.width == 100 && raster.height == 200)
    #expect(raster.channel(8, 8, 0) == 0 && raster.channel(8, 192, 0) == 255)
    let initial = try fixture.report(fixture.run())
    #expect(initial.exitCode == 3 && initial.runScale == 2 && initial.baselineScale == nil)
    #expect(initial.cases[0].status == .unbaselined)
    #expect(initial.cases[0].fidelity?.metrics.pageDelta == 0)
    try fixture.approveAll()
    let next = try fixture.report(fixture.run())
    #expect(next.exitCode == 0 && next.cases[0].status == .identical)
    #expect(next.cases[0].regression?.pages[0].pixels?.different == 0)
    #expect(next.cases[0].fidelity?.pages[0].pixels?.ratio == 0)
    #expect(next.cases[0].trend == "unchanged")
    #expect(next.baselineOS?.contains("27.2.1") == true && next.visualOS?.contains("27.2.1") == true)
}

@Test("承認すると同じ承認 ID・macOS・倍率・元のコミットの meta.json を master 側と ref 側に書く")
func approvalWritesMeta() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.scratch) }
    let result = try fixture.promote(fixture.run(), rebaseline: true)
    let numeric = try read(BaselineMeta.self, fixture.numericFolder.appendingPathComponent("meta.json"))
    let stored = try #require(try fixture.repository.meta(major: 27, scale: 2))
    #expect(numeric == stored && numeric == result.meta)
    #expect(numeric.approvalID != nil)
    #expect(numeric.major == 27 && numeric.macOS == "27.2.1" && numeric.build == "26B131")
    #expect(numeric.scale == 2 && numeric.sourceCommit == "abc" && numeric.cases == ["paper"])
    let environment = try read(
        [String: EnvironmentRecord].self, fixture.numericFolder.appendingPathComponent("environment.json"))
    #expect(environment["paper"]?.macOS == macOS27)
    #expect(try fixture.repository.tip() == result.commit)
    #expect(fm.fileExists(atPath: fixture.visual.appendingPathComponent("paper.pdf").path))
    #expect(try fixture.repository.pending()?.folders == ["27/2x"])
}

@Test("画像の基準がなければ数値の比較は残して missingVisual にし終了コード3を返す")
func missingVisual() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.scratch) }
    let visual = try fixture.approveAll()
    try fm.removeItem(at: visual.appendingPathComponent("paper.pdf"))
    let partial = try fixture.report(fixture.run(), visual: visual)
    #expect(partial.cases[0].status == .missingVisual && partial.exitCode == 3 && partial.fails)
    #expect(partial.cases[0].regression?.pages[0].before == nil)
    let none = try fixture.report(fixture.run(), visual: .some(nil))
    #expect(none.cases[0].status == .missingVisual && none.exitCode == 3 && none.baselineMissing == true)
    #expect(none.banners?.contains { $0.contains("No visual baseline") } == true)
}

@Test("基準と違う macOS メジャーの run は数値を参考に残して osMismatch にし終了コード4を返す")
func osMismatch() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.scratch) }
    let visual = try fixture.approveAll()
    let report = try fixture.report(fixture.run(macOS26), visual: visual)
    #expect(report.osMismatch == true && report.exitCode == 4)
    #expect(report.cases[0].status == .osMismatch && report.cases[0].regression != nil)
    #expect(report.runOS == "macOS 26.6.2 (25G83)")
}

@Test("同じメジャーの別ビルドは同じ基準として比較し、部分承認も受け付ける")
func sameMajorOtherBuild() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.scratch) }
    try fixture.approveAll()
    let later = fixture.run(macOS27b)
    let report = try fixture.report(later)
    #expect(report.exitCode == 0 && report.cases[0].status == .identical)
    let result = try fixture.promote(later, rebaseline: false)
    #expect(result.meta.macOS == "27.3" && result.meta.major == 27)
    let environment = try read(
        [String: EnvironmentRecord].self, fixture.numericFolder.appendingPathComponent("environment.json"))
    #expect(environment["paper"]?.macOS == macOS27b)
}

@Test("基準と違う macOS の部分承認は拒み、全件の撮り直しは全ケースがそろったときだけ受け付ける")
func approvalAcrossOS() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.scratch) }
    try fixture.approveAll()
    let old = fixture.run(macOS26)
    let report = try fixture.report(old)
    let refusal = #expect(throws: ExitError.self) { try fixture.promote(old, rebaseline: false, report: report) }
    #expect(refusal?.code == 4)
    let other = SnapshotCase(id: "other", kind: .document, input: "Samples/other.md", arguments: [], tags: [])
    let short = #expect(throws: ExitError.self) {
        try fixture.promote(old, rebaseline: true, report: report, manifest: [fixture.item, other])
    }
    #expect(short?.code == 2)
    let result = try fixture.promote(old, rebaseline: true, report: report)
    #expect(result.meta.major == 26)
    let environment = try read(
        [String: EnvironmentRecord].self, fixture.numericFolder.appendingPathComponent("environment.json"))
    #expect(environment.values.map(\.macOS) == [macOS26])
}

@Test("数値と画像の基準の承認 ID が違えば部分承認を拒む")
func approvalIDMismatch() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.scratch) }
    try fixture.approveAll()
    var meta = try read(BaselineMeta.self, fixture.numericFolder.appendingPathComponent("meta.json"))
    meta.approvalID = "another-approval"
    try write(try encoded(meta), fixture.numericFolder.appendingPathComponent("meta.json"))
    let refusal = #expect(throws: ExitError.self) { try fixture.promote(fixture.run(), rebaseline: false) }
    #expect(refusal?.code == 3)
}

@Test("レポートの後に基準が変わっていれば承認を拒む")
func staleReport() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.scratch) }
    try fixture.approveAll()
    let report = try fixture.report(fixture.run())
    try write(Data("changed\n".utf8), fixture.numericFolder.appendingPathComponent("paper.txt"))
    let refusal = #expect(throws: ExitError.self) {
        try fixture.promote(fixture.run(), rebaseline: false, report: report)
    }
    #expect(refusal?.code == 2 && refusal?.description.contains("changed after this report") == true)
}

@Test("参照 run と、撮影後に cases.json の定義が変わったケースは承認しない")
func approvalRefusesReferenceAndChangedDefinitions() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.scratch) }
    var reference = fixture.run()
    reference.purpose = .reference
    let byPurpose = #expect(throws: ExitError.self) { try fixture.promote(reference, rebaseline: true) }
    #expect(byPurpose?.code == 2)
    let byName = #expect(throws: ExitError.self) {
        try fixture.promote(fixture.run(), rebaseline: true, name: "ref-v0.69.0-27-2x")
    }
    #expect(byName?.code == 2)
    var changed = fixture.item
    changed.arguments = ["-theme", "github"]
    let definition = #expect(throws: ExitError.self) {
        try fixture.promote(fixture.run(), rebaseline: true, manifest: [changed])
    }
    #expect(definition?.code == 2 && definition?.description.contains("changed in cases.json") == true)
    #expect(!fm.fileExists(atPath: fixture.numericFolder.path))
}

@Test("コミットの作成に失敗した承認は数値・画像・ref のどれも変えない")
func approvalIsTransactional() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.scratch) }
    try fixture.approveAll()
    let tip = try fixture.repository.tip()
    let numericBefore = try directoryDigest(fixture.numericFolder)
    let visualBefore = try directoryDigest(fixture.visual)
    let broken = try BaselineRepository(
        git: Git(repo: fixture.base, environment: ["GIT_AUTHOR_DATE": "not a date"]), store: fixture.repository.store)
    let later = fixture.run(macOS27b)
    let report = try fixture.report(later)
    let failure = #expect(throws: SnapshotError.self) {
        try promote(
            fixture.approval(later, rebaseline: true), dir: fixture.dir, runName: "test", run: later,
            rows: later.cases, report: report, repository: broken)
    }
    #expect(failure?.description.contains("git commit-tree") == true)
    #expect(try fixture.repository.tip() == tip)
    #expect(try directoryDigest(fixture.numericFolder) == numericBefore)
    #expect(try directoryDigest(fixture.visual) == visualBefore)
    let leftovers = try fm.contentsOfDirectory(atPath: fixture.base.appendingPathComponent("baseline").path)
    #expect(leftovers == ["2x"])
}

@Test("ref の切り替えに失敗した承認は、入れ替え済みの数値と画像を元に戻す")
func approvalRollsBack() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.scratch) }
    try fixture.approveAll()
    let tip = try fixture.repository.tip()
    let numericBefore = try directoryDigest(fixture.numericFolder)
    let visualBefore = try directoryDigest(fixture.visual)
    // Another git process holds the ref: the commit is created, the switch fails after both folders moved.
    let lock = fixture.base.appendingPathComponent(".git/refs/snapshots/baseline.lock")
    try write(Data(), lock)
    let failure = #expect(throws: SnapshotError.self) {
        try fixture.promote(fixture.run(macOS27b), rebaseline: true)
    }
    #expect(failure?.description.contains("update-ref") == true)
    try fm.removeItem(at: lock)
    #expect(try fixture.repository.tip() == tip)
    #expect(try directoryDigest(fixture.numericFolder) == numericBefore)
    #expect(try directoryDigest(fixture.visual) == visualBefore)
    #expect(try fm.contentsOfDirectory(atPath: fixture.base.appendingPathComponent("baseline").path) == ["2x"])
}

@Test("未公開の記録の更新に失敗した承認は ref を動かさず、入れ替えた数値と画像を戻す")
func approvalRecordFailureRollsBack() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.scratch) }
    try fixture.approveAll()
    let tip = try fixture.repository.tip()
    let numericBefore = try directoryDigest(fixture.numericFolder)
    let visualBefore = try directoryDigest(fixture.visual)
    let lock = fixture.base.appendingPathComponent(".git/refs/snapshots-state/snapshots/baseline.lock")
    try write(Data(), lock)
    #expect(throws: SnapshotError.self) { try fixture.promote(fixture.run(macOS27b), rebaseline: true) }
    try fm.removeItem(at: lock)
    #expect(try fixture.repository.tip() == tip)
    #expect(try directoryDigest(fixture.numericFolder) == numericBefore)
    #expect(try directoryDigest(fixture.visual) == visualBefore)
    #expect(!fm.fileExists(atPath: ApprovalJournal.file(fixture.repository).path))
}

@Test("取り出しの印を書けなくても承認は終わり、画像の基準は ref から取り出し直せる")
func markerIsOnlyACache() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.scratch) }
    let marker = fixture.repository.store.marker(major: 27, scale: 2)
    try fm.createDirectory(at: marker, withIntermediateDirectories: true)
    let result = try fixture.promote(fixture.run(), rebaseline: true)
    #expect(try fixture.repository.tip() == result.commit)
    try fm.removeItem(at: fixture.visual)
    let folder = try #require(try fixture.repository.extract(major: 27, scale: 2))
    #expect(
        try read(BaselineMeta.self, folder.appendingPathComponent("meta.json")).approvalID == result.meta.approvalID)
}

@Test("数値を入れ替えた直後に止まった承認は、次の実行で元の基準に戻す")
func interruptedBeforeRefIsUndone() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.scratch) }
    try fixture.approveAll()
    let tip = try fixture.repository.tip()
    let numericBefore = try directoryDigest(fixture.numericFolder)
    let visualBefore = try directoryDigest(fixture.visual)
    #expect(throws: ApprovalStopped.self) {
        try fixture.promote(fixture.run(macOS27b), rebaseline: true, stopAfter: "numeric")
    }
    #expect(try directoryDigest(fixture.numericFolder) != numericBefore)
    let message = try fixture.repository.recover()
    #expect(message?.hasPrefix("Undid") == true)
    #expect(try fixture.repository.tip() == tip)
    #expect(try directoryDigest(fixture.numericFolder) == numericBefore)
    #expect(try directoryDigest(fixture.visual) == visualBefore)
    #expect(try fm.contentsOfDirectory(atPath: fixture.base.appendingPathComponent("baseline").path) == ["2x"])
    #expect(try fixture.repository.recover() == nil)
}

@Test("ref を動かした後に止まった承認は、次の実行で新しい基準のまま片付ける")
func interruptedAfterRefIsFinished() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.scratch) }
    try fixture.approveAll()
    #expect(throws: ApprovalStopped.self) {
        try fixture.promote(fixture.run(macOS27b), rebaseline: true, stopAfter: "ref")
    }
    let journal = try read(ApprovalJournal.self, ApprovalJournal.file(fixture.repository))
    let commit = try #require(journal.moves.first?.new)
    #expect(try fixture.repository.tip() == commit)
    let message = try fixture.repository.recover()
    #expect(message?.hasPrefix("Finished") == true)
    let numeric = try read(BaselineMeta.self, fixture.numericFolder.appendingPathComponent("meta.json"))
    #expect(numeric.approvalID == journal.id && numeric.macOS == "27.3")
    #expect(try fixture.repository.pending()?.local == commit)
    #expect(try fm.contentsOfDirectory(atPath: fixture.base.appendingPathComponent("baseline").path) == ["2x"])
    #expect(
        try fm.contentsOfDirectory(atPath: fixture.visual.deletingLastPathComponent().path).sorted() == [
            "2x", "2x.tree",
        ])
}

@Test("片方の ref だけが動いて止まった承認は、もう片方を進めてから新しい基準のまま片付ける", arguments: [0, 1])
func interruptedBetweenRefs(moved: Int) throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.scratch) }
    try fixture.approveAll()
    #expect(throws: ApprovalStopped.self) {
        try fixture.promote(fixture.run(macOS27b), rebaseline: true, stopAfter: "visual")
    }
    let journal = try read(ApprovalJournal.self, ApprovalJournal.file(fixture.repository))
    // A killed git process applied only one of the two ref updates.
    try fixture.repository.apply([journal.moves[moved]])
    let message = try fixture.repository.recover()
    #expect(message?.hasPrefix("Finished") == true)
    for move in journal.moves { #expect(try fixture.repository.git.resolve(move.ref) == move.new) }
    #expect(try fixture.repository.pending()?.local == journal.moves[0].new)
    let numeric = try read(BaselineMeta.self, fixture.numericFolder.appendingPathComponent("meta.json"))
    #expect(numeric.approvalID == journal.id)
    #expect(!fm.fileExists(atPath: ApprovalJournal.file(fixture.repository).path))
    #expect(try fm.contentsOfDirectory(atPath: fixture.base.appendingPathComponent("baseline").path) == ["2x"])
}

@Test("STRICT=1 では git の中の設定の誤りを検査の誤りにし、git の外では照合を省いて警告にする")
func verifySetupErrors() throws {
    let repo = try scratchRepository()
    defer { try? fm.removeItem(at: repo.deletingLastPathComponent()) }
    let bad = ["SNAPSHOT_BASELINE_REF": "refs/heads/master"]
    let (strictRepository, strict) = verifySetup(root: repo, environment: bad, strict: true)
    #expect(strictRepository == nil && strict.count == 1 && strict[0].error)
    let (_, relaxed) = verifySetup(root: repo, environment: bad, strict: false)
    #expect(relaxed.count == 1 && !relaxed[0].error)
    #expect(verifySetup(root: repo, environment: [:], strict: true).1.isEmpty)
    let broken = ["GIT_CONFIG_COUNT": "1", "GIT_CONFIG_KEY_0": "core.bare", "GIT_CONFIG_VALUE_0": "notabool"]
    let (_, failed) = verifySetup(root: repo, environment: [:], strict: true, gitEnvironment: broken)
    #expect(failed.count == 1 && failed[0].error && failed[0].message.contains("core.bare"))
    let (_, tolerated) = verifySetup(root: repo, environment: [:], strict: false, gitEnvironment: broken)
    #expect(tolerated.count == 1 && !tolerated[0].error)
    let outside = repo.deletingLastPathComponent().appendingPathComponent("plain")
    try fm.createDirectory(at: outside, withIntermediateDirectories: true)
    let (none, skipped) = verifySetup(root: outside, environment: bad, strict: true)
    #expect(none == nil && skipped.count == 1 && !skipped[0].error)
}

@Test("保存済みの自己検査は両方の巡の macOS メジャーを読み、違えば比較を拒む")
func selfCheckMajors() throws {
    let first = Run(commit: "a", dirty: false, appVersion: "1", macOS: macOS27, displayScale: 2, cases: [])
    var second = first
    second.macOS = macOS27b
    #expect(try selfCheckMajor([first, second]) == 27)
    second.macOS = macOS26
    let refusal = #expect(throws: ExitError.self) { try selfCheckMajor([first, second]) }
    #expect(refusal?.code == 4)
}

@Test("その倍率の数値の基準がなければ終了コード3を返し、ほかの倍率の基準を変えない")
func otherScale() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.scratch) }
    let visual = try fixture.approveAll()
    let before = try Data(contentsOf: fixture.numericFolder.appendingPathComponent("paper.json"))
    let report = try fixture.report(fixture.run(scale: 1))
    #expect(report.exitCode == 3 && report.baselineScale == nil && report.cases[0].previousFidelity == nil)
    #expect(report.cases[0].fidelity?.pages[0].pixels?.different == 0)
    #expect(try Data(contentsOf: fixture.numericFolder.appendingPathComponent("paper.json")) == before)
    #expect(fm.fileExists(atPath: visual.appendingPathComponent("paper.pdf").path))
}

@Test("UI の表示倍率が異なる画像は比較せず、部分承認でも同じ macOS のほかの画像を保つ")
func scales() throws {
    let base = try scratchRepository()
    defer { try? fm.removeItem(at: base.deletingLastPathComponent()) }
    let repository = try BaselineRepository(
        git: Git(repo: base), store: Store(root: base.deletingLastPathComponent().appendingPathComponent("store")))
    let dir = base.appendingPathComponent("runs/scale")
    let out = dir.appendingPathComponent("window")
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
                visual: try repository.extract(major: 27, scale: 1), ref: repository.ref))
    }
    func approve(rebaseline: Bool, report: Report) throws {
        let approval = Approval(
            numeric: try NumericBaseline(base: base, scale: 1),
            existingVisual: try repository.extract(major: 27, scale: 1), rebaseline: rebaseline, manifest: [item],
            manifestSHA256: "manifest")
        _ = try promote(
            approval, dir: dir, runName: "scale", run: run, rows: [capture], report: report, repository: repository)
    }
    try approve(rebaseline: true, report: report())
    #expect(try report().cases[0].status == .identical)
    capture.scale = 2
    run.cases = [capture]
    try Imaging.save(pixel, out.appendingPathComponent(visualName(item, scale: 2)))
    let next = try report()
    #expect(next.cases[0].status == .missingVisual)
    #expect(next.cases[0].regression?.pages[0].pixels == nil)
    try approve(rebaseline: false, report: next)
    let folder = try #require(try repository.extract(major: 27, scale: 1))
    for scale in [1.0, 2.0] {
        #expect(fm.fileExists(atPath: folder.appendingPathComponent(visualName(item, scale: scale)).path))
    }
}

@Test("別の run との比較は同じ macOS メジャーと倍率だけを受け付け、旧版にない機能は unavailable、撮影の失敗は error にする")
func againstRun() throws {
    let fixture = try PaperFixture()
    defer { try? fm.removeItem(at: fixture.scratch) }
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
    #expect(try compare(fixture.run(macOS27b)).cases[0].status == .identical)
    let os = #expect(throws: ExitError.self) { try compare(fixture.run(macOS26)) }
    #expect(os?.code == 4)
    let scale = #expect(throws: ExitError.self) { try compare(fixture.run(scale: 1)) }
    #expect(scale?.code == 2)
    var old = fixture.run()
    old.cases[0].unavailable = "Not available at this ref: -SurimonoPage"
    let missing = try compare(old)
    #expect(missing.cases[0].status == .unavailable && missing.exitCode == 0 && !missing.fails)
    var failed = fixture.run()
    failed.cases[0].error = "Timed out after 180 seconds"
    #expect(try compare(failed).cases[0].status == .error)
    var unstable = fixture.run()
    unstable.cases[0].capture = CaptureObservation(isKeyWindow: false, appActive: false, attempts: 5, stable: false)
    #expect(try compare(unstable).cases[0].status == .unstable)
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
