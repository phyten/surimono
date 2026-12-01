import Foundation
import Testing

@testable import Snapshots

private func repository() throws -> URL { try scratchRepository() }

private func meta(major: Int, commit: String = "abc") -> BaselineMeta {
    BaselineMeta(
        macOS: "\(major).1", build: "B\(major)", major: major, scale: 2, sourceCommit: commit, dirty: false,
        date: "2026-12-01T00:00:00Z", manifestSHA256: "manifest", cases: ["window"])
}

/// Writes an approved visual folder into the store, as `promote` stages it.
private func approve(_ store: Store, major: Int, image: String, commit: String = "abc") throws {
    let folder = store.visual(major: major, scale: 2)
    try? fm.removeItem(at: folder)
    try write(Data(image.utf8), folder.appendingPathComponent("window@2x.png"))
    try write(try encoded(meta(major: major, commit: commit)), folder.appendingPathComponent("meta.json"))
}

/// Approves a folder and moves the ref, as an approval does after staging.
@discardableResult
private func commit(
    _ baselines: BaselineRepository, major: Int, image: String, commit source: String = "abc"
) throws -> String {
    try approve(baselines.store, major: major, image: image, commit: source)
    let prepared = try baselines.prepare(
        major: major, scale: 2, folder: baselines.store.visual(major: major, scale: 2), message: image)
    try baselines.switchRef(to: prepared)
    return prepared.commit
}

/// A bare remote named origin for `repo`, at `<scratch>/remote.git`.
private func addRemote(_ repo: URL) throws -> URL {
    let remote = repo.deletingLastPathComponent().appendingPathComponent("remote.git")
    try Git(repo: repo.deletingLastPathComponent()).run(["init", "--quiet", "--bare", remote.path])
    try Git(repo: repo).run(["remote", "add", "origin", remote.path])
    return remote
}

/// Another machine: a clone of the remote with its own store, which approves and publishes a folder.
private func publishFromAnotherMachine(remote: URL, major: Int, image: String) throws -> String {
    let scratch = remote.deletingLastPathComponent()
    let other = scratch.appendingPathComponent("clone-" + UUID().uuidString)
    try Git(repo: scratch).run(["clone", "--quiet", remote.path, other.path])
    try Git(repo: other).run(["config", "user.name", "Fixture"])
    try Git(repo: other).run(["config", "user.email", "fixture@example.invalid"])
    let baselines = try BaselineRepository(
        git: Git(repo: other), store: Store(root: scratch.appendingPathComponent("store-" + UUID().uuidString)))
    _ = try baselines.fetch()
    try commit(baselines, major: major, image: image)
    guard case .ready(let plan) = try baselines.publishPlan() else { throw SnapshotError("nothing to publish") }
    try Git(repo: other).run(Array(plan.command.dropFirst()))
    try baselines.markPublished(plan.commit)
    return plan.commit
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

@Test("worktree に残った古い run と画像の基準を保管場所へ移し、その worktree の最新 run を引き継ぐ")
func legacyMigration() throws {
    let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: base) }
    let store = Store(root: base.appendingPathComponent("store"))
    try write(Data("{}".utf8), base.appendingPathComponent("Snapshots/.runs/20261201-a/run.json"))
    try write(Data("20261201-a\n".utf8), base.appendingPathComponent("Snapshots/.runs/latest"))
    try write(Data("x".utf8), base.appendingPathComponent("Snapshots/.baseline-visual/2x/a.pdf"))
    try store.migrateLegacy(from: base.appendingPathComponent("Snapshots"), repo: base)
    #expect(fm.fileExists(atPath: store.runs.appendingPathComponent("20261201-a/run.json").path))
    #expect(!fm.fileExists(atPath: base.appendingPathComponent("Snapshots/.runs").path))
    #expect(!fm.fileExists(atPath: base.appendingPathComponent("Snapshots/.baseline-visual").path))
    #expect(try String(contentsOf: store.latest(for: base), encoding: .utf8) == "20261201-a\n")
    let legacy = try fm.contentsOfDirectory(atPath: store.root.appendingPathComponent("legacy").path)
    #expect(legacy.count == 1 && legacy[0].hasPrefix("baseline-visual-"))
}

@Test("新しい最新 run の記録がある worktree では、移した古い run を最新にしない")
func legacyMigrationKeepsLatest() throws {
    let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: base) }
    let store = Store(root: base.appendingPathComponent("store"))
    try write(Data("20261202-b\n".utf8), store.latest(for: base))
    try write(Data("{}".utf8), base.appendingPathComponent("Snapshots/.runs/20261201-a/run.json"))
    try write(Data("20261201-a\n".utf8), base.appendingPathComponent("Snapshots/.runs/latest"))
    try store.migrateLegacy(from: base.appendingPathComponent("Snapshots"), repo: base)
    #expect(try String(contentsOf: store.latest(for: base), encoding: .utf8) == "20261202-b\n")
}

@Test("基準の更新は親のないコミットで ref を置き換え、ほかの macOS のフォルダーを引き継ぎ、最初の土台を覚える")
func replacingCommits() throws {
    let repo = try repository()
    defer { try? fm.removeItem(at: repo.deletingLastPathComponent()) }
    let git = Git(repo: repo)
    let store = Store(root: repo.deletingLastPathComponent().appendingPathComponent("store"))
    let baselines = try BaselineRepository(git: git, store: store)
    let first = try commit(baselines, major: 27, image: "first")
    #expect(
        try baselines.pending()
            == PendingState(local: first, base: nil, folders: ["27/2x"], remote: "origin", baseTrees: [:]))
    try commit(baselines, major: 26, image: "older")
    let third = try commit(baselines, major: 27, image: "replaced", commit: "def")
    #expect(try git.run(["rev-list", "--count", third]) == "1")
    #expect(try git.run(["rev-parse", "\(third)^@"]).isEmpty)
    #expect(try git.run(["show", "\(third):26/2x/window@2x.png"]) == "older")
    #expect(try git.run(["show", "\(third):27/2x/window@2x.png"]) == "replaced")
    #expect(
        try git.run(["ls-tree", "-r", "--name-only", third]).split(separator: "\n") == [
            "26/2x/meta.json", "26/2x/window@2x.png", "27/2x/meta.json", "27/2x/window@2x.png",
        ])
    #expect(try git.run(["show-ref", "--hash", "refs/snapshots/baseline"]) == third)
    #expect(
        try baselines.pending()
            == PendingState(local: third, base: nil, folders: ["26/2x", "27/2x"], remote: "origin", baseTrees: [:]))
    #expect(try baselines.meta(major: 27, scale: 2)?.sourceCommit == "def")
    #expect(!(try git.run(["for-each-ref", "refs/heads"]).contains("snapshots")))
}

@Test("ref が準備の後に動いていれば切り替えを拒み、ref も未公開の記録も変えない")
func switchDetectsConcurrentUpdate() throws {
    let repo = try repository()
    defer { try? fm.removeItem(at: repo.deletingLastPathComponent()) }
    let store = Store(root: repo.deletingLastPathComponent().appendingPathComponent("store"))
    let baselines = try BaselineRepository(git: Git(repo: repo), store: store)
    try approve(store, major: 27, image: "mine")
    let prepared = try baselines.prepare(major: 27, scale: 2, folder: store.visual(major: 27, scale: 2), message: "m")
    let other = try commit(baselines, major: 26, image: "theirs")
    #expect(throws: SnapshotError.self) { try baselines.switchRef(to: prepared) }
    #expect(try baselines.tip() == other)
    #expect(try baselines.pending()?.local == other)
}

@Test("ref の中身を保管場所へ取り出し、同じ木なら再利用し、その OS のフォルダーがなければ nil を返す")
func extraction() throws {
    let repo = try repository()
    defer { try? fm.removeItem(at: repo.deletingLastPathComponent()) }
    let store = Store(root: repo.deletingLastPathComponent().appendingPathComponent("store"))
    let baselines = try BaselineRepository(git: Git(repo: repo), store: store)
    #expect(try baselines.extract(major: 27, scale: 2) == nil)
    try commit(baselines, major: 27, image: "pixels")
    try fm.removeItem(at: store.baselines)
    let folder = try #require(try baselines.extract(major: 27, scale: 2))
    #expect(try String(contentsOf: folder.appendingPathComponent("window@2x.png"), encoding: .utf8) == "pixels")
    #expect(try baselines.extract(major: 27, scale: 2)?.path == folder.path)
    #expect(try baselines.extract(major: 26, scale: 2) == nil)
    #expect(try baselines.extract(major: 27, scale: 1) == nil)
}

@Test("書き換える ref はスナップショット用の名前空間と文書化したブランチに限り、リモートは設定済みの名前に限る")
func refAndRemoteValidation() throws {
    let repo = try repository()
    defer { try? fm.removeItem(at: repo.deletingLastPathComponent()) }
    let store = Store(root: repo.deletingLastPathComponent().appendingPathComponent("store"))
    func make(_ env: [String: String]) throws -> BaselineRepository {
        try BaselineRepository(git: Git(repo: repo), store: store, environment: env)
    }
    for bad in ["refs/heads/master", "refs/tags/v1", "refs/snapshots/a..b", "refs/snapshots/x.lock", "HEAD"] {
        #expect(throws: SnapshotError.self, "\(bad)") { try make(["SNAPSHOT_BASELINE_REF": bad]) }
    }
    #expect(try make(["SNAPSHOT_BASELINE_REF": "refs/snapshots/other"]).ref == "refs/snapshots/other")
    #expect(try make(["SNAPSHOT_BASELINE_REF": "refs/heads/snapshots-baseline"]).ref == "refs/heads/snapshots-baseline")
    #expect(throws: SnapshotError.self) { try make(["SNAPSHOT_REMOTE": "--upload-pack=touch x"]) }
    #expect(throws: SnapshotError.self) { try make(["SNAPSHOT_REMOTE": "nowhere"]).fetch() }
}

@Test("未公開の記録は git の共通ディレクトリにあり、別の SNAPSHOT_STORE からの取得でも手元の承認を上書きしない")
func pendingStateSharedAcrossStores() throws {
    let repo = try repository()
    let scratch = repo.deletingLastPathComponent()
    defer { try? fm.removeItem(at: scratch) }
    let remote = try addRemote(repo)
    let published = try publishFromAnotherMachine(remote: remote, major: 26, image: "theirs")
    let first = try BaselineRepository(git: Git(repo: repo), store: Store(root: scratch.appendingPathComponent("a")))
    let local = try commit(first, major: 27, image: "mine")
    let second = try BaselineRepository(git: Git(repo: repo), store: Store(root: scratch.appendingPathComponent("b")))
    #expect(try second.pending()?.local == local)
    #expect(try second.fetch() == .keptUnpublished(local: local, remote: published))
    #expect(try second.tip() == local)
}

@Test("記録のない手元の ref が取得済みの版とも違えば、取得で上書きしない")
func fetchLeavesUnknownLocalRef() throws {
    let repo = try repository()
    defer { try? fm.removeItem(at: repo.deletingLastPathComponent()) }
    let remote = try addRemote(repo)
    let published = try publishFromAnotherMachine(remote: remote, major: 26, image: "theirs")
    let baselines = try BaselineRepository(
        git: Git(repo: repo), store: Store(root: repo.deletingLastPathComponent().appendingPathComponent("store")))
    let head = try Git(repo: repo).run(["rev-parse", "HEAD"])
    try Git(repo: repo).run(["update-ref", baselines.ref, head])
    #expect(try baselines.fetch() == .diverged(local: head, remote: published))
    #expect(try baselines.tip() == head)
    try Git(repo: repo).run(["update-ref", "-d", baselines.ref])
    #expect(try baselines.fetch() == .updated(published))
    #expect(try baselines.fetch() == .unchanged(published))
}

@Test("公開はリモートが承認の土台から動いていれば拒み、載せ直すと他の機械のフォルダーを残したまま公開できる")
func publishRefusesMovedRemoteAndRebases() throws {
    let repo = try repository()
    let scratch = repo.deletingLastPathComponent()
    defer { try? fm.removeItem(at: scratch) }
    let remote = try addRemote(repo)
    let baselines = try BaselineRepository(
        git: Git(repo: repo), store: Store(root: scratch.appendingPathComponent("store")))
    #expect(try baselines.fetch() == .missingOnRemote)
    let local = try commit(baselines, major: 27, image: "mine")
    guard case .ready(let first) = try baselines.publishPlan() else { throw SnapshotError("expected a plan") }
    #expect(first.base == nil && first.commit == local)
    #expect(
        first.command == [
            "git", "push", "--force-with-lease=refs/snapshots/baseline:", "origin", "\(local):refs/snapshots/baseline",
        ])
    #expect(first.folders.map(\.0) == ["27/2x"] && first.folders[0].1?.major == 27)
    // Another machine publishes first.
    let theirs = try publishFromAnotherMachine(remote: remote, major: 26, image: "theirs")
    let refusal = #expect(throws: ExitError.self) { try baselines.publishPlan() }
    #expect(refusal?.code == 2 && refusal?.description.contains("snapshots-rebase") == true)
    #expect(try baselines.fetch() == .keptUnpublished(local: local, remote: theirs))
    let rebased = try baselines.rebase()
    let git = Git(repo: repo)
    #expect(try git.run(["rev-parse", "\(rebased)^@"]).isEmpty)
    #expect(try git.run(["show", "\(rebased):26/2x/window@2x.png"]) == "theirs")
    #expect(try git.run(["show", "\(rebased):27/2x/window@2x.png"]) == "mine")
    guard case .ready(let plan) = try baselines.publishPlan() else { throw SnapshotError("expected a plan") }
    #expect(plan.base == theirs && plan.commit == rebased)
    #expect(plan.command[2] == "--force-with-lease=refs/snapshots/baseline:\(theirs)")
    try git.run(Array(plan.command.dropFirst()))
    try baselines.markPublished(plan.commit)
    #expect(try baselines.pending() == nil)
    #expect(try baselines.fetch() == .unchanged(rebased))
    guard case .published(let done) = try baselines.publishPlan() else { throw SnapshotError("expected published") }
    #expect(done == rebased)
}

@Test("載せ直しは、承認の後にリモートが同じフォルダーを変えていれば上書きせず拒む")
func rebaseRefusesSameFolderChange() throws {
    let repo = try repository()
    let scratch = repo.deletingLastPathComponent()
    defer { try? fm.removeItem(at: scratch) }
    let remote = try addRemote(repo)
    let first = try publishFromAnotherMachine(remote: remote, major: 27, image: "first")
    let baselines = try BaselineRepository(
        git: Git(repo: repo), store: Store(root: scratch.appendingPathComponent("store")))
    #expect(try baselines.fetch() == .updated(first))
    let local = try commit(baselines, major: 27, image: "mine")
    let firstTree = try Git(repo: repo).run(["rev-parse", "\(first):27/2x"])
    #expect(try baselines.pending()?.baseTrees == ["27/2x": firstTree])
    _ = try publishFromAnotherMachine(remote: remote, major: 27, image: "theirs")
    let record = try #require(try Git(repo: repo).resolve(baselines.stateRef))
    let refusal = #expect(throws: ExitError.self) { try baselines.rebase() }
    #expect(refusal?.code == 2 && refusal?.description.contains("changed 27/2x") == true)
    #expect(refusal?.description.contains("make snapshots-discard APPROVAL=\(local):\(record)") == true)
    #expect(try baselines.tip() == local)
    #expect(try baselines.pending()?.local == local)
}

@Test("破棄は拒否のときに示した承認だけを消し、その後に作られた承認は残す")
func discardOnlyThePrintedApproval() throws {
    let repo = try repository()
    defer { try? fm.removeItem(at: repo.deletingLastPathComponent()) }
    let store = Store(root: repo.deletingLastPathComponent().appendingPathComponent("store"))
    let baselines = try BaselineRepository(git: Git(repo: repo), store: store)
    let git = Git(repo: repo)
    let refused = try commit(baselines, major: 27, image: "refused")
    let refusedRecord = try #require(try git.resolve(baselines.stateRef))
    // Another worktree approves after the refusal was printed.
    let newer = try commit(baselines, major: 26, image: "newer")
    let refusal = #expect(throws: ExitError.self) { try baselines.discard(local: refused, record: refusedRecord) }
    #expect(refusal?.description.contains("Nothing was discarded") == true)
    #expect(try baselines.tip() == newer && baselines.pending()?.local == newer)
    try baselines.discard(local: newer, record: try #require(try git.resolve(baselines.stateRef)))
    #expect(try baselines.tip() == nil && git.resolve(baselines.stateRef) == nil)
}

@Test("片方の ref だけが動いて止まった載せ直しは、次の実行でもう片方を進めて片付ける")
func interruptedRebaseIsRepaired() throws {
    let repo = try repository()
    let scratch = repo.deletingLastPathComponent()
    defer { try? fm.removeItem(at: scratch) }
    let remote = try addRemote(repo)
    let baselines = try BaselineRepository(
        git: Git(repo: repo), store: Store(root: scratch.appendingPathComponent("store")))
    try commit(baselines, major: 27, image: "mine")
    let theirs = try publishFromAnotherMachine(remote: remote, major: 26, image: "theirs")
    let moves = try baselines.planRebase()
    try write(
        try encoded(ApprovalJournal(id: "rebase-test", moves: moves, pairs: [])), ApprovalJournal.file(baselines))
    try baselines.apply([moves[0]])
    #expect(try baselines.pending() == nil)
    #expect(try baselines.recover()?.hasPrefix("Finished") == true)
    #expect(try baselines.tip() == moves[0].new)
    #expect(try baselines.pending()?.base == theirs)
    #expect(!fm.fileExists(atPath: ApprovalJournal.file(baselines).path))
}

@Test("未公開の承認は持ち主のリモートだけが動かせ、別のリモートからの承認・載せ直し・公開を拒む")
func pendingOwnedByOneRemote() throws {
    let repo = try repository()
    let scratch = repo.deletingLastPathComponent()
    defer { try? fm.removeItem(at: scratch) }
    _ = try addRemote(repo)
    let backup = scratch.appendingPathComponent("backup.git")
    try Git(repo: scratch).run(["init", "--quiet", "--bare", backup.path])
    try Git(repo: repo).run(["remote", "add", "backup", backup.path])
    let store = Store(root: scratch.appendingPathComponent("store"))
    let origin = try BaselineRepository(git: Git(repo: repo), store: store)
    let local = try commit(origin, major: 27, image: "mine")
    let other = try BaselineRepository(git: Git(repo: repo), store: store, environment: ["SNAPSHOT_REMOTE": "backup"])
    for attempt in [
        { try commit(other, major: 26, image: "other") }, { try other.rebase() },
        {
            guard case .ready(let plan) = try other.publishPlan() else { return "" }
            return plan.commit
        },
    ] as [() throws -> String] {
        let refusal = #expect(throws: ExitError.self) { _ = try attempt() }
        #expect(refusal?.description.contains("belongs to origin") == true)
    }
    #expect(try origin.tip() == local && origin.pending()?.remote == "origin")
}

@Test("未公開の記録の更新に失敗すれば、基準の ref も動かさない")
func refAndRecordMoveTogether() throws {
    let repo = try repository()
    defer { try? fm.removeItem(at: repo.deletingLastPathComponent()) }
    let store = Store(root: repo.deletingLastPathComponent().appendingPathComponent("store"))
    let baselines = try BaselineRepository(git: Git(repo: repo), store: store)
    let first = try commit(baselines, major: 27, image: "first")
    let lock = repo.appendingPathComponent(".git/refs/snapshots-state/snapshots/baseline.lock")
    try write(Data(), lock)
    #expect(throws: SnapshotError.self) { try commit(baselines, major: 26, image: "second") }
    try fm.removeItem(at: lock)
    #expect(try baselines.tip() == first)
    #expect(try baselines.pending()?.local == first)
}

@Test("チェックの取得は画像の基準がなくても撮影へ進み、更新の外では終了コード3で止まる")
func fetchStepAllowsMissingBaseline() throws {
    let repo = try repository()
    defer { try? fm.removeItem(at: repo.deletingLastPathComponent()) }
    _ = try addRemote(repo)
    let baselines = try BaselineRepository(
        git: Git(repo: repo), store: Store(root: repo.deletingLastPathComponent().appendingPathComponent("store")))
    #expect(try runFetch(repository: baselines, major: 27, scale: 2, allowMissing: true) == 0)
    let refusal = #expect(throws: ExitError.self) {
        try runFetch(repository: baselines, major: 27, scale: 2, allowMissing: false)
    }
    #expect(refusal?.code == 3)
    try commit(baselines, major: 27, image: "pixels")
    #expect(try runFetch(repository: baselines, major: 27, scale: 2, allowMissing: false) == 0)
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

@Test("meta.json のない古い基準は警告にとどめ、画像側の meta.json との食い違いは既定で警告、STRICT=1 で誤りにする")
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
    try commit(baselines, major: 27, image: "pixels", commit: "other")
    let relaxed = try verify(base: base, cases: paperCase, repository: baselines)
    #expect(relaxed.filter(\.error).isEmpty)
    #expect(relaxed.contains { !$0.error && $0.message.contains("differs from refs/snapshots/baseline") })
    let strict = try verify(base: base, cases: paperCase, repository: baselines, strict: true)
    #expect(strict.contains { $0.error && $0.message.contains("differs from refs/snapshots/baseline") })
    try commit(baselines, major: 27, image: "pixels", commit: "abc")
    #expect(try verify(base: base, cases: paperCase, repository: baselines, strict: true).filter(\.error).isEmpty)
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
