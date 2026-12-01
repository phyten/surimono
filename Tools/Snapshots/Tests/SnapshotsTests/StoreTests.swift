import Foundation
import Testing

@testable import Snapshots

/// A throwaway repository with one commit on master, removed by the caller.
private func repository() throws -> URL {
    let root = fm.temporaryDirectory.appendingPathComponent("snapshots-" + UUID().uuidString)
        .resolvingSymlinksInPath()
    let repo = root.appendingPathComponent("main")
    try fm.createDirectory(at: repo, withIntermediateDirectories: true)
    let git = Git(repo: repo)
    try git.run(["init", "--quiet", "-b", "master"])
    try git.run(["config", "user.name", "Fixture"])
    try git.run(["config", "user.email", "fixture@example.invalid"])
    try write(Data("readme\n".utf8), repo.appendingPathComponent("README"))
    try git.run(["add", "README"])
    try git.run(["commit", "--quiet", "-m", "init"])
    return repo
}

private func meta(major: Int, commit: String = "abc") -> BaselineMeta {
    BaselineMeta(
        macOS: "\(major).1", build: "B\(major)", major: major, scale: 2, sourceCommit: commit, dirty: false,
        date: "2026-12-01T00:00:00Z", manifestSHA256: "manifest", cases: ["window"])
}

/// Writes an approved visual folder into the store, as `promote` leaves it.
private func approve(_ store: Store, major: Int, image: String, commit: String = "abc") throws {
    let folder = store.visual(major: major, scale: 2)
    try? fm.removeItem(at: folder)
    try write(Data(image.utf8), folder.appendingPathComponent("window@2x.png"))
    try write(try encoded(meta(major: major, commit: commit)), folder.appendingPathComponent("meta.json"))
}

@Test("保管場所はどの worktree からも同じ共通の git ディレクトリに決まり SNAPSHOT_STORE で替えられる")
func storeResolution() throws {
    let repo = try repository()
    defer { try? fm.removeItem(at: repo.deletingLastPathComponent()) }
    let worktree = repo.deletingLastPathComponent().appendingPathComponent("other")
    try Git(repo: repo).run(["worktree", "add", "--quiet", "--detach", worktree.path])
    let main = try Store.resolve(repo: repo, environment: [:])
    let other = try Store.resolve(repo: worktree, environment: [:])
    #expect(main.root.standardizedFileURL == other.root.standardizedFileURL)
    #expect(main.root.lastPathComponent == "surimono-snapshots")
    #expect(
        main.root.deletingLastPathComponent().resolvingSymlinksInPath().path
            == repo.appendingPathComponent(".git").resolvingSymlinksInPath().path)
    #expect(main.latest(for: repo) != main.latest(for: worktree))
    let custom = try Store.resolve(repo: worktree, environment: ["SNAPSHOT_STORE": "build/store"])
    #expect(custom.root.path == worktree.appendingPathComponent("build/store").path)
}

@Test("worktree に残った古い run と画像の基準を保管場所へ移す")
func legacyMigration() throws {
    let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: base) }
    let store = Store(root: base.appendingPathComponent("store"))
    try write(Data("{}".utf8), base.appendingPathComponent("Snapshots/.runs/20261201-a/run.json"))
    try write(Data("20261201-a\n".utf8), base.appendingPathComponent("Snapshots/.runs/latest"))
    try write(Data("x".utf8), base.appendingPathComponent("Snapshots/.baseline-visual/2x/a.pdf"))
    try store.migrateLegacy(from: base.appendingPathComponent("Snapshots"))
    #expect(fm.fileExists(atPath: store.runs.appendingPathComponent("20261201-a/run.json").path))
    #expect(!fm.fileExists(atPath: base.appendingPathComponent("Snapshots/.runs").path))
    #expect(!fm.fileExists(atPath: base.appendingPathComponent("Snapshots/.baseline-visual").path))
    let legacy = try fm.contentsOfDirectory(atPath: store.root.appendingPathComponent("legacy").path)
    #expect(legacy.count == 1 && legacy[0].hasPrefix("baseline-visual-"))
}

@Test("基準の更新は親のないコミットで ref を置き換え、ほかの macOS のフォルダーを引き継ぐ")
func replacingCommits() throws {
    let repo = try repository()
    defer { try? fm.removeItem(at: repo.deletingLastPathComponent()) }
    let git = Git(repo: repo)
    let store = Store(root: repo.deletingLastPathComponent().appendingPathComponent("store"))
    let baselines = try BaselineRepository(git: git, store: store)
    try approve(store, major: 27, image: "first")
    let first = try baselines.commit(major: 27, scale: 2, message: "first")
    try approve(store, major: 26, image: "older")
    try baselines.commit(major: 26, scale: 2, message: "second")
    try approve(store, major: 27, image: "replaced", commit: "def")
    let third = try baselines.commit(major: 27, scale: 2, message: "third")
    #expect(try git.run(["rev-list", "--count", third]) == "1")
    #expect(try git.run(["rev-parse", "\(third)^@"]).isEmpty)
    #expect(try git.run(["show", "\(third):26/2x/window@2x.png"]) == "older")
    #expect(try git.run(["show", "\(third):27/2x/window@2x.png"]) == "replaced")
    #expect(try git.run(["ls-tree", "--name-only", third]).split(separator: "\n") == ["26", "27"])
    #expect(
        try git.run(["ls-tree", "-r", "--name-only", third]).split(separator: "\n") == [
            "26/2x/meta.json", "26/2x/window@2x.png", "27/2x/meta.json", "27/2x/window@2x.png",
        ])
    #expect(try git.run(["show-ref", "--hash", "refs/snapshots/baseline"]) == third)
    #expect(baselines.pendingCommit() == third && first != third)
    #expect(try baselines.meta(major: 27, scale: 2)?.sourceCommit == "def")
    #expect(try git.run(["for-each-ref", "refs/heads"]).contains("master"))
    #expect(!(try git.run(["for-each-ref", "refs/heads"]).contains("snapshots")))
}

@Test("ref の中身を保管場所へ取り出し、同じ木なら再利用し、その OS のフォルダーがなければ nil を返す")
func extraction() throws {
    let repo = try repository()
    defer { try? fm.removeItem(at: repo.deletingLastPathComponent()) }
    let store = Store(root: repo.deletingLastPathComponent().appendingPathComponent("store"))
    let baselines = try BaselineRepository(git: Git(repo: repo), store: store)
    #expect(try baselines.extract(major: 27, scale: 2) == nil)
    try approve(store, major: 27, image: "pixels")
    try baselines.commit(major: 27, scale: 2, message: "baseline")
    try fm.removeItem(at: store.baselines)
    let folder = try #require(try baselines.extract(major: 27, scale: 2))
    #expect(try String(contentsOf: folder.appendingPathComponent("window@2x.png"), encoding: .utf8) == "pixels")
    #expect(try baselines.extract(major: 27, scale: 2)?.path == folder.path)
    #expect(try baselines.extract(major: 26, scale: 2) == nil)
    #expect(try baselines.extract(major: 27, scale: 1) == nil)
}

@Test("取得は明示した refspec で別の ref に入れ、未公開の手元の更新は上書きせず、公開の計画は置き換える版を示す")
func fetchAndPublishPlan() throws {
    let repo = try repository()
    let scratch = repo.deletingLastPathComponent()
    defer { try? fm.removeItem(at: scratch) }
    let remote = scratch.appendingPathComponent("remote.git")
    try Git(repo: scratch).run(["init", "--quiet", "--bare", remote.path])
    try Git(repo: repo).run(["remote", "add", "origin", remote.path])
    let store = Store(root: scratch.appendingPathComponent("store"))
    let baselines = try BaselineRepository(git: Git(repo: repo), store: store)
    #expect(try baselines.fetch() == .missingOnRemote)
    try approve(store, major: 27, image: "local")
    let local = try baselines.commit(major: 27, scale: 2, message: "local")
    let plan = try baselines.publishPlan()
    #expect(plan.replaces == nil && plan.commit == local)
    #expect(
        plan.command == [
            "git", "push", "--force-with-lease=refs/snapshots/baseline:", "origin", "\(local):refs/snapshots/baseline",
        ])
    #expect(plan.folders.map(\.0) == ["27/2x"] && plan.folders[0].1?.major == 27)
    // Another checkout publishes first.
    let other = scratch.appendingPathComponent("clone")
    try Git(repo: scratch).run(["clone", "--quiet", remote.path, other.path])
    try Git(repo: other).run(["config", "user.name", "Fixture"])
    try Git(repo: other).run(["config", "user.email", "fixture@example.invalid"])
    let otherStore = Store(root: scratch.appendingPathComponent("other-store"))
    let published = try BaselineRepository(git: Git(repo: other), store: otherStore)
    try approve(otherStore, major: 27, image: "remote")
    let remoteCommit = try published.commit(major: 27, scale: 2, message: "remote")
    try Git(repo: other).run(Array(try published.publishPlan().command.dropFirst()))
    try published.markPublished(remoteCommit)
    #expect(published.pendingCommit() == nil)
    #expect(try baselines.fetch() == .keptUnpublished(local: local, remote: remoteCommit))
    #expect(try baselines.tip() == local)
    #expect(try baselines.publishPlan().replaces == remoteCommit)
    try fm.removeItem(at: store.pending)
    #expect(try baselines.fetch() == .updated(remoteCommit))
    #expect(try baselines.tip() == remoteCommit)
    #expect(try Git(repo: repo).resolve(baselines.tracking) == remoteCommit)
    #expect(try baselines.fetch() == .unchanged(remoteCommit))
}

@Test("参照 run の名前はタグ・macOS の版・倍率から作り、パスを逸脱するタグを拒む")
func referenceRunNames() throws {
    #expect(try Store.referenceRunName(tag: "v0.69.0", major: 27, scale: 2) == "ref-v0.69.0-27-2x")
    #expect(throws: SnapshotError.self) { try Store.referenceRunName(tag: "../x", major: 27, scale: 2) }
    #expect(throws: SnapshotError.self) { try Store.referenceRunName(tag: "V1/2", major: 27, scale: 2) }
}

/// Writes a numeric baseline folder with one case.
private func numericFolder(_ base: URL, macOS: String, meta: BaselineMeta?, environment: Bool = true) throws {
    let folder = base.appendingPathComponent("baseline/2x")
    var doc = Document(pages: [], pageCount: 0, textSHA256: "", fonts: [])
    doc.textSHA256 = digest(Data(doc.text.utf8))
    try write(try encoded(doc), folder.appendingPathComponent("paper.json"))
    try write(Data(doc.text.utf8), folder.appendingPathComponent("paper.txt"))
    let records = environment ? ["paper": EnvironmentRecord(macOS: macOS, fonts: [])] : [:]
    try write(try encoded(records), folder.appendingPathComponent("environment.json"))
    if let meta { try write(try encoded(meta), folder.appendingPathComponent("meta.json")) }
}

private let paperCase = [
    SnapshotCase(id: "paper", kind: .document, input: "Samples/sample.md", arguments: [], tags: [])
]

@Test("検査は meta.json のある基準で環境の記録の欠けと macOS の食い違いを誤りにする")
func verifyStrict() throws {
    let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: base) }
    try numericFolder(base, macOS: "Version 27.1 (Build B27)", meta: meta(major: 27))
    #expect(try verify(base: base, cases: paperCase, repository: nil).filter(\.error).isEmpty)
    try numericFolder(base, macOS: "Version 27.1 (Build B27)", meta: meta(major: 27), environment: false)
    let missing = try verify(base: base, cases: paperCase, repository: nil)
    #expect(missing.contains { $0.error && $0.message.contains("no environment record for paper") })
    try numericFolder(base, macOS: "Version 26.6.2 (Build 25G83)", meta: meta(major: 27))
    let mixed = try verify(base: base, cases: paperCase, repository: nil)
    #expect(mixed.contains { $0.error && $0.message.contains("meta.json says macOS 27") })
    try fm.removeItem(at: base.appendingPathComponent("baseline/2x/paper.txt"))
    let broken = try verify(base: base, cases: paperCase, repository: nil)
    #expect(broken.contains { $0.error && $0.message.contains(".json without .txt") })
}

@Test("meta.json のない古い基準は警告にとどめ、画像側の meta.json と食い違えば誤りにする")
func verifyLegacyAndCrossCheck() throws {
    let repo = try repository()
    defer { try? fm.removeItem(at: repo.deletingLastPathComponent()) }
    let base = repo.appendingPathComponent("Snapshots")
    try numericFolder(base, macOS: "Version 26.6.2 (Build 25G83)", meta: nil, environment: false)
    let legacy = try verify(base: base, cases: paperCase, repository: nil)
    #expect(legacy.allSatisfy { !$0.error } && legacy.contains { $0.message.contains("no meta.json") })
    let store = Store(root: repo.deletingLastPathComponent().appendingPathComponent("store"))
    let baselines = try BaselineRepository(git: Git(repo: repo), store: store)
    try numericFolder(base, macOS: "Version 27.1 (Build B27)", meta: meta(major: 27, commit: "abc"))
    try approve(store, major: 27, image: "pixels", commit: "other")
    try baselines.commit(major: 27, scale: 2, message: "baseline")
    let crossed = try verify(base: base, cases: paperCase, repository: baselines)
    #expect(crossed.contains { $0.error && $0.message.contains("differs from refs/snapshots/baseline") })
    try approve(store, major: 27, image: "pixels", commit: "abc")
    try baselines.commit(major: 27, scale: 2, message: "baseline")
    #expect(try verify(base: base, cases: paperCase, repository: baselines).filter(\.error).isEmpty)
}

@Test("終了コードは OS の食い違いを4、基準の欠けを3、差を1にする")
func exitCodes() {
    let tolerance = Tolerance(channel: 8, areaRatio: 0.0005, tile: 8, luminance: 12, shiftPt: 0.5)
    func report(_ status: Status, baseline: Double? = 2) -> Report {
        Report(
            cases: [CaseReport(id: "a", kind: .ui, tags: [], status: status)], tolerances: tolerance, runScale: 2,
            baselineScale: baseline)
    }
    #expect(report(.identical).exitCode == 0)
    #expect(report(.noise).exitCode == 0)
    #expect(report(.unavailable).exitCode == 0)
    #expect(report(.changed).exitCode == 1)
    #expect(report(.missingVisual).exitCode == 3)
    #expect(report(.identical, baseline: nil).exitCode == 3)
    #expect(report(.osMismatch).exitCode == 4)
    var mismatch = report(.identical)
    mismatch.osMismatch = true
    #expect(mismatch.exitCode == 4)
}
