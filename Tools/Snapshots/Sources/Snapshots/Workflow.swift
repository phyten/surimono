import AppKit
import Darwin
import Foundation

func swapDirectory(_ staged: URL, into dest: URL) throws {
    if try exchange(staged, dest) { try fm.removeItem(at: staged) }
}

/// Puts `staged` at `dest`. Returns true when `dest` existed: `staged` then holds the previous contents.
@discardableResult
func exchange(_ staged: URL, _ dest: URL) throws -> Bool {
    if fm.fileExists(atPath: dest.path) {
        guard renamex_np(staged.path, dest.path, UInt32(RENAME_SWAP)) == 0 else { throw POSIXError(.EIO) }
        return true
    }
    try fm.moveItem(at: staged, to: dest)
    return false
}

/// One approval: the numeric half on master, the visual half on the baseline ref.
struct Approval {
    let numeric: NumericBaseline
    /// The extracted visual baseline of the store ref, nil when the ref has none for this macOS and scale.
    let existingVisual: URL?
    let rebaseline: Bool
    let manifest: [SnapshotCase]
    let manifestSHA256: String
    var date = Date()
    var approvalID = UUID().uuidString.lowercased()
    /// Tests stop the switch after a step ("numeric", "visual" or "ref") as a crash would: no rollback, journal kept.
    var stopAfter: String? = nil
}

/// Raised by `Approval.stopAfter`.
struct ApprovalStopped: Error {}

/// Written before an approval switches anything, removed when it is finished or rolled back. If the process dies in
/// between, `recoverApproval` finishes or undoes the switch from it.
struct ApprovalJournal: Codable, Equatable {
    struct Pair: Codable, Equatable {
        /// Holds the new data before the switch and the previous data after it.
        let stage: String
        let target: String
        let existed: Bool
    }
    let approvalID: String
    let ref: String
    let commit: String
    let previous: String?
    let pairs: [Pair]

    static func file(_ repository: BaselineRepository) -> URL {
        repository.state.appendingPathComponent("approval-journal.json")
    }
}

/// Finishes an approval whose ref transaction went through, or puts the previous folders back when it did not.
func recoverApproval(repository: BaselineRepository) throws -> String? {
    let file = ApprovalJournal.file(repository)
    guard fm.fileExists(atPath: file.path) else { return nil }
    let journal = try read(ApprovalJournal.self, file)
    if try repository.git.resolve(journal.ref + "^{commit}") == journal.commit {
        for pair in journal.pairs { try? fm.removeItem(at: URL(fileURLWithPath: pair.stage)) }
        try fm.removeItem(at: file)
        return "Finished the interrupted approval \(journal.approvalID): the baseline ref already moved."
    }
    for pair in journal.pairs.reversed() {
        let stage = URL(fileURLWithPath: pair.stage)
        let target = URL(fileURLWithPath: pair.target)
        // The new data carries the approval's ID in meta.json: that tells whether this pair was switched.
        let switched =
            (try? read(BaselineMeta.self, target.appendingPathComponent("meta.json")))?.approvalID
            == journal.approvalID
        if switched {
            if pair.existed { try exchange(stage, target) } else { try fm.moveItem(at: target, to: stage) }
        }
        try? fm.removeItem(at: stage)
    }
    try fm.removeItem(at: file)
    return "Undid the interrupted approval \(journal.approvalID): the previous baselines are back."
}

struct ApprovalResult {
    let meta: BaselineMeta
    let commit: String
}

/// Approves rows of a run. Everything is staged and the commit object is created first; only then are the numeric
/// folder, the visual folder and the ref switched, and a failure while switching puts the previous ones back.
func promote(
    _ approval: Approval, dir: URL, runName: String, run: Run, rows: [RunCase], report: Report,
    repository: BaselineRepository
) throws -> ApprovalResult {
    guard let system = run.system else { throw SnapshotError("run.json records no macOS version") }
    guard report.runScale == run.displayScale, report.against == nil, report.run == nil || report.run == runName
    else { throw SnapshotError("Regenerate snapshots-report against the baseline for this run before approval") }
    guard run.purpose != .reference, !runName.hasPrefix("ref-") else {
        throw ExitError(2, "\(runName) is a reference run. Reference runs are for comparison only, never approved.")
    }
    let definitions = Dictionary(approval.manifest.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    for row in rows where definitions[row.item.id] != row.item {
        throw ExitError(
            2, "\(row.item.id) changed in cases.json since \(runName) was captured. Capture it again before approval.")
    }
    let numeric = approval.numeric
    guard report.numericDigest == (try directoryDigest(numeric.directory)),
        report.visualDigest == (try approval.existingVisual.flatMap { try directoryDigest($0) })
    else {
        throw ExitError(
            2, "The baseline changed after this report was generated. Run make snapshots-report again and review it.")
    }
    if approval.rebaseline {
        let all = Set(approval.manifest.map(\.id))
        guard Set(rows.map(\.item.id)) == all else {
            throw ExitError(
                2,
                "REBASELINE=1 replaces every case at once. Capture all \(all.count) cases without ONLY, then approve.")
        }
    } else {
        // Builds within one macOS major version share a baseline.
        guard numeric.exists, numeric.major == system.major else {
            throw ExitError(
                4,
                "The numeric baseline is from \(numeric.summary); this run is \(system.label). Partial approval across macOS major versions is refused. Re-baseline every case at once with REBASELINE=1."
            )
        }
        guard let existing = approval.existingVisual else {
            throw ExitError(
                3,
                "No visual baseline for macOS \(system.major) at \(scaleFolder(run.displayScale)). Approve every case at once with REBASELINE=1."
            )
        }
        let visualMeta = try? read(BaselineMeta.self, existing.appendingPathComponent("meta.json"))
        guard let id = numeric.meta?.approvalID, id == visualMeta?.approvalID else {
            throw ExitError(
                3,
                "The numeric baseline and the visual baseline come from different approvals. Re-baseline every case at once with REBASELINE=1."
            )
        }
    }
    let visual = repository.store.visual(major: system.major, scale: run.displayScale)
    try fm.createDirectory(at: visual.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fm.createDirectory(at: numeric.directory.deletingLastPathComponent(), withIntermediateDirectories: true)
    // Stage beside each target, so every switch is a rename on one filesystem.
    let visualStage = visual.deletingLastPathComponent().appendingPathComponent(".staging-" + UUID().uuidString)
    let numericStage = numeric.directory.deletingLastPathComponent().appendingPathComponent(
        "." + numeric.directory.lastPathComponent + ".staging-" + UUID().uuidString)
    var keepStages = false
    defer {
        if !keepStages {
            try? fm.removeItem(at: visualStage)
            try? fm.removeItem(at: numericStage)
        }
    }
    if !approval.rebaseline, let existing = approval.existingVisual {
        try fm.copyItem(at: existing, to: visualStage)
    } else {
        try fm.createDirectory(at: visualStage, withIntermediateDirectories: true)
    }
    if !approval.rebaseline, numeric.exists {
        try fm.copyItem(at: numeric.directory, to: numericStage)
    } else {
        try fm.createDirectory(at: numericStage, withIntermediateDirectories: true)
    }
    var sources = try visualSources(visualStage)
    var environment = approval.rebaseline ? [:] : numeric.environment
    for row in rows {
        let item = row.item
        if let error = row.error { throw SnapshotError("\(item.id): \(error)") }
        if let reason = row.unavailable { throw SnapshotError("\(item.id) is unavailable: \(reason)") }
        if row.capture?.stable == false { throw SnapshotError("Unstable UI capture: \(item.id)") }
        guard let review = report.cases.first(where: { $0.id == item.id }),
            ![.error, .unavailable, .unstable].contains(review.status), review.referenceError == nil
        else { throw SnapshotError("Missing or failed report for \(item.id)") }
        let name = visualName(item, scale: row.scale)
        let input = dir.appendingPathComponent(item.id)
        let contents = try Data(
            contentsOf: input.appendingPathComponent(item.kind == .document ? "document.pdf" : name))
        if item.kind == .document {
            var doc = try read(Document.self, input.appendingPathComponent("document.json"))
            let text = try Data(contentsOf: input.appendingPathComponent("document.txt"))
            guard digest(text) == doc.textSHA256 else { throw SnapshotError("Run text mismatch: \(item.id)") }
            doc.fidelity = review.fidelity?.metrics
            try write(try encoded(doc), numericStage.appendingPathComponent(item.id + ".json"))
            try write(text, numericStage.appendingPathComponent(item.id + ".txt"))
            // Per-case environments stay accurate after a partial approval from another build of the same major.
            environment[item.id] = EnvironmentRecord(macOS: run.macOS, fonts: doc.fonts)
        }
        try write(contents, visualStage.appendingPathComponent(name))
        sources[name] = run.commit + (run.dirty ? " (dirty)" : "")
    }
    let stored = Set(try fm.contentsOfDirectory(atPath: visualStage.path))
    let meta = BaselineMeta(
        macOS: system.version, build: system.build, major: system.major, scale: run.displayScale,
        sourceCommit: run.commit, dirty: run.dirty, date: ISO8601DateFormatter().string(from: approval.date),
        manifestSHA256: approval.manifestSHA256,
        cases: approval.manifest.filter { item in
            stored.contains(visualName(item, scale: item.kind == .ui ? run.displayScale : nil))
                || rows.contains { $0.item.id == item.id }
        }.map(\.id).sorted(), approvalID: approval.approvalID)
    try write(try encoded(sources), visualStage.appendingPathComponent("sources.json"))
    try write(try encoded(meta), visualStage.appendingPathComponent("meta.json"))
    try write(try encoded(environment), numericStage.appendingPathComponent("environment.json"))
    try write(try encoded(meta), numericStage.appendingPathComponent("meta.json"))
    let message = """
        スナップショットの基準を更新する（macOS \(meta.macOS) · \(scaleFolder(meta.scale))）

        元のコミット: \(meta.sourceCommit)\(meta.dirty ? "（未コミットの変更あり）" : "")
        macOS: \(meta.macOS) (\(meta.build))
        \(approval.rebaseline ? "全件の撮り直し" : "部分承認"): \(rows.count) 件 / 基準の件数: \(meta.cases.count) 件
        承認 ID: \(approval.approvalID)
        """
    let prepared = try repository.prepare(
        major: system.major, scale: run.displayScale, folder: visualStage, message: message)
    let pairs = [("numeric", numericStage, numeric.directory), ("visual", visualStage, visual)]
    let journal = ApprovalJournal(
        approvalID: approval.approvalID, ref: repository.ref, commit: prepared.commit, previous: prepared.previous,
        pairs: pairs.map { .init(stage: $0.1.path, target: $0.2.path, existed: fm.fileExists(atPath: $0.2.path)) })
    let journalFile = ApprovalJournal.file(repository)
    try write(try encoded(journal), journalFile)
    func step(_ name: String) throws {
        if approval.stopAfter == name {
            keepStages = true
            throw ApprovalStopped()
        }
    }
    var undo: [(String, () throws -> Void)] = []
    do {
        for (name, stage, target) in pairs {
            if try exchange(stage, target) {
                undo.append((target.path, { try exchange(stage, target) }))
            } else {
                undo.append((target.path, { try fm.moveItem(at: target, to: stage) }))
            }
            try step(name)
        }
        try repository.switchRef(to: prepared)
        try step("ref")
    } catch let stopped as ApprovalStopped {
        throw stopped
    } catch {
        for (target, restore) in undo.reversed() {
            do { try restore() } catch let failure {
                keepStages = true
                FileHandle.standardError.write(
                    Data(
                        "snapshots: could not restore \(target) (\(failure)); the previous data is in \(numericStage.path) and \(visualStage.path)\n"
                            .utf8))
            }
        }
        if !keepStages { try? fm.removeItem(at: journalFile) }
        throw error
    }
    try? fm.removeItem(at: journalFile)
    return ApprovalResult(meta: meta, commit: prepared.commit)
}

/// The fetch step of the check and update entry points. With `allowMissing`, a missing visual baseline only prints a
/// notice and the report decides the exit code.
func runFetch(repository: BaselineRepository, major: Int, scale: Double, allowMissing: Bool) throws -> Int32 {
    let name = repository.remote
    switch try repository.fetch() {
    case .updated(let commit): print("Baseline \(repository.ref) updated to \(commit.prefix(10))")
    case .unchanged(let commit): print("Baseline \(repository.ref) is current at \(commit.prefix(10))")
    case .keptUnpublished(let local, let remote):
        print(
            "Keeping the unpublished local baseline \(local.prefix(10)) (\(name) has \(remote.prefix(10))). make snapshots-publish pushes it."
        )
    case .diverged(let local, let remote):
        print(
            "The local \(repository.ref) (\(local.prefix(10))) is neither from \(name) (\(remote.prefix(10))) nor an unpublished approval; it was left alone. Inspect it, or delete it with git update-ref -d \(repository.ref) to follow \(name)."
        )
    case .missingOnRemote: print("\(name) has no \(repository.ref) yet")
    case .unreachable(let reason):
        print("Cannot fetch \(repository.ref) from \(name): \(reason). Using the local copy.")
    }
    guard try repository.meta(major: major, scale: scale) != nil else {
        let message =
            "No visual baseline for macOS \(major) at \(scaleFolder(scale)) on \(repository.ref). To create it: make snapshots-update, read report.html, approve every case with REBASELINE=1 make snapshots-approve, then make snapshots-publish."
        if allowMissing {
            print(message + " Capturing anyway; the report decides the result.")
            return 0
        }
        throw ExitError(3, message)
    }
    print("Visual baseline: macOS \(major) · \(scaleFolder(scale))")
    return 0
}

/// The one macOS major version of two self-check passes; passes from different majors are refused like AGAINST.
func selfCheckMajor(_ passes: [Run]) throws -> Int {
    let majors = passes.map { $0.system?.major }
    guard let first = majors.first, let major = first else {
        throw SnapshotError("run.json records no macOS version")
    }
    guard majors.allSatisfy({ $0 == major }) else {
        throw ExitError(
            4,
            "The passes were taken on macOS \(majors.map { $0.map(String.init) ?? "?" }.joined(separator: " and ")). Compare passes from the same macOS major version."
        )
    }
    return major
}

/// The baseline ref for `verify`. Outside a git checkout the ref check is skipped with a warning; inside one, a setup
/// error such as an invalid `SNAPSHOT_BASELINE_REF` is a warning by default and an error with `strict`.
func verifySetup(root: URL, environment: [String: String], strict: Bool) -> (BaselineRepository?, [VerifyIssue]) {
    let git = Git(repo: root)
    guard (try? git.attempt(["rev-parse", "--is-inside-work-tree"]).status) == 0 else {
        return (nil, [VerifyIssue(error: false, message: "Not a git checkout: the baseline ref check was skipped")])
    }
    do {
        let store = try Store.resolve(repo: root, environment: environment)
        return (try BaselineRepository(git: git, store: store, environment: environment), [])
    } catch {
        return (nil, [VerifyIssue(error: strict, message: "Cannot check the baseline ref: \(error)")])
    }
}

/// The run a report or approval reads: `RUN=<id>`, or the latest run of this worktree.
func selectedRun(store: Store, root: URL, environment: [String: String]) throws -> String {
    if let id = environment["RUN"], !id.isEmpty {
        guard validRunName(id) else { throw SnapshotError("Invalid RUN") }
        return id
    }
    let pointer = store.latest(for: root)
    guard let id = try? String(contentsOf: pointer, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    else { throw SnapshotError("No run from this worktree yet. Run make snapshots first.") }
    guard validRunName(id) else { throw SnapshotError("Invalid latest run pointer") }
    return id
}

@MainActor
private func mainScale() throws -> Double {
    guard let scale = NSScreen.screens.first?.backingScaleFactor else {
        throw SnapshotError("A logged-in graphical session is required")
    }
    return Double(scale)
}

@main
enum CLI {
    @MainActor static func main() {
        do { exit(try execute()) } catch let refusal as ExitError {
            FileHandle.standardError.write(Data("snapshots: \(refusal)\n".utf8))
            exit(refusal.code)
        } catch {
            FileHandle.standardError.write(Data("snapshots: \(error)\n".utf8))
            exit(2)
        }
    }
    @MainActor static func execute() throws -> Int32 {
        let args = Array(CommandLine.arguments.dropFirst())
        let root = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        let base = root.appendingPathComponent("Snapshots")
        let manifestData = try Data(contentsOf: base.appendingPathComponent("cases.json"))
        let cases = try SnapshotCase.parse(manifestData)
        let config = try read(Tolerance.self, base.appendingPathComponent("tolerances.json"))
        try config.validate()
        let env = ProcessInfo.processInfo.environment
        let only = (env["ONLY"] ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
        let selection = try select(cases, only: only)
        let git = Git(repo: root)

        if args.first == "verify" {
            // GUI-free and read-only: no lock, no migration.
            let strict = env["STRICT"] == "1"
            let (repository, notes) = verifySetup(root: root, environment: env, strict: strict)
            let issues = try notes + verify(base: base, cases: cases, repository: repository, strict: strict)
            for issue in issues { print((issue.error ? "error: " : "warning: ") + issue.message) }
            let errors = issues.filter(\.error).count
            print("Snapshot baselines: \(errors) errors, \(issues.count - errors) warnings")
            return errors > 0 ? 1 : 0
        }

        let store = try Store.resolve(repo: root, environment: env)
        let repository = try BaselineRepository(git: git, store: store, environment: env)
        let runs = store.runs
        try fm.createDirectory(at: runs, withIntermediateDirectories: true)
        // One lock per repository, beside the unpublished state, whatever SNAPSHOT_STORE says.
        try fm.createDirectory(at: repository.state, withIntermediateDirectories: true)
        let lock = open(repository.lock.path, O_CREAT | O_RDWR, 0o600)
        guard lock >= 0 else { throw SnapshotError("Cannot open snapshot lock") }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw SnapshotError("Another snapshot command is running") }
        try store.migrateLegacy(from: base, repo: root)
        if let recovered = try recoverApproval(repository: repository) { print(recovered) }

        switch args.first {
        case "selfcheck", "selfcheck-files":
            guard args.count == 3 else { throw SnapshotError("Expected two selfcheck arguments") }
            let ui = selection.filter { $0.kind == .ui }
            guard !ui.isEmpty else { throw SnapshotError("No UI cases selected") }
            let first: URL
            let second: URL
            var output: URL?
            if args[0] == "selfcheck-files" {
                guard validSelfCheckRun(args[1]), validSelfCheckRun(args[2]), args[1] != args[2] else {
                    throw SnapshotError("Expected two distinct runs or saved self-check passes")
                }
                first = runs.appendingPathComponent(args[1])
                second = runs.appendingPathComponent(args[2])
            } else {
                guard validID(args[2]) else { throw SnapshotError("Invalid run ID") }
                let folder = runs.appendingPathComponent("selfcheck-" + args[2])
                try fm.createDirectory(at: folder, withIntermediateDirectories: false)
                print("Self-check: \(folder.path)")
                first = folder.appendingPathComponent("first")
                second = folder.appendingPathComponent("second")
                for pass in [first, second] {
                    try fm.createDirectory(at: pass, withIntermediateDirectories: false)
                    let run = try capture(
                        root: root, app: URL(fileURLWithPath: args[1]), directory: pass,
                        cases: ui, source: root, historical: false)
                    try write(try encoded(run), pass.appendingPathComponent("run.json"))
                }
                output = folder.appendingPathComponent("selfcheck.json")
            }
            let passes = try [first, second].map { try read(Run.self, $0.appendingPathComponent("run.json")) }
            let scales = passes.map(\.displayScale)
            let major = try selfCheckMajor(passes)
            var visuals: [Double: URL] = [:]
            for scale in Set(scales) { visuals[scale] = try repository.extract(major: major, scale: scale) }
            let force = env["FORCE_SCALE"] == "1"
            print("Self-check passes: \(scales[0])× / \(scales[1])×" + (force ? " (forced comparison)" : ""))
            for scale in Set(scales).sorted() {
                print(
                    visuals[scale] != nil
                        ? "Visual baseline: macOS \(major) · \(scaleFolder(scale))"
                        : "No visual baseline for macOS \(major) at \(scaleFolder(scale)). make snapshots-check fetches it."
                )
            }
            let rows = try selfCheck(
                ui, first: first, second: second, tolerance: config, visualBaseline: { visuals[$0] },
                forceScale: force)
            if let output { try write(try encoded(rows), output) }
            for row in rows where row.fails || row.pixelStatus == .noise {
                let box = row.difference?.bounds.map { "bbox x=\($0.x) y=\($0.y) w=\($0.width) h=\($0.height)" } ?? ""
                print(
                    "\(row.id)  \(row.pixelLabel)  \(row.difference.map { "\($0.pixels) px" } ?? "") \(box) \(row.issues.joined(separator: ", "))"
                )
                for check in row.approved where check.status == .changed {
                    if let b = check.difference.bounds {
                        print(
                            "  baseline vs pass \(check.pass): \(check.difference.pixels) px bbox x=\(b.x) y=\(b.y) w=\(b.width) h=\(b.height)"
                        )
                    }
                }
            }
            let identical = rows.filter { $0.pixelStatus == .identical }.count
            let noise = rows.filter { $0.pixelStatus == .noise }.count
            let changed = rows.filter { $0.pixelStatus == .changed }.count
            print(
                "Self-check: \(rows.count) UI, \(identical) pixel-identical, \(noise) within tolerance, \(changed) above tolerance, \(rows.filter(\.fails).count) failed"
            )
            if visuals.count < Set(scales).count { return 3 }
            return rows.contains(where: \.fails) ? 1 : 0
        case "reference":
            try reference(base: base, ids: Set(selection.compactMap(\.reference)))
        case "render":
            guard args.count == 3 else { throw SnapshotError("Expected render APP RUN-ID") }
            guard validID(args[2]), args[2] != "lock", !args[2].hasPrefix("ref-") else {
                throw SnapshotError("Invalid run ID")
            }
            let app = URL(fileURLWithPath: args[1]).standardizedFileURL
            let dir = runs.appendingPathComponent(args[2])
            try fm.createDirectory(at: dir, withIntermediateDirectories: false)
            var run = try capture(
                root: root, app: app, directory: dir, cases: selection, source: root, historical: false)
            run.purpose = .normal
            run.manifestSHA256 = digest(manifestData)
            try write(try encoded(run), dir.appendingPathComponent("run.json"))
            try write(Data((args[2] + "\n").utf8), store.latest(for: root))
            print("Run: \(dir.path)")
        case "render-ref":
            guard args.count == 4 else { throw SnapshotError("Expected render-ref APP WORKTREE REF") }
            guard only.isEmpty else { throw SnapshotError("A reference run covers the full manifest; leave out ONLY") }
            let name = try Store.referenceRunName(
                tag: args[3], major: SystemVersion.current().major, scale: try mainScale())
            let app = URL(fileURLWithPath: args[1]).standardizedFileURL
            let temp = runs.appendingPathComponent(".partial-" + name + "-" + UUID().uuidString.lowercased())
            try fm.createDirectory(at: temp, withIntermediateDirectories: false)
            defer { try? fm.removeItem(at: temp) }
            var run = try capture(
                root: root, app: app, directory: temp, cases: cases,
                source: URL(fileURLWithPath: args[2], isDirectory: true), historical: true)
            run.purpose = .reference
            run.manifestSHA256 = digest(manifestData)
            try write(try encoded(run), temp.appendingPathComponent("run.json"))
            let target = runs.appendingPathComponent(name)
            guard run.displayScale == (try mainScale()) else {
                throw SnapshotError("Main display scale changed during capture; start again")
            }
            try swapDirectory(temp, into: target)
            print("Reference run: \(target.path)")
            print("Compare a run with it: make snapshots-report AGAINST=\(name)")
        case "ref-run-exists":
            guard let tag = args.dropFirst().first ?? env["REF"], !tag.isEmpty else {
                throw SnapshotError("Expected ref-run-exists REF")
            }
            let name = try Store.referenceRunName(
                tag: tag, major: SystemVersion.current().major, scale: try mainScale())
            print(name)
            return fm.fileExists(atPath: runs.appendingPathComponent(name + "/run.json").path) ? 0 : 1
        case "fetch":
            return try runFetch(
                repository: repository, major: SystemVersion.current().major, scale: try mainScale(),
                allowMissing: args.contains("--allow-missing"))
        case "rebase":
            let commit = try repository.rebase()
            print(
                "Re-applied the unpublished approvals onto \(repository.remote): \(commit.prefix(10)). make snapshots-publish pushes it."
            )
        case "report":
            let id = try selectedRun(store: store, root: root, environment: env)
            let dir = runs.appendingPathComponent(id)
            let run = try read(Run.self, dir.appendingPathComponent("run.json"))
            var againstName = env["AGAINST"].flatMap { $0.isEmpty ? nil : $0 }
            if againstName == nil, let tag = env["REF"], !tag.isEmpty, let major = run.system?.major {
                againstName = try Store.referenceRunName(tag: tag, major: major, scale: run.displayScale)
            }
            var report: Report
            let fileBase: String
            if let againstName {
                guard validRunName(againstName), againstName != id else { throw SnapshotError("Invalid AGAINST") }
                let other = runs.appendingPathComponent(againstName)
                guard fm.fileExists(atPath: other.appendingPathComponent("run.json").path) else {
                    throw ExitError(
                        3,
                        "No run named \(againstName) in \(runs.path). Capture a release with make snapshots-ref-run REF=<tag>."
                    )
                }
                report = try makeReport(
                    base: base, dir: dir, run: run, tolerance: config,
                    against: .run(
                        name: againstName, directory: other,
                        run: try read(Run.self, other.appendingPathComponent("run.json"))), store: store.root)
                fileBase = "report-against-" + againstName
            } else {
                guard let system = run.system else { throw SnapshotError("run.json records no macOS version") }
                let numeric = try NumericBaseline(base: base, scale: run.displayScale)
                let visual = try repository.extract(major: system.major, scale: run.displayScale)
                report = try makeReport(
                    base: base, dir: dir, run: run, tolerance: config,
                    against: .approved(numeric: numeric, visual: visual, ref: repository.ref),
                    store: store.visual(major: system.major, scale: run.displayScale))
                if let tip = try repository.tip(), try repository.pending() != nil {
                    report.banners =
                        (report.banners ?? []) + [
                            "The local baseline \(tip.prefix(10)) is not published yet; make snapshots-publish pushes it."
                        ]
                }
                fileBase = "report"
            }
            report.run = id
            let data = try encoded(report)
            try write(data, dir.appendingPathComponent(fileBase + ".json"))
            guard let template = Bundle.module.url(forResource: "report", withExtension: "html") else {
                throw SnapshotError("Missing report template")
            }
            let html = try String(contentsOf: template, encoding: .utf8).replacingOccurrences(
                of: "__REPORT_DATA__",
                with: String(decoding: data, as: UTF8.self).replacingOccurrences(of: "<", with: "\\u003c"))
            let url = dir.appendingPathComponent(fileBase + ".html")
            try write(Data(html.utf8), url)
            summary(report)
            print(url.path)
            return report.exitCode
        case "approve":
            let id = try selectedRun(store: store, root: root, environment: env)
            let dir = runs.appendingPathComponent(id)
            let run = try read(Run.self, dir.appendingPathComponent("run.json"))
            let file = dir.appendingPathComponent("report.json")
            guard fm.fileExists(atPath: file.path) else {
                throw SnapshotError("Generate and read snapshots-report before approval")
            }
            let report = try read(Report.self, file)
            guard report.run == nil || report.run == id else { throw SnapshotError("report.json is for another run") }
            let rebaseline = env["REBASELINE"] == "1"
            guard !rebaseline || only.isEmpty else {
                throw ExitError(2, "REBASELINE=1 approves every case at once; leave out ONLY")
            }
            guard let system = run.system else { throw SnapshotError("run.json records no macOS version") }
            let selected = Set(try select(run.cases.map(\.item), only: only).map(\.id))
            let rows = run.cases.filter { selected.contains($0.item.id) }
            let approval = Approval(
                numeric: try NumericBaseline(base: base, scale: run.displayScale),
                existingVisual: try repository.extract(major: system.major, scale: run.displayScale),
                rebaseline: rebaseline, manifest: cases, manifestSHA256: digest(manifestData))
            let result = try promote(
                approval, dir: dir, runName: id, run: run, rows: rows, report: report, repository: repository)
            print("Approved \(rows.count) cases from \(id)" + (rebaseline ? " (full re-baseline)" : ""))
            print("Numeric baseline: \(approval.numeric.directory.path) — commit it with the change that caused it")
            print(
                "Visual baseline: \(result.commit.prefix(10)) on \(repository.ref), local only. make snapshots-publish pushes it."
            )
            print("Then check both halves: STRICT=1 make snapshots-verify")
        case "publish":
            let plan: BaselineRepository.PublishPlan
            switch try repository.publishPlan() {
            case .published(let commit):
                print("\(repository.ref) is already published at \(commit.prefix(10)) on \(repository.remote).")
                try repository.markPublished(commit)
                return 0
            case .ready(let ready): plan = ready
            }
            print("Ref: \(plan.ref) on \(plan.remote)")
            print("Local commit: \(plan.commit)")
            print("Replaces: \(plan.base ?? "nothing (the ref does not exist on the remote yet)")")
            for (folder, meta) in plan.folders { print("  \(folder): \(meta?.label ?? "no meta.json")") }
            print(String(format: "Files: %.1f MB", Double(plan.bytes) / 1_000_000))
            print("Command: " + plan.command.joined(separator: " "))
            guard env["CONFIRM"] == "1" else {
                print("Nothing was pushed. Run make snapshots-publish CONFIRM=1 to push.")
                return 0
            }
            let result = try runProcess("/usr/bin/git", Array(plan.command.dropFirst()), in: root)
            if !result.output.isEmpty { print(result.output) }
            if !result.error.isEmpty { print(result.error) }
            guard result.status == 0 else {
                throw SnapshotError(
                    "git push failed (\(result.status)). If \(plan.remote) moved, run make snapshots-rebase and publish again."
                )
            }
            try repository.markPublished(plan.commit)
            print("Published \(plan.commit.prefix(10)) to \(plan.remote) \(plan.ref)")
        default:
            throw SnapshotError(
                "Use make snapshots-check, snapshots-update, snapshots-report, snapshots-approve, snapshots-publish, snapshots-rebase, snapshots-ref-run, snapshots-verify, or snapshots-reference"
            )
        }
        return 0
    }
}
