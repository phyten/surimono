import Darwin
import Foundation

/// A refusal with its own exit code: 3 when a baseline is missing or incomplete, 4 when the OS differs.
struct ExitError: Error, CustomStringConvertible {
    let code: Int32
    let description: String
    init(_ code: Int32, _ description: String) {
        self.code = code
        self.description = description
    }
}

func scaleFolder(_ scale: Double) -> String { (Int(exactly: scale).map(String.init) ?? String(scale)) + "x" }

struct SystemVersion: Codable, Equatable {
    var major: Int
    var minor: Int
    var patch: Int
    var build: String

    var version: String { "\(major).\(minor)" + (patch == 0 ? "" : ".\(patch)") }
    var label: String { "macOS \(version) (\(build))" }

    static func current() -> SystemVersion {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        var size = 0
        sysctlbyname("kern.osversion", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("kern.osversion", &buffer, &size, nil, 0)
        let build = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return SystemVersion(major: v.majorVersion, minor: v.minorVersion, patch: v.patchVersion, build: build)
    }

    /// Reads `ProcessInfo.operatingSystemVersionString`, the form older runs and environment records keep.
    static func parse(_ text: String) -> SystemVersion? {
        let pattern = #/Version (\d+)\.(\d+)(?:\.(\d+))? \(Build ([0-9A-Za-z]+)\)/#
        guard let match = text.firstMatch(of: pattern), let major = Int(match.1), let minor = Int(match.2) else {
            return nil
        }
        return SystemVersion(
            major: major, minor: minor, patch: match.3.flatMap { Int($0) } ?? 0, build: String(match.4))
    }
}

/// Written next to the visual baseline on the store ref and next to the numeric baseline on master, so that the two
/// halves of one approval can be cross-checked.
struct BaselineMeta: Codable, Equatable {
    var macOS: String
    var build: String
    var major: Int
    var scale: Double
    var sourceCommit: String
    var dirty: Bool
    var date: String
    var manifestSHA256: String
    var cases: [String]
    /// Shared by the numeric and the visual half of one approval; nil only in metadata written before it existed.
    var approvalID: String? = nil

    var label: String { "macOS \(macOS) (\(build)) · \(scaleFolder(scale)) · \(sourceCommit.prefix(10))" }
    /// The fields both halves of one approval share.
    func matches(_ other: BaselineMeta) -> Bool {
        (macOS, build, major, scale, sourceCommit, dirty) == (
            other.macOS, other.build, other.major, other.scale, other.sourceCommit, other.dirty
        ) && approvalID == other.approvalID
    }
}

struct ProcessResult {
    let status: Int32
    let output: String
    let error: String
}

func runProcess(
    _ executable: String, _ args: [String], in directory: URL? = nil, environment: [String: String] = [:],
    input: Data? = nil
) throws -> ProcessResult {
    let process = Process()
    let out = Pipe()
    let err = Pipe()
    let stdin = Pipe()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = args
    process.currentDirectoryURL = directory
    process.standardOutput = out
    process.standardError = err
    if input != nil { process.standardInput = stdin }
    if !environment.isEmpty {
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
    }
    try process.run()
    if let input {
        // Small inputs only (a ref transaction, a JSON record): they fit the pipe buffer.
        try stdin.fileHandleForWriting.write(contentsOf: input)
        try stdin.fileHandleForWriting.close()
    }
    // Drain stderr concurrently so a chatty child cannot block on a full pipe.
    let errors = ErrorBuffer()
    let reader = Thread { errors.set(err.fileHandleForReading.readDataToEndOfFile()) }
    reader.start()
    let output = out.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    while !errors.done { Thread.sleep(forTimeInterval: 0.01) }
    return ProcessResult(
        status: process.terminationStatus,
        output: String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines),
        error: errors.text)
}

/// Only the reader thread writes, and the caller reads after `done`; the lock keeps both sides consistent.
private final class ErrorBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?
    var done: Bool { lock.withLock { data != nil } }
    var text: String {
        lock.withLock {
            String(decoding: data ?? Data(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
    func set(_ value: Data) { lock.withLock { data = value } }
}

struct Git {
    let repo: URL
    /// Added to every command, for example to make a command fail in a test.
    var environment: [String: String] = [:]

    @discardableResult
    func run(_ args: [String], environment extra: [String: String] = [:], input: Data? = nil) throws -> String {
        let result = try attempt(args, environment: extra, input: input)
        guard result.status == 0 else {
            throw SnapshotError("git \(args.prefix(3).joined(separator: " ")) failed: \(result.error)")
        }
        return result.output
    }
    func attempt(_ args: [String], environment extra: [String: String] = [:], input: Data? = nil) throws
        -> ProcessResult
    {
        try runProcess("/usr/bin/git", args, in: repo, environment: environment.merging(extra) { $1 }, input: input)
    }
    func resolve(_ rev: String) throws -> String? {
        let result = try attempt(["rev-parse", "--verify", "--quiet", rev])
        return result.status == 0 && !result.output.isEmpty ? result.output : nil
    }
    func commonDirectory() throws -> URL {
        URL(
            fileURLWithPath: try run(["rev-parse", "--path-format=absolute", "--git-common-dir"]), isDirectory: true)
    }
}

/// Runs, reference runs and the extracted visual baselines live outside the worktree, shared by every worktree of
/// the repository and kept when a worktree is removed or cleaned.
struct Store {
    let root: URL

    var runs: URL { root.appendingPathComponent("runs") }
    var baselines: URL { root.appendingPathComponent("baseline") }

    static func resolve(repo: URL, environment: [String: String]) throws -> Store {
        if let custom = environment["SNAPSHOT_STORE"], !custom.isEmpty {
            let url = custom.hasPrefix("/") ? URL(fileURLWithPath: custom) : repo.appendingPathComponent(custom)
            return Store(root: url.standardizedFileURL)
        }
        return Store(root: try Git(repo: repo).commonDirectory().appendingPathComponent("surimono-snapshots"))
    }

    func visual(major: Int, scale: Double) -> URL {
        baselines.appendingPathComponent("\(major)/" + scaleFolder(scale))
    }
    /// Records which tree of the ref the extracted folder holds. It sits beside the folder, never inside it.
    func marker(major: Int, scale: Double) -> URL {
        baselines.appendingPathComponent("\(major)/" + scaleFolder(scale) + ".tree")
    }
    /// Each worktree has its own latest run, so a report never pairs another checkout's run with this baseline.
    func latest(for repo: URL) -> URL {
        let key = digest(Data(repo.standardizedFileURL.path.utf8)).prefix(16)
        return root.appendingPathComponent("latest/" + key)
    }
    static func referenceRunName(tag: String, major: Int, scale: Double) throws -> String {
        let name = "ref-\(tag)-\(major)-" + scaleFolder(scale)
        guard validRunName(name) else { throw SnapshotError("Invalid tag for a reference run: \(tag)") }
        return name
    }

    /// Moves what older versions of the tool kept inside the worktree, and keeps the worktree's latest run.
    func migrateLegacy(from base: URL, repo: URL) throws {
        let legacyRuns = base.appendingPathComponent(".runs")
        if fm.fileExists(atPath: legacyRuns.path) {
            try fm.createDirectory(at: runs, withIntermediateDirectories: true)
            let previousLatest =
                (try? String(
                    contentsOf: legacyRuns.appendingPathComponent("latest"), encoding: .utf8))?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            var left: [String] = []
            for name in try fm.contentsOfDirectory(atPath: legacyRuns.path).sorted() {
                let source = legacyRuns.appendingPathComponent(name)
                if ["lock", "latest"].contains(name) || name.hasPrefix("staging-") || name.hasPrefix(".") {
                    continue
                }
                let target = runs.appendingPathComponent(name)
                if fm.fileExists(atPath: target.path) {
                    left.append(name)
                } else {
                    try fm.moveItem(at: source, to: target)
                }
            }
            if let previousLatest, validRunName(previousLatest),
                fm.fileExists(atPath: runs.appendingPathComponent(previousLatest + "/run.json").path),
                !fm.fileExists(atPath: latest(for: repo).path)
            {
                try write(Data((previousLatest + "\n").utf8), latest(for: repo))
            }
            if left.isEmpty {
                try fm.removeItem(at: legacyRuns)
                print("Moved the runs in \(legacyRuns.path) to \(runs.path)")
            } else {
                print("Moved runs to \(runs.path); left \(left.joined(separator: ", ")) in \(legacyRuns.path)")
            }
        }
        let legacyVisual = base.appendingPathComponent(".baseline-visual")
        if fm.fileExists(atPath: legacyVisual.path) {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
            let target = root.appendingPathComponent("legacy/baseline-visual-" + stamp)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: legacyVisual, to: target)
            print(
                "Moved \(legacyVisual.path) to \(target.path). It records no macOS version, so it is not used as a baseline."
            )
        }
    }
}

func validRunName(_ value: String) -> Bool {
    !value.isEmpty && !value.hasPrefix(".") && !value.contains("..")
        && value.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 }
}

/// A fingerprint of every file below a folder, nil when the folder does not exist.
func directoryDigest(_ folder: URL) throws -> String? {
    guard fm.fileExists(atPath: folder.path) else { return nil }
    let root = folder.resolvingSymlinksInPath().path
    var lines: [String] = []
    guard
        let walker = fm.enumerator(
            at: folder.resolvingSymlinksInPath(), includingPropertiesForKeys: [.isRegularFileKey])
    else { return nil }
    for case let url as URL in walker {
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
        let path = url.resolvingSymlinksInPath().path
        let relative = path.hasPrefix(root) ? String(path.dropFirst(root.count)) : path
        try autoreleasepool { lines.append(relative + "\u{0}" + digest(try Data(contentsOf: url))) }
    }
    return digest(Data(lines.sorted().joined(separator: "\n").utf8))
}

/// What this repository approved and has not published yet. It is a blob under `refs/snapshots-state/`, one per
/// local baseline ref, moved in the same ref transaction as the baseline ref, so every worktree and store sees it.
struct PendingState: Codable, Equatable {
    /// The local commit the state describes; a state whose `local` is not the ref's tip is stale.
    var local: String
    /// The remote tip the first unpublished approval was built on; nil when the remote had no ref.
    var base: String?
    /// The `<major>/<scale>x` folders approved locally since `base`.
    var folders: [String]
    /// The remote that owns the approval: another remote must not move the same local ref meanwhile.
    var remote: String
    /// Each approved folder's tree in `base`; a folder that did not exist there has no entry.
    var baseTrees: [String: String]
}

struct RefMove: Codable, Equatable {
    let ref: String
    /// nil: the ref did not exist.
    let old: String?
    /// nil: the move deletes the ref.
    let new: String?
}

/// Written before an approval or a rebase switches anything, removed when it is finished or rolled back. If the
/// process dies in between, `BaselineRepository.recover` finishes or undoes the switch from it.
struct ApprovalJournal: Codable, Equatable {
    struct Pair: Codable, Equatable {
        /// Holds the new data before the switch and the previous data after it.
        let stage: String
        let target: String
        let existed: Bool
    }
    /// The approval ID, or `rebase-…`.
    let id: String
    /// Both refs, the baseline ref and its unpublished record, with their values before and after.
    let moves: [RefMove]
    let pairs: [Pair]

    static func file(_ repository: BaselineRepository) -> URL {
        repository.state.appendingPathComponent("approval-journal.json")
    }
}

/// The visual baselines are kept on one ref of the repository, one folder per macOS major version and scale. Every
/// update replaces the ref with a parentless commit, so the store never grows a history.
struct BaselineRepository {
    static let defaultRef = "refs/snapshots/baseline"
    static let documentedBranch = "refs/heads/snapshots-baseline"
    static let defaultRemote = "origin"
    static let zero = String(repeating: "0", count: 40)

    let git: Git
    let store: Store
    let ref: String
    let remote: String
    let state: URL

    init(git: Git, store: Store, environment: [String: String] = [:]) throws {
        self.git = git
        self.store = store
        ref = environment["SNAPSHOT_BASELINE_REF"].flatMap { $0.isEmpty ? nil : $0 } ?? Self.defaultRef
        remote = environment["SNAPSHOT_REMOTE"].flatMap { $0.isEmpty ? nil : $0 } ?? Self.defaultRemote
        // Only the snapshot namespace and the documented branch may be rewritten: never master or another branch.
        guard ref.hasPrefix("refs/snapshots/") || ref == Self.documentedBranch,
            try git.attempt(["check-ref-format", ref]).status == 0
        else {
            throw SnapshotError(
                "SNAPSHOT_BASELINE_REF must be under refs/snapshots/ or be \(Self.documentedBranch): \(ref)")
        }
        guard !remote.hasPrefix("-"), !remote.contains("/"),
            try git.attempt(["check-ref-format", "refs/r/" + remote]).status == 0
        else { throw SnapshotError("Invalid SNAPSHOT_REMOTE: \(remote)") }
        state = try git.commonDirectory().appendingPathComponent("surimono-snapshots-state")
    }

    /// Where a fetch puts the remote's copy, apart from the local ref an unpublished update moves.
    var tracking: String { "refs/snapshots-fetched/\(remote)/" + ref.dropFirst("refs/".count) }
    /// One lock for the repository, whatever the remote, ref or store.
    var lock: URL { state.appendingPathComponent("lock") }
    /// Holds the unpublished record of the local ref.
    var stateRef: String { "refs/snapshots-state/" + ref.dropFirst("refs/".count) }
    static func path(major: Int, scale: Double) -> String { "\(major)/" + scaleFolder(scale) }

    func tip() throws -> String? { try git.resolve(ref + "^{commit}") }

    /// The unpublished state, only when it still describes the ref's tip.
    func pending() throws -> PendingState? {
        guard let record = try git.resolve(stateRef) else { return nil }
        let blob = try git.attempt(["cat-file", "blob", record])
        guard blob.status == 0, let state = try? JSONDecoder().decode(PendingState.self, from: Data(blob.output.utf8)),
            try tip() == state.local
        else { return nil }
        return state
    }
    /// Refuses while the unpublished approval belongs to another remote.
    func requireOwner(_ pending: PendingState?) throws {
        guard let pending, pending.remote != remote else { return }
        throw ExitError(
            2,
            "The unpublished approval on \(ref) belongs to \(pending.remote). Publish or rebase it with SNAPSHOT_REMOTE=\(pending.remote) first."
        )
    }
    /// Moves refs in one transaction, each from its expected old value (nil: must not exist); a nil new deletes.
    private func transact(_ updates: [(ref: String, new: String?, old: String?)]) throws {
        var lines = ["start"]
        for update in updates {
            if let new = update.new {
                lines.append("update \(update.ref) \(new) \(update.old ?? Self.zero)")
            } else if let old = update.old {
                lines.append("delete \(update.ref) \(old)")
            }
        }
        lines += ["prepare", "commit"]
        try git.run(["update-ref", "--stdin"], input: Data((lines.joined(separator: "\n") + "\n").utf8))
    }
    private func record(_ state: PendingState) throws -> String {
        try git.run(["hash-object", "-w", "--stdin"], input: try encoded(state))
    }

    /// Fails unless the remote is configured in this repository, so the name can never reach git as an option.
    func checkedRemote() throws -> String {
        let remotes = try git.run(["remote"]).split(separator: "\n").map(String.init)
        guard remotes.contains(remote) else { throw SnapshotError("\(remote) is not a configured remote") }
        return remote
    }
    /// The remote's tip of the ref, nil when the remote has none.
    func remoteTip() throws -> String? {
        let listing = try git.attempt(["ls-remote", "--exit-code", try checkedRemote(), ref])
        if listing.status == 2 { return nil }
        guard listing.status == 0 else { throw SnapshotError("Cannot reach \(remote): \(listing.error)") }
        return listing.output.split(separator: "\t").first.map(String.init)
    }

    func meta(major: Int, scale: Double, at commit: String? = nil) throws -> BaselineMeta? {
        guard let commit = try commit ?? tip() else { return nil }
        let result = try git.attempt(["show", commit + ":" + Self.path(major: major, scale: scale) + "/meta.json"])
        guard result.status == 0 else { return nil }
        return try JSONDecoder().decode(BaselineMeta.self, from: Data(result.output.utf8))
    }

    enum FetchOutcome: Equatable {
        case updated(String)
        case unchanged(String)
        case keptUnpublished(local: String, remote: String)
        /// The local ref is neither a copy of a fetched tip nor a recorded unpublished approval.
        case diverged(local: String, remote: String)
        case missingOnRemote
        case unreachable(String)
    }

    /// Fetches the remote's ref with an explicit refspec into the tracking ref and moves the local ref to it only when
    /// the local ref is empty or a copy of the previously fetched tip, never over an unpublished approval.
    func fetch() throws -> FetchOutcome {
        let name = try checkedRemote()
        let listing = try git.attempt(["ls-remote", "--exit-code", name, ref])
        if listing.status == 2 { return .missingOnRemote }
        guard listing.status == 0 else { return .unreachable(listing.error) }
        let previousTracking = try git.resolve(tracking)
        try git.run(["fetch", "--quiet", "--no-tags", "--no-write-fetch-head", name, "+\(ref):\(tracking)"])
        guard let fetched = try git.resolve(tracking + "^{commit}") else {
            throw SnapshotError("Fetched \(ref) but \(tracking) does not resolve")
        }
        let local = try tip()
        if try pending() != nil, let local {
            if local == fetched {
                try transact([(stateRef, nil, try git.resolve(stateRef))])
                return .unchanged(fetched)
            }
            return .keptUnpublished(local: local, remote: fetched)
        }
        guard let local else {
            try git.run(["update-ref", ref, fetched, Self.zero])
            return .updated(fetched)
        }
        if local == fetched { return .unchanged(fetched) }
        guard local == previousTracking else { return .diverged(local: local, remote: fetched) }
        try git.run(["update-ref", ref, fetched, local])
        return .updated(fetched)
    }

    /// Extracts `<major>/<scale>x` of the local ref into the store, or returns nil when the ref or the folder is
    /// missing. An extraction that already matches the ref's tree is reused.
    func extract(major: Int, scale: Double) throws -> URL? {
        guard let commit = try tip() else { return nil }
        let path = Self.path(major: major, scale: scale)
        guard let tree = try git.resolve(commit + ":" + path) else { return nil }
        let target = store.visual(major: major, scale: scale)
        let marker = store.marker(major: major, scale: scale)
        let recorded = (try? String(contentsOf: marker, encoding: .utf8))?.trimmingCharacters(
            in: .whitespacesAndNewlines)
        if recorded == tree, fm.fileExists(atPath: target.appendingPathComponent("meta.json").path) { return target }
        let scratch = store.baselines.appendingPathComponent(".extract-" + UUID().uuidString)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: scratch) }
        let archive = scratch.appendingPathComponent("baseline.tar")
        try git.run(["archive", "--format=tar", "-o", archive.path, commit, "--", path])
        let unpacked = scratch.appendingPathComponent("files")
        try fm.createDirectory(at: unpacked, withIntermediateDirectories: true)
        let tar = try runProcess("/usr/bin/tar", ["-xf", archive.path, "-C", unpacked.path])
        guard tar.status == 0 else { throw SnapshotError("tar failed: \(tar.error)") }
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try swapDirectory(unpacked.appendingPathComponent(path), into: target)
        // Only a cache: without it the next call extracts again.
        try? write(Data((tree + "\n").utf8), marker)
        return target
    }

    struct PreparedCommit {
        let commit: String
        let previous: String?
        let path: String
    }

    /// Creates the git objects of an approval without moving any ref: the staged folder at `<major>/<scale>x`, every
    /// other OS and scale folder carried over from the current tip, in a parentless commit.
    func prepare(major: Int, scale: Double, folder: URL, message: String) throws -> PreparedCommit {
        guard fm.fileExists(atPath: folder.appendingPathComponent("meta.json").path) else {
            throw SnapshotError("No approved baseline to commit in \(folder.path)")
        }
        let path = Self.path(major: major, scale: scale)
        let previous = try tip()
        let gitDir = try git.run(["rev-parse", "--absolute-git-dir"])
        let scratch = try git.commonDirectory().appendingPathComponent("surimono-snapshots-index-" + UUID().uuidString)
        defer {
            try? fm.removeItem(at: scratch)
            try? fm.removeItem(at: scratch.appendingPathExtension("sub"))
        }
        let sub = ["GIT_INDEX_FILE": scratch.appendingPathExtension("sub").path]
        let adder = Git(repo: folder, environment: git.environment)
        try adder.run(
            ["--git-dir=" + gitDir, "--work-tree=" + folder.path, "add", "-f", "-A", "--", "."], environment: sub)
        let subtree = try adder.run(["--git-dir=" + gitDir, "write-tree"], environment: sub)
        let main = ["GIT_INDEX_FILE": scratch.path]
        try git.run(previous.map { ["read-tree", $0] } ?? ["read-tree", "--empty"], environment: main)
        try git.run(["rm", "-r", "--cached", "--quiet", "--ignore-unmatch", "--", path], environment: main)
        try git.run(["read-tree", "--prefix=\(path)/", subtree], environment: main)
        let tree = try git.run(["write-tree"], environment: main)
        let commit = try git.run(["commit-tree", tree, "-m", message])
        return PreparedCommit(commit: commit, previous: previous, path: path)
    }

    /// The two ref moves of an approval: the baseline ref to the prepared commit and the unpublished record to a new
    /// blob, each from its current value. Refuses while another remote owns the unpublished approval.
    func switchMoves(to prepared: PreparedCommit) throws -> [RefMove] {
        let old = try pending()
        try requireOwner(old)
        // Keep the first base while approvals stack: the remote must still be there when they are published.
        let base = old.map(\.base) ?? prepared.previous
        var trees = old?.baseTrees ?? [:]
        if !(old?.folders.contains(prepared.path) ?? false), let base,
            let tree = try git.resolve(base + ":" + prepared.path)
        {
            trees[prepared.path] = tree
        }
        let state = PendingState(
            local: prepared.commit, base: base, folders: Set((old?.folders ?? []) + [prepared.path]).sorted(),
            remote: remote, baseTrees: trees)
        return [
            RefMove(ref: ref, old: prepared.previous, new: prepared.commit),
            RefMove(ref: stateRef, old: try git.resolve(stateRef), new: try record(state)),
        ]
    }

    /// Applies ref moves in one transaction, which refuses when any ref is no longer at its old value.
    func apply(_ moves: [RefMove]) throws {
        try transact(moves.map { ($0.ref, $0.new, $0.old) })
    }

    /// Moves the ref to a prepared commit and records the approval as unpublished, in one ref transaction. The
    /// extraction marker is only a cache: a stale one re-extracts.
    func switchRef(to prepared: PreparedCommit) throws {
        try apply(try switchMoves(to: prepared))
        writeMarker(for: prepared)
    }

    func writeMarker(for prepared: PreparedCommit) {
        if let subtree = try? git.resolve(prepared.commit + ":" + prepared.path),
            let major = Int(prepared.path.split(separator: "/")[0]),
            let scale = Double(prepared.path.split(separator: "/")[1].dropLast())
        {
            try? write(Data((subtree + "\n").utf8), store.marker(major: major, scale: scale))
        }
    }

    /// The ref moves that rebuild the unpublished approvals on the remote's current tree: a new parentless commit with
    /// the remote's folders and the locally approved ones on top, whose base is the fetched tip. Refuses when the
    /// remote changed one of the approved folders since the base, which re-applying would overwrite.
    func planRebase() throws -> [RefMove] {
        guard let local = try tip(), let pending = try pending() else {
            throw ExitError(2, "There is no unpublished approval on \(ref) to re-apply.")
        }
        try requireOwner(pending)
        let name = try checkedRemote()
        var remote: String?
        if try remoteTip() != nil {
            try git.run(["fetch", "--quiet", "--no-tags", "--no-write-fetch-head", name, "+\(ref):\(tracking)"])
            remote = try git.resolve(tracking + "^{commit}")
        }
        let record = try git.resolve(stateRef) ?? Self.zero
        for folder in pending.folders {
            let now = try remote.flatMap { try git.resolve($0 + ":" + folder) }
            guard now == pending.baseTrees[folder] else {
                throw ExitError(
                    2,
                    "\(name) changed \(folder) since your approval. Re-applying would overwrite it. Drop exactly this approval with make snapshots-discard APPROVAL=\(local):\(record), then make snapshots-fetch, make snapshots-report and approve again."
                )
            }
        }
        let scratch = try git.commonDirectory().appendingPathComponent("surimono-snapshots-index-" + UUID().uuidString)
        defer { try? fm.removeItem(at: scratch) }
        let index = ["GIT_INDEX_FILE": scratch.path]
        try git.run(remote.map { ["read-tree", $0] } ?? ["read-tree", "--empty"], environment: index)
        for folder in pending.folders {
            try git.run(["rm", "-r", "--cached", "--quiet", "--ignore-unmatch", "--", folder], environment: index)
            try git.run(["read-tree", "--prefix=\(folder)/", "\(local):\(folder)"], environment: index)
        }
        let tree = try git.run(["write-tree"], environment: index)
        let original = try git.run(["log", "-1", "--format=%B", local])
        let note = "\(name) の \(remote.map { String($0.prefix(10)) } ?? "空の ref") に載せ直した"
        let commit = try git.run(["commit-tree", tree, "-m", original + "\n\n" + note])
        var trees: [String: String] = [:]
        for folder in pending.folders {
            if let tree = try remote.flatMap({ try git.resolve($0 + ":" + folder) }) { trees[folder] = tree }
        }
        let state = PendingState(
            local: commit, base: remote, folders: pending.folders, remote: pending.remote, baseTrees: trees)
        return [
            RefMove(ref: ref, old: local, new: commit),
            RefMove(ref: stateRef, old: try git.resolve(stateRef), new: try self.record(state)),
        ]
    }

    /// Re-applies the unpublished approvals onto the remote, journalled like an approval.
    @discardableResult
    func rebase() throws -> String {
        let moves = try planRebase()
        let journal = ApprovalJournal(id: "rebase-" + UUID().uuidString.lowercased(), moves: moves, pairs: [])
        let file = ApprovalJournal.file(self)
        try write(try encoded(journal), file)
        do { try apply(moves) } catch {
            try? fm.removeItem(at: file)
            throw error
        }
        try? fm.removeItem(at: file)
        return moves[0].new ?? ""
    }

    /// Drops an unpublished approval, but only while both refs still hold the values the refusal printed.
    func discard(local: String, record: String) throws {
        do { try transact([(ref, nil, local), (stateRef, nil, record)]) } catch {
            throw ExitError(
                2, "Nothing was discarded: \(ref) or its record moved since (\(error)). Read the current state again.")
        }
    }

    /// Finishes or undoes a switch a crash interrupted. Done when every ref is at its new value; undone (folders put
    /// back) when every ref is at its old one; when only some moved, the others are moved forward first.
    func recover() throws -> String? {
        let file = ApprovalJournal.file(self)
        guard fm.fileExists(atPath: file.path) else { return nil }
        let journal = try read(ApprovalJournal.self, file)
        let current = try journal.moves.map { try git.resolve($0.ref) }
        let moved = zip(journal.moves, current).map { $0.new == $1 }
        let stayed = zip(journal.moves, current).map { $0.old == $1 }
        if !moved.allSatisfy({ $0 }) && !stayed.allSatisfy({ $0 }) {
            for (move, now) in zip(journal.moves, current) where now != move.new {
                guard now == move.old else {
                    throw SnapshotError(
                        "\(move.ref) is at \(now ?? "nothing"), neither before nor after the interrupted switch; the journal \(file.path) was kept. See the snapshot section of docs/agent-guide/development.md to recover by hand."
                    )
                }
                try apply([move])
            }
        }
        if moved.allSatisfy({ $0 }) || !stayed.allSatisfy({ $0 }) {
            for pair in journal.pairs { try? fm.removeItem(at: URL(fileURLWithPath: pair.stage)) }
            try fm.removeItem(at: file)
            return "Finished the interrupted switch \(journal.id): the refs are at their new values."
        }
        for pair in journal.pairs.reversed() {
            let stage = URL(fileURLWithPath: pair.stage)
            let target = URL(fileURLWithPath: pair.target)
            // The new data carries the approval's ID in meta.json: that tells whether this pair was switched.
            let switched =
                (try? read(BaselineMeta.self, target.appendingPathComponent("meta.json")))?.approvalID == journal.id
            if switched {
                if pair.existed { try exchange(stage, target) } else { try fm.moveItem(at: target, to: stage) }
            }
            try? fm.removeItem(at: stage)
        }
        try fm.removeItem(at: file)
        return "Undid the interrupted switch \(journal.id): the previous baselines are back."
    }

    struct PublishPlan {
        let commit: String
        /// The lease: the remote tip the approval was built on, nil when the ref must not exist yet.
        let base: String?
        let folders: [(String, BaselineMeta?)]
        let bytes: Int
        let ref: String
        let remote: String
        var command: [String] {
            ["git", "push", "--force-with-lease=\(ref):\(base ?? "")", remote, "\(commit):\(ref)"]
        }
    }

    enum PublishState {
        case published(String)
        case ready(PublishPlan)
    }

    /// What publishing would push. Refuses when the remote moved since the approval was built on it.
    func publishPlan() throws -> PublishState {
        guard let commit = try tip() else {
            throw ExitError(3, "There is no local \(ref) to publish. Approve a baseline first.")
        }
        let current = try remoteTip()
        if current == commit { return .published(commit) }
        let recorded = try pending()
        try requireOwner(recorded)
        guard let pending = recorded else {
            throw ExitError(
                2,
                "The local \(ref) (\(commit.prefix(10))) is not a recorded unpublished approval. Run make snapshots-fetch to follow \(remote), or approve again."
            )
        }
        guard current == pending.base else {
            throw ExitError(
                2,
                "\(remote) moved since the approval: it was \(pending.base.map { String($0.prefix(10)) } ?? "empty") and is now \(current.map { String($0.prefix(10)) } ?? "empty"). Run make snapshots-rebase to re-apply \(pending.folders.joined(separator: ", ")) onto it, then publish."
            )
        }
        var folders: [(String, BaselineMeta?)] = []
        for major in try git.run(["ls-tree", "--name-only", commit]).split(separator: "\n") {
            for scale in try git.run(["ls-tree", "--name-only", commit + ":" + major]).split(separator: "\n") {
                let meta = try? git.attempt(["show", "\(commit):\(major)/\(scale)/meta.json"])
                let decoded = meta.flatMap {
                    $0.status == 0 ? try? JSONDecoder().decode(BaselineMeta.self, from: Data($0.output.utf8)) : nil
                }
                folders.append(("\(major)/\(scale)", decoded))
            }
        }
        let sizes = try git.run(["ls-tree", "-r", "-l", commit]).split(separator: "\n").compactMap {
            $0.split(whereSeparator: \.isWhitespace).dropFirst(3).first.flatMap { Int($0) }
        }
        return .ready(
            PublishPlan(
                commit: commit, base: pending.base, folders: folders, bytes: sizes.reduce(0, +), ref: ref,
                remote: remote))
    }

    func markPublished(_ commit: String) throws {
        let clear = try pending()?.local == commit
        try transact(
            [(tracking, commit, try git.resolve(tracking))]
                + (clear ? [(stateRef, nil, try git.resolve(stateRef))] : []))
    }
}
