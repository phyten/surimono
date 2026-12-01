import Darwin
import Foundation

/// `surimono-showcase <command> [--name value]…`, run from the repository root.
///
/// - `run --set S --app <Surimono.app> [--dir D] [--only "…"] [--run NAME] [--ref REF --commit SHA]`
/// - `compare --set S [--dir D] [--run NAME] [--against NAME] [--ref REF]`
/// - `import --set S --from <old capture folder> --name NAME [--dir D]`
/// - `select --set S [--dir D] [--only "…"]` prints the documents (no GUI)
/// - `list --set S` prints the stored runs
@main
enum CLI {
    static func main() {
        do { exit(try execute(Array(CommandLine.arguments.dropFirst()))) } catch let error as ShowcaseError {
            FileHandle.standardError.write(Data("showcase: \(error)\n".utf8))
            exit(error.code)
        } catch {
            FileHandle.standardError.write(Data("showcase: \(error)\n".utf8))
            exit(2)
        }
    }

    static func options(_ args: ArraySlice<String>) throws -> [String: String] {
        var result: [String: String] = [:]
        var rest = args
        while let flag = rest.popFirst() {
            guard flag.hasPrefix("--"), let value = rest.popFirst() else { throw ShowcaseError("Bad argument \(flag)") }
            result[String(flag.dropFirst(2))] = value
        }
        return result
    }

    static func execute(_ args: [String]) throws -> Int32 {
        guard let command = args.first else {
            throw ShowcaseError("usage: surimono-showcase run|compare|import|select|list")
        }
        let opts = try options(args.dropFirst())
        func value(_ key: String) -> String? { opts[key].flatMap { $0.isEmpty ? nil : $0 } }
        let root = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        guard let setValue = value("set") else { throw ShowcaseError("Pass SET=1, SET=2 or SET=arxiv") }
        let set = try SetName.parse(setValue)
        let directory = value("dir").map { URL(fileURLWithPath: $0, relativeTo: root).standardizedFileURL }
        func loadCorpus() throws -> Corpus { try Corpus.load(set, root: root, directory: directory) }
        let store = try Store.resolve(repo: root, environment: ProcessInfo.processInfo.environment)
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion

        switch command {
        case "select":
            for doc in try select(loadCorpus().documents, only: value("only") ?? "") { print(doc.id + "\t" + doc.path) }
            return 0
        case "list":
            for record in store.records(set) {
                print(
                    [
                        record.run, record.purpose.rawValue, record.ref ?? "", String(record.commit.prefix(10)),
                        "\(record.documents.count) docs", record.started,
                    ].joined(separator: "  "))
            }
            return 0
        case "run":
            guard let appPath = value("app") else { throw ShowcaseError("Pass --app <Surimono.app>") }
            let app = URL(fileURLWithPath: appPath, relativeTo: root).standardizedFileURL
            guard let bundle = Bundle(url: app), bundle.bundleIdentifier == debugBundle else {
                throw ShowcaseError("Expected the Debug app (\(debugBundle)) at \(app.path)")
            }
            let corpus = try loadCorpus()
            let documents = try select(corpus.documents, only: value("only") ?? "")
            let reference = value("ref")
            let name = value("run") ?? reference.map { referenceRunName(ref: $0, macOSMajor: major) } ?? newRunName()
            let folder = store.run(set, name)
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let others = processes(of: app)
            guard others.isEmpty else {
                throw ShowcaseError(
                    "This build is already running (pid \(others.map(String.init).joined(separator: " "))); quit it first"
                )
            }
            let source = reference == nil ? root : nil
            var record =
                (try? read(RunRecord.self, folder.appendingPathComponent("run.json")))
                ?? RunRecord(
                    set: set, run: name, purpose: reference == nil ? .normal : .reference, ref: reference,
                    commit: value("commit") ?? (try? shell("/usr/bin/git", ["rev-parse", "HEAD"], in: root))
                        ?? "unknown",
                    dirty: source.map {
                        (try? shell("/usr/bin/git", ["status", "--porcelain"], in: $0).isEmpty == false) ?? false
                    } ?? false,
                    appVersion: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                        ?? "unknown",
                    macOS: ProcessInfo.processInfo.operatingSystemVersionString, source: corpus.source.path,
                    started: timestamp(), finished: nil, documents: [])
            record.interrupted = nil
            print("Capturing \(documents.count) documents of \(set.rawValue) into \(folder.path)")
            let interrupt = Interrupt()
            let base = record
            try preservingRecentFiles {
                let capturer = Capturer(app: app, corpus: corpus, runFolder: folder, interrupt: interrupt)
                try capturer.capture(documents) { results in
                    var updated = base
                    updated.merge(results)
                    record = updated
                    try write(try encoded(updated), folder.appendingPathComponent("run.json"))
                }
            }
            record.finished = timestamp()
            record.interrupted = interrupt.cancelled ? true : nil
            try write(try encoded(record), folder.appendingPathComponent("run.json"))
            let captured = record.documents.filter { doc in documents.contains { $0.id == doc.id } }
            let bad = captured.filter { $0.window.worst != .ok || $0.reading.worst != .ok }
            print("Run \(name): \(captured.count) captured, \(bad.count) with a failed attempt")
            for doc in bad {
                print(
                    "  \(doc.id)  window \(doc.window.attempts.map(\.status.rawValue).joined(separator: "→"))"
                        + "  pdf \(doc.reading.attempts.map(\.status.rawValue).joined(separator: "→"))")
            }
            if interrupt.cancelled { throw ShowcaseError("Interrupted; the run keeps what was captured", code: 130) }
            return 0
        case "import":
            guard let from = value("from"), let name = value("name") else {
                throw ShowcaseError("Pass FROM=<old capture folder> NAME=<run name>")
            }
            let folder = store.run(set, safeName(name))
            guard !fm.fileExists(atPath: folder.path) else { throw ShowcaseError("Run \(name) already exists") }
            let record = try importLegacy(
                corpus: try loadCorpus(), from: URL(fileURLWithPath: from, relativeTo: root).standardizedFileURL,
                into: folder,
                name: safeName(name))
            try write(try encoded(record), folder.appendingPathComponent("run.json"))
            print("Imported \(record.documents.count) documents into \(folder.path)")
            return 0
        case "compare":
            let records = store.records(set)
            let (current, previous) = try resolveRuns(
                records, run: value("run"), against: value("against"), ref: value("ref"), macOSMajor: major)
            let currentFolder = store.run(set, current.run)
            let reportFolder = currentFolder.appendingPathComponent(
                "compare-" + (previous.map { safeName($0.run) } ?? "none"), isDirectory: true)
            try? fm.removeItem(at: reportFolder)
            try fm.createDirectory(at: reportFolder, withIntermediateDirectories: true)
            let thresholds = Thresholds()
            var comparisons: [DocumentComparison] = []
            for doc in current.documents {
                let before = previous?.documents.first { $0.id == doc.id }
                comparisons.append(
                    compareDocument(
                        before: before,
                        beforeFolder: previous.map { store.run(set, $0.run).appendingPathComponent("docs/" + doc.key) },
                        after: doc, afterFolder: currentFolder.appendingPathComponent("docs/" + doc.key),
                        reportFolder: reportFolder, thresholds: thresholds))
            }
            let report = makeReport(
                set: set, current: current, against: previous, thresholds: thresholds, comparisons: comparisons)
            try write(try encoded(report), reportFolder.appendingPathComponent("report.json"))
            try write(
                Data(reportHTML(report, sourceRoot: current.source).utf8),
                reportFolder.appendingPathComponent("report.html"))
            for line in summaryLines(report) { print(line) }
            print("Report: \(reportFolder.appendingPathComponent("report.html").path)")
            if previous == nil { print("Nothing to compare against: capture another run or pass AGAINST= / REF=") }
            return report.exitCode
        default:
            throw ShowcaseError("Unknown command \(command)")
        }
    }
}
