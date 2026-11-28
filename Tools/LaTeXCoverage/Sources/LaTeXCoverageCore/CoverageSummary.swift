import Foundation
import SurimonoFormats

/// A run's numbers, from its documents.
public struct CoverageSummary: Codable, Equatable, Sendable {
    public struct Count: Codable, Equatable, Sendable {
        public var name: String
        /// Papers that have it.
        public var documents: Int
        /// Times it occurs across them.
        public var occurrences: Int
    }

    public var format = DocumentRecord.format
    public var papers = 0
    public var outcomes: [String: Int] = [:]
    public var zeroNotes = 0
    public var atMostThree = 0
    public var atMostTen = 0
    public var medianNotes = 0.0
    public var medianSeconds = 0.0
    public var maximumSeconds = 0.0
    /// Notes by their key's kind (`cmd`, `env`, `file`, `math`, `limit`, `tikz`, `img`…).
    public var notesByKind: [Count] = []
    public var unknownCommands: [Count] = []
    public var unknownEnvironments: [Count] = []
    public var unreadFiles: [Count] = []
    /// Failed formulas by cause, and the commands the bounded checks had no cost for.
    public var formulaCauses: [Count] = []
    public var refusedMathCommands: [Count] = []
    /// Papers that ran out of the expansion allowance, by `limit site`, by the macro expanded last, and the
    /// commands that used the most in them.
    public var limitStops: [Count] = []
    public var limitMacros: [Count] = []
    public var limitHeaviest: [Count] = []
    /// Papers whose first formula over its own allowance stopped at a site, for a kind of reason; and the reasons in
    /// full, which name a rejected definition.
    public var mathStops: [Count] = []
    public var mathStopDetails: [Count] = []

    public init(_ records: [DocumentRecord], top: Int = 40) {
        papers = records.count
        for record in records { outcomes[record.outcome.rawValue, default: 0] += 1 }
        let ok = records.filter { $0.outcome == .ok }
        // A paper that did not finish is not a paper with no notes: it stays in the denominator only.
        let notes = ok.map(\.notes)
        zeroNotes = notes.filter { $0 == 0 }.count
        atMostThree = notes.filter { $0 <= 3 }.count
        atMostTen = notes.filter { $0 <= 10 }.count
        medianNotes = Self.median(notes.map(Double.init))
        medianSeconds = Self.median(ok.map(\.seconds))
        maximumSeconds = ok.map(\.seconds).max() ?? 0
        notesByKind = Self.tally(ok.map { $0.noteKeys.map { String($0.prefix(while: { $0 != ":" })) } }, top: nil)
        func names(_ kind: String) -> [[String]] {
            ok.map { $0.diagnostics.filter { $0.kind == kind }.map(\.name) }
        }
        unknownCommands = Self.tally(names("unknownCommand"), top: top)
        unknownEnvironments = Self.tally(names("unknownEnvironment"), top: top)
        unreadFiles = Self.tally(
            ok.map { $0.diagnostics.filter { $0.kind == "unreadFile" }.map { DocumentRecord.fileKind($0.name) } },
            top: nil)
        let formulas = ok.map { $0.diagnostics.filter { $0.kind == "formula" } }
        formulaCauses = Self.tally(formulas.map { $0.map { $0.cause ?? "unknown" } }, top: nil)
        refusedMathCommands = Self.tally(formulas.map { $0.compactMap(\.command) }, top: top)
        let stopped = ok.compactMap(\.budget).filter { $0.stop != nil }
        limitStops = Self.tally(stopped.map { [$0.stop.map { "\($0.limit) \($0.site)" } ?? ""] }, top: top)
        limitMacros = Self.tally(stopped.map { [$0.stop?.macro ?? "(none)"] }, top: top)
        limitHeaviest = Self.tally(stopped.map { $0.heaviest.prefix(3).map(\.command) }, top: top)
        let mathStopped = ok.compactMap { $0.budget?.mathStop }
        mathStops = Self.tally(
            mathStopped.map { [$0.site + ": " + ($0.detail?.components(separatedBy: " \\").first ?? "")] }, top: top)
        mathStopDetails = Self.tally(mathStopped.map { [$0.detail ?? ""] }, top: top)
    }

    static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    /// Each inner array is one paper's occurrences.
    static func tally(_ papers: [[String]], top: Int?) -> [Count] {
        var documents: [String: Int] = [:]
        var occurrences: [String: Int] = [:]
        for names in papers {
            for name in Set(names) { documents[name, default: 0] += 1 }
            for name in names { occurrences[name, default: 0] += 1 }
        }
        let sorted = documents.keys.sorted {
            (documents[$0] ?? 0, occurrences[$0] ?? 0, $1) > (documents[$1] ?? 0, occurrences[$1] ?? 0, $0)
        }
        return (top.map { Array(sorted.prefix($0)) } ?? sorted).map {
            Count(name: $0, documents: documents[$0] ?? 0, occurrences: occurrences[$0] ?? 0)
        }
    }

    public var markdown: String {
        func percent(_ value: Int) -> String {
            papers == 0 ? "0" : String(format: "%.1f", Double(value) * 100 / Double(papers))
        }
        var lines = [
            "# LaTeX coverage", "",
            "| | papers | % |", "|---|---:|---:|",
            "| papers | \(papers) | |",
            "| zero notes | \(zeroNotes) | \(percent(zeroNotes)) |",
            "| at most 3 notes | \(atMostThree) | \(percent(atMostThree)) |",
            "| at most 10 notes | \(atMostTen) | \(percent(atMostTen)) |",
            "| median notes | \(Self.number(medianNotes)) | |",
            "| seconds (median / max) | \(Self.number(medianSeconds)) / \(Self.number(maximumSeconds)) | |",
        ]
        lines += outcomes.keys.sorted().map { "| outcome \($0) | \(outcomes[$0] ?? 0) | |" }
        for (title, counts) in [
            ("Notes by kind", notesByKind), ("Unknown commands", unknownCommands),
            ("Unknown environments", unknownEnvironments), ("Unread files", unreadFiles),
            ("Formula causes", formulaCauses), ("Commands the math checks refused", refusedMathCommands),
            ("Expansion limit: where it stopped", limitStops), ("Expansion limit: macro expanded last", limitMacros),
            ("Expansion limit: heaviest commands", limitHeaviest), ("Formula expansion limit", mathStops),
            ("Formula expansion limit in full", mathStopDetails),
        ] where !counts.isEmpty {
            lines += ["", "## \(title)", "", "| name | papers | occurrences |", "|---|---:|---:|"]
            lines += counts.map {
                "| `\($0.name.replacingOccurrences(of: "|", with: "\\|"))` | \($0.documents) | \($0.occurrences) |"
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.2f", value)
    }
}

/// Two runs over the same papers, side by side.
public struct CoverageComparison: Equatable, Sendable {
    public struct Change: Equatable, Sendable {
        public var id: String
        public var before: Int
        public var after: Int
    }

    public var before: CoverageSummary
    public var after: CoverageSummary
    /// Papers present in both runs whose notes went down, and up.
    public var better: [Change] = []
    public var worse: [Change] = []
    /// Papers whose outcome changed, such as from ok to timeout.
    public var outcomes: [String] = []
    /// Counted with a different `DocumentRecord.format`: the numbers do not compare.
    public var formatsDiffer: Bool
    /// Read under different read policies (`RunInfo.readPolicy`): the numbers do not compare either.
    public var policiesDiffer: Bool
    /// Papers of the same id read from different main files, which are not compared.
    public var mismatched: [String] = []
    public var onlyBefore: [String] = []
    public var onlyAfter: [String] = []
    /// Ids a run lists twice; only the first is compared.
    public var duplicated: [String] = []

    public init(
        before: [DocumentRecord], after: [DocumentRecord], beforeRun: RunInfo? = nil, afterRun: RunInfo? = nil
    ) {
        self.before = CoverageSummary(before)
        self.after = CoverageSummary(after)
        formatsDiffer = Set((before + after).map(\.format)).count > 1
        policiesDiffer = (beforeRun?.readPolicy ?? RunInfo.paperFolder) != (afterRun?.readPolicy ?? RunInfo.paperFolder)
        var twice = Set<String>()
        func index(_ records: [DocumentRecord]) -> [String: DocumentRecord] {
            var result: [String: DocumentRecord] = [:]
            for record in records {
                if result[record.id] != nil { twice.insert(record.id) } else { result[record.id] = record }
            }
            return result
        }
        let earlier = index(before)
        let later = index(after)
        onlyBefore = earlier.keys.filter { later[$0] == nil }.sorted()
        onlyAfter = later.keys.filter { earlier[$0] == nil }.sorted()
        duplicated = twice.sorted()
        // Runs read or counted differently are shown side by side only.
        guard !formatsDiffer, !policiesDiffer else { return }
        func manuscript(_ record: DocumentRecord) -> String {
            record.folder.map { $0 == "." ? record.main : $0 + "/" + record.main } ?? record.main
        }
        for record in later.values.sorted(by: { $0.id < $1.id }) where !twice.contains(record.id) {
            guard let old = earlier[record.id] else { continue }
            guard old.main == record.main, old.folder == nil || record.folder == nil || old.folder == record.folder
            else {
                mismatched.append("\(record.id): \(manuscript(old)) → \(manuscript(record))")
                continue
            }
            if old.outcome != record.outcome {
                outcomes.append("\(record.id): \(old.outcome.rawValue) → \(record.outcome.rawValue)")
            }
            guard old.outcome == .ok, record.outcome == .ok else { continue }
            let change = Change(id: record.id, before: old.notes, after: record.notes)
            if change.after < change.before { better.append(change) }
            if change.after > change.before { worse.append(change) }
        }
    }

    public var markdown: String {
        var lines =
            formatsDiffer ? ["> The runs were counted in different formats; the numbers do not compare.", ""] : []
        if policiesDiffer {
            lines += ["> The runs were read with different policies; the numbers do not compare.", ""]
        }
        if formatsDiffer || policiesDiffer {
            lines += ["| | before | after |", "|---|---:|---:|"]
            for (name, a, b) in [
                ("papers", Double(before.papers), Double(after.papers)),
                ("zero notes", Double(before.zeroNotes), Double(after.zeroNotes)),
                ("at most 3 notes", Double(before.atMostThree), Double(after.atMostThree)),
                ("at most 10 notes", Double(before.atMostTen), Double(after.atMostTen)),
                ("median notes", before.medianNotes, after.medianNotes),
            ] {
                lines.append("| \(name) | \(CoverageSummary.number(a)) | \(CoverageSummary.number(b)) |")
            }
            return lines.joined(separator: "\n") + "\n"
        }
        lines += ["| | before | after | change |", "|---|---:|---:|---:|"]
        func row(_ name: String, _ a: Double, _ b: Double) {
            let change = b - a
            lines.append(
                "| \(name) | \(CoverageSummary.number(a)) | \(CoverageSummary.number(b)) | "
                    + (change > 0 ? "+" : "") + CoverageSummary.number(change) + " |")
        }
        row("papers", Double(before.papers), Double(after.papers))
        row("zero notes", Double(before.zeroNotes), Double(after.zeroNotes))
        row("at most 3 notes", Double(before.atMostThree), Double(after.atMostThree))
        row("at most 10 notes", Double(before.atMostTen), Double(after.atMostTen))
        row("median notes", before.medianNotes, after.medianNotes)
        let kinds = Set(before.notesByKind.map(\.name) + after.notesByKind.map(\.name)).sorted()
        for kind in kinds {
            row(
                "notes: \(kind)", Double(before.notesByKind.first { $0.name == kind }?.occurrences ?? 0),
                Double(after.notesByKind.first { $0.name == kind }?.occurrences ?? 0))
        }
        lines += ["", "Better: \(better.count) papers. Worse: \(worse.count) papers."]
        for (title, changes) in [("Worse", worse), ("Better", better)] where !changes.isEmpty {
            lines += ["", "## \(title)", "", "| paper | before | after |", "|---|---:|---:|"]
            lines += changes.map { "| \($0.id) | \($0.before) | \($0.after) |" }
        }
        for (title, ids) in [
            ("Different main files (not compared)", mismatched), ("Only in the earlier run", onlyBefore),
            ("Only in the later run", onlyAfter), ("Listed twice", duplicated),
        ] where !ids.isEmpty {
            lines += ["", "## \(title)", ""] + ids.map { "- \($0)" }
        }
        if !outcomes.isEmpty { lines += ["", "## Outcomes changed", ""] + outcomes.map { "- \($0)" } }
        return lines.joined(separator: "\n") + "\n"
    }
}

/// How a run read its papers, kept beside its documents so that runs read differently are not compared as equals.
public struct RunInfo: Codable, Equatable, Sendable {
    /// Every file under the paper's folder may be read, as if its folder had been allowed in the app. The app,
    /// with no folder allowed, reads only beside the main file.
    public static let paperFolder = "paper-folder"

    public var format = DocumentRecord.format
    public var readPolicy: String
    public var maximumFileSize: Int
    public var timeout: Double?
    public var jobs: Int?

    public init(
        readPolicy: String = paperFolder, maximumFileSize: Int = 8_000_004, timeout: Double? = nil, jobs: Int? = nil
    ) {
        self.readPolicy = readPolicy
        self.maximumFileSize = maximumFileSize
        self.timeout = timeout
        self.jobs = jobs
    }
}

/// Where a run writes, checked before it reads anything: never into the corpus, never over the baseline.
public enum RunPaths {
    public struct Refused: Error, Equatable {
        public var message: String
    }

    public static func check(out: URL, corpus: URL, baseline: URL?) throws {
        func real(_ url: URL) -> String {
            // The output may not exist yet: resolve the deepest folder that does.
            var existing = url.standardizedFileURL
            var rest: [String] = []
            while (try? ConfinedFile.canonicalPath(existing)) == nil, existing.pathComponents.count > 1 {
                rest.insert(existing.lastPathComponent, at: 0)
                existing.deleteLastPathComponent()
            }
            let base = (try? ConfinedFile.canonicalPath(existing)) ?? existing.path
            return ([base] + rest).joined(separator: "/")
        }
        func within(_ path: String, _ folder: String) -> Bool { path == folder || path.hasPrefix(folder + "/") }
        let output = real(out)
        guard !within(output, real(corpus)) else { throw Refused(message: "the output is inside the corpus") }
        if let baseline {
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: baseline.path, isDirectory: &isDirectory)
            let folder = real(isDirectory.boolValue ? baseline : baseline.deletingLastPathComponent())
            guard !within(folder, output), !within(output, folder) else {
                throw Refused(message: "the output would write over the baseline")
            }
        }
    }

    /// A page's file name, distinct for distinct ids (`a/b` and `a_b` included) and safe as one path component.
    public static func pageName(_ id: String) -> String {
        var allowed = CharacterSet.alphanumerics
        // Dots are encoded too, so that no id becomes `.` or `..`.
        allowed.insert(charactersIn: "_-")
        return id.addingPercentEncoding(withAllowedCharacters: allowed) ?? String(id.hashValue)
    }
}

/// The run's limits, checked before any worker starts.
public struct RunSettings: Equatable, Sendable {
    public struct Invalid: Error, Equatable {
        public var message: String
    }

    public var jobs: Int
    public var timeout: Double

    public init(jobs: Int, timeout: Double) throws {
        guard jobs >= 1 else { throw Invalid(message: "--jobs must be at least 1") }
        guard timeout.isFinite, timeout > 0 else { throw Invalid(message: "--timeout must be a positive number") }
        self.jobs = jobs
        self.timeout = timeout
    }
}

public enum CoverageFiles {
    public static let documents = "documents.jsonl"
    public static let run = "run.json"

    public static func write(_ records: [DocumentRecord], to folder: URL, run info: RunInfo = RunInfo()) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var lines = Data()
        for record in records.sorted(by: { $0.id < $1.id }) {
            lines.append(try encoder.encode(record))
            lines.append(0x0A)
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try lines.write(to: folder.appending(path: documents), options: .atomic)
        try encoder.encode(info).write(to: folder.appending(path: run), options: .atomic)
        // One line per paper, for a spreadsheet or a quick diff between runs.
        let table =
            ["id,outcome,notes,seconds"]
            + records.sorted(by: { $0.id < $1.id }).map {
                "\($0.id),\($0.outcome.rawValue),\($0.notes),\(String(format: "%.2f", $0.seconds))"
            }
        try Data((table.joined(separator: "\n") + "\n").utf8).write(
            to: folder.appending(path: "notes.csv"), options: .atomic)
        let summary = CoverageSummary(records)
        encoder.outputFormatting.insert(.prettyPrinted)
        try encoder.encode(summary).write(to: folder.appending(path: "summary.json"), options: .atomic)
        try Data(summary.markdown.utf8).write(to: folder.appending(path: "summary.md"), options: .atomic)
    }

    /// The run's `run.json`, for a run folder or its `documents.jsonl`; nil for a run written before it existed.
    public static func readInfo(_ url: URL) throws -> RunInfo? {
        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        let file = (isDirectory.boolValue ? url : url.deletingLastPathComponent()).appending(path: run)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try JSONDecoder().decode(RunInfo.self, from: Data(contentsOf: file))
    }

    /// A run folder, or its `documents.jsonl`.
    public static func read(_ url: URL) throws -> [DocumentRecord] {
        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        let file = isDirectory.boolValue ? url.appending(path: documents) : url
        let decoder = JSONDecoder()
        return try String(decoding: Data(contentsOf: file), as: UTF8.self).split(separator: "\n").map {
            try decoder.decode(DocumentRecord.self, from: Data($0.utf8))
        }
    }
}
