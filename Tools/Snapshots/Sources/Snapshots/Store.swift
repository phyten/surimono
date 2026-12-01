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

    var label: String { "macOS \(macOS) (\(build)) · \(scaleFolder(scale)) · \(sourceCommit.prefix(10))" }
    /// The fields both halves of one approval share.
    func matches(_ other: BaselineMeta) -> Bool {
        (macOS, build, major, scale, sourceCommit, dirty) == (
            other.macOS, other.build, other.major, other.scale, other.sourceCommit, other.dirty
        )
    }
}

struct ProcessResult {
    let status: Int32
    let output: String
    let error: String
}

func runProcess(
    _ executable: String, _ args: [String], in directory: URL? = nil, environment: [String: String] = [:]
) throws -> ProcessResult {
    let process = Process()
    let out = Pipe()
    let err = Pipe()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = args
    process.currentDirectoryURL = directory
    process.standardOutput = out
    process.standardError = err
    if !environment.isEmpty {
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
    }
    try process.run()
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

    @discardableResult
    func run(_ args: [String], environment: [String: String] = [:]) throws -> String {
        let result = try runProcess("/usr/bin/git", args, in: repo, environment: environment)
        guard result.status == 0 else {
            throw SnapshotError("git \(args.prefix(3).joined(separator: " ")) failed: \(result.error)")
        }
        return result.output
    }
    func attempt(_ args: [String], environment: [String: String] = [:]) throws -> ProcessResult {
        try runProcess("/usr/bin/git", args, in: repo, environment: environment)
    }
    func resolve(_ rev: String) throws -> String? {
        let result = try attempt(["rev-parse", "--verify", "--quiet", rev])
        return result.status == 0 && !result.output.isEmpty ? result.output : nil
    }
}

/// Runs, reference runs and the extracted visual baselines live outside the worktree, shared by every worktree of
/// the repository and kept when a worktree is removed or cleaned.
struct Store {
    let root: URL

    var runs: URL { root.appendingPathComponent("runs") }
    var baselines: URL { root.appendingPathComponent("baseline") }
    var pending: URL { root.appendingPathComponent("pending-publish") }
    var lock: URL { root.appendingPathComponent("lock") }

    static func resolve(repo: URL, environment: [String: String]) throws -> Store {
        if let custom = environment["SNAPSHOT_STORE"], !custom.isEmpty {
            let url = custom.hasPrefix("/") ? URL(fileURLWithPath: custom) : repo.appendingPathComponent(custom)
            return Store(root: url.standardizedFileURL)
        }
        let common = try Git(repo: repo).run(["rev-parse", "--path-format=absolute", "--git-common-dir"])
        return Store(root: URL(fileURLWithPath: common, isDirectory: true).appendingPathComponent("surimono-snapshots"))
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

    /// Moves what older versions of the tool kept inside the worktree.
    func migrateLegacy(from base: URL) throws {
        let legacyRuns = base.appendingPathComponent(".runs")
        if fm.fileExists(atPath: legacyRuns.path) {
            try fm.createDirectory(at: runs, withIntermediateDirectories: true)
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

/// The visual baselines are kept on one ref of the repository, one folder per macOS major version and scale. Every
/// update replaces the ref with a parentless commit, so the store never grows a history.
struct BaselineRepository {
    static let defaultRef = "refs/snapshots/baseline"
    static let defaultRemote = "origin"

    let git: Git
    let store: Store
    let ref: String
    let remote: String

    init(git: Git, store: Store, environment: [String: String] = [:]) throws {
        self.git = git
        self.store = store
        ref = environment["SNAPSHOT_BASELINE_REF"].flatMap { $0.isEmpty ? nil : $0 } ?? Self.defaultRef
        remote = environment["SNAPSHOT_REMOTE"].flatMap { $0.isEmpty ? nil : $0 } ?? Self.defaultRemote
        guard ref.hasPrefix("refs/"), !ref.contains(".."), !ref.hasSuffix("/") else {
            throw SnapshotError("Invalid baseline ref: \(ref)")
        }
    }

    /// Where a fetch puts the remote's copy, apart from the local ref an unpublished update moves.
    var tracking: String { "refs/snapshots-fetched/" + ref.dropFirst("refs/".count) }

    func tip() throws -> String? { try git.resolve(ref + "^{commit}") }
    func pendingCommit() -> String? {
        (try? String(contentsOf: store.pending, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static func path(major: Int, scale: Double) -> String { "\(major)/" + scaleFolder(scale) }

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
        case missingOnRemote
        case unreachable(String)
    }

    /// Fetches the remote's ref with an explicit refspec and moves the local ref to it, unless the local ref holds an
    /// update this checkout approved and has not published yet.
    func fetch() throws -> FetchOutcome {
        let listing = try git.attempt(["ls-remote", "--exit-code", remote, ref])
        if listing.status == 2 { return .missingOnRemote }
        guard listing.status == 0 else { return .unreachable(listing.error) }
        try git.run(["fetch", "--quiet", "--no-tags", "--no-write-fetch-head", remote, "+\(ref):\(tracking)"])
        guard let fetched = try git.resolve(tracking + "^{commit}") else {
            throw SnapshotError("Fetched \(ref) but \(tracking) does not resolve")
        }
        let local = try tip()
        let pending = pendingCommit()
        if pending == fetched { try? fm.removeItem(at: store.pending) }
        if let local, local != fetched, pending == local {
            return .keptUnpublished(local: local, remote: fetched)
        }
        if local == fetched { return .unchanged(fetched) }
        try git.run(["update-ref", ref, fetched])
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
        try write(Data((tree + "\n").utf8), marker)
        return target
    }

    /// Replaces the local ref with a parentless commit: the folder just approved from the store, every other OS and
    /// scale folder carried over unchanged from the previous tip.
    @discardableResult
    func commit(major: Int, scale: Double, message: String) throws -> String {
        let path = Self.path(major: major, scale: scale)
        guard fm.fileExists(atPath: store.baselines.appendingPathComponent(path + "/meta.json").path) else {
            throw SnapshotError("No approved baseline to commit at \(path)")
        }
        let previous = try tip()
        let index = store.root.appendingPathComponent("index-" + UUID().uuidString)
        defer { try? fm.removeItem(at: index) }
        let env = ["GIT_INDEX_FILE": index.path]
        try git.run(previous.map { ["read-tree", $0] } ?? ["read-tree", "--empty"], environment: env)
        try git.run(["rm", "-r", "--cached", "--quiet", "--ignore-unmatch", "--", path], environment: env)
        let gitDir = try git.run(["rev-parse", "--absolute-git-dir"])
        let adder = Git(repo: store.baselines)
        try adder.run(
            ["--git-dir=" + gitDir, "--work-tree=" + store.baselines.path, "add", "-f", "--", path], environment: env)
        let tree = try git.run(["write-tree"], environment: env)
        let commit = try git.run(["commit-tree", tree, "-m", message])
        try git.run(["update-ref", ref, commit] + (previous.map { [$0] } ?? [String(repeating: "0", count: 40)]))
        try write(Data((commit + "\n").utf8), store.pending)
        if let subtree = try git.resolve(commit + ":" + path) {
            try write(Data((subtree + "\n").utf8), store.marker(major: major, scale: scale))
        }
        return commit
    }

    struct PublishPlan {
        let commit: String
        let replaces: String?
        let folders: [(String, BaselineMeta?)]
        let bytes: Int
        var command: [String] {
            ["git", "push", "--force-with-lease=\(ref):\(replaces ?? "")", remote, "\(commit):\(ref)"]
        }
        let ref: String
        let remote: String
    }

    func publishPlan() throws -> PublishPlan {
        guard let commit = try tip() else {
            throw ExitError(3, "There is no local \(ref) to publish. Approve a baseline first.")
        }
        let listing = try git.attempt(["ls-remote", "--exit-code", remote, ref])
        guard listing.status == 0 || listing.status == 2 else {
            throw SnapshotError("Cannot reach \(remote): \(listing.error)")
        }
        let replaces = listing.status == 0 ? listing.output.split(separator: "\t").first.map(String.init) : nil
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
        return PublishPlan(
            commit: commit, replaces: replaces, folders: folders, bytes: sizes.reduce(0, +), ref: ref, remote: remote)
    }

    func markPublished(_ commit: String) throws {
        try git.run(["update-ref", tracking, commit])
        if pendingCommit() == commit { try? fm.removeItem(at: store.pending) }
    }
}
