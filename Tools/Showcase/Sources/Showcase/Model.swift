import Foundation

/// The outcome of one launch, and of a step after its retry.
enum Status: String, Codable, Sendable, Comparable {
    /// The output was written and no crash report matched the launch.
    case ok
    /// The app did not finish within the limit (or reported its own deadline).
    case timeout
    /// A crash report of the Debug bundle matched a process of the launch.
    case crash
    /// The app exited without writing the output, or reported an issue.
    case failed
    /// The source file does not exist.
    case missing

    private var rank: Int { [.ok: 0, .failed: 1, .missing: 1, .timeout: 2, .crash: 3][self] ?? 0 }
    static func < (a: Status, b: Status) -> Bool { a.rank < b.rank }
}

struct CrashReport: Codable, Equatable, Sendable {
    /// The copy inside the document folder.
    var file: String
    var pid: Int?
    var exception: String?
    /// The report's own file name in DiagnosticReports, so a later look does not count it twice.
    var source: String? = nil
}

struct Attempt: Codable, Sendable {
    var status: Status
    var seconds: Double
    var detail: String? = nil
    var crashes: [CrashReport] = []
    /// A `sample` of the hung process, inside the document folder.
    var sample: String? = nil
    /// The app processes seen for this launch, kept to look for late crash reports.
    var pids: [Int]? = nil
}

/// One output of a document (the window image or the reading PDF): its final status and every attempt.
struct Step: Codable, Sendable {
    var status: Status
    var attempts: [Attempt]
    /// True when an attempt failed and the retry succeeded.
    var flaky: Bool { status == .ok && attempts.contains { $0.status != .ok } }
    var crashes: [CrashReport] { attempts.flatMap(\.crashes) }
    var seconds: Double { attempts.reduce(0) { $0 + $1.seconds } }
    /// The worst status of any attempt.
    var worst: Status { attempts.map(\.status).max() ?? status }
}

struct PageFacts: Codable, Equatable, Sendable {
    var width: Double
    var height: Double
    var images: Int
    var characters: Int
}

/// What the comparison needs from a reading PDF without opening it again.
struct PDFFacts: Codable, Equatable, Sendable {
    var pages: [PageFacts]
    var textSHA256: String
    var pageCount: Int { pages.count }
    var images: Int { pages.reduce(0) { $0 + $1.images } }
}

struct DocumentResult: Codable, Sendable {
    var id: String
    var path: String
    var window: Step
    var reading: Step
    var facts: PDFFacts?
    /// SHA-256 of the main file when it was captured: a different value means the input changed, not the app.
    var sourceSHA256: String? = nil
    var key: String { safeName(id) }
}

struct RunRecord: Codable, Sendable {
    enum Purpose: String, Codable, Sendable {
        /// This checkout's build.
        case normal
        /// A build of another ref (`make showcase-run REF=`).
        case reference
        /// Converted from an older capture folder (`make showcase-import`).
        case imported
    }
    var set: SetName
    var run: String
    var purpose: Purpose
    var ref: String?
    var commit: String
    var dirty: Bool
    var appVersion: String
    var macOS: String
    var source: String
    /// The conditions a comparison should share: macOS major version, app build, main display scale and the
    /// system appearance. Nil in runs of older versions of the tool and in imported runs.
    var osMajor: Int? = nil
    var appBuild: String? = nil
    var displayScale: Double? = nil
    var appearance: String? = nil
    var started: String
    var finished: String?
    var interrupted: Bool?
    var documents: [DocumentResult]

    /// Replaces the results of the same documents and keeps the others (a reference run captured in parts).
    mutating func merge(_ results: [DocumentResult]) {
        for result in results {
            if let i = documents.firstIndex(where: { $0.id == result.id }) {
                documents[i] = result
            } else {
                documents.append(result)
            }
        }
    }
}

/// Runs live in `<git common dir>/surimono-snapshots/showcase-runs/<set>/<run>/` (or under `SNAPSHOT_STORE`), shared
/// by every worktree and never committed.
struct Store {
    let root: URL

    static func resolve(repo: URL, environment: [String: String]) throws -> Store {
        if let custom = environment["SNAPSHOT_STORE"], !custom.isEmpty {
            let url = URL(fileURLWithPath: custom, relativeTo: repo).standardizedFileURL
            return Store(root: url.appendingPathComponent("showcase-runs", isDirectory: true))
        }
        let common = try shell("/usr/bin/git", ["rev-parse", "--path-format=absolute", "--git-common-dir"], in: repo)
        return Store(
            root: URL(fileURLWithPath: common, isDirectory: true)
                .appendingPathComponent("surimono-snapshots/showcase-runs", isDirectory: true))
    }

    func folder(_ set: SetName) -> URL { root.appendingPathComponent(set.rawValue, isDirectory: true) }
    func run(_ set: SetName, _ name: String) -> URL { folder(set).appendingPathComponent(name, isDirectory: true) }

    func records(_ set: SetName) -> [RunRecord] {
        let names = (try? fm.contentsOfDirectory(atPath: folder(set).path)) ?? []
        return names.compactMap { try? read(RunRecord.self, run(set, $0).appendingPathComponent("run.json")) }
            .sorted { ($0.started, $0.run) < ($1.started, $1.run) }
    }
}

/// The run to report on: `RUN=` or the newest normal run. The run to compare with: `AGAINST=`, the reference run of
/// `REF=` on this macOS major, or else the newest run older than the current one. Nil when there is none.
func resolveRuns(
    _ records: [RunRecord], run: String?, against: String?, ref: String?, macOSMajor: Int
) throws -> (current: RunRecord, previous: RunRecord?) {
    let current: RunRecord
    if let run, !run.isEmpty {
        guard let found = records.first(where: { $0.run == run }) else { throw ShowcaseError("No run named \(run)") }
        current = found
    } else {
        guard let newest = records.last(where: { $0.purpose == .normal }) else {
            throw ShowcaseError("No run of this set yet: make showcase-run first", code: 3)
        }
        current = newest
    }
    if let against, !against.isEmpty {
        guard let found = records.first(where: { $0.run == against }) else {
            throw ShowcaseError("No run named \(against) to compare with", code: 3)
        }
        return (current, found)
    }
    if let ref, !ref.isEmpty {
        let name = referenceRunName(ref: ref, macOSMajor: macOSMajor)
        guard let found = records.first(where: { $0.run == name }) else {
            throw ShowcaseError("No reference run \(name): make showcase-run SET=… REF=\(ref) first", code: 3)
        }
        return (current, found)
    }
    // Automatically only a captured (not imported) run of the same documents on the same macOS major; AGAINST= or
    // REF= choose any.
    let older = records.filter {
        $0.run != current.run && $0.purpose != .imported
            && ($0.started, $0.run) < (current.started, current.run) && $0.source == current.source
            && ($0.osMajor == nil || current.osMajor == nil || $0.osMajor == current.osMajor)
    }
    return (current, older.last)
}

/// Differences in the conditions of two runs that can change the output without any change in the app.
func conditionWarnings(_ current: RunRecord, _ other: RunRecord) -> [String] {
    var warnings: [String] = []
    func differ<T: Equatable>(_ a: T?, _ b: T?) -> Bool { a != nil && b != nil && a != b }
    if differ(current.osMajor, other.osMajor) {
        warnings.append("macOS differs: \(current.macOS) / \(other.macOS)")
    }
    if differ(current.displayScale, other.displayScale) {
        warnings.append("Main display scale differs: \(current.displayScale ?? 0)x / \(other.displayScale ?? 0)x")
    }
    if differ(current.appearance, other.appearance) {
        warnings.append("System appearance differs: \(current.appearance ?? "") / \(other.appearance ?? "")")
    }
    if current.source != other.source {
        warnings.append("Documents come from different folders: \(current.source) / \(other.source)")
    }
    let changed = current.documents.filter { doc in
        guard let mine = doc.sourceSHA256,
            let theirs = other.documents.first(where: { $0.id == doc.id })?.sourceSHA256
        else { return false }
        return mine != theirs
    }.map(\.id)
    if !changed.isEmpty { warnings.append("Main files differ (input changed): " + changed.joined(separator: " ")) }
    return warnings
}

func referenceRunName(ref: String, macOSMajor: Int) -> String {
    "ref-" + safeName(ref) + "-macos" + String(macOSMajor)
}

func newRunName(date: Date = Date()) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.dateFormat = "yyyyMMdd-HHmmss"
    return formatter.string(from: date) + "-" + UUID().uuidString.prefix(8).lowercased()
}
