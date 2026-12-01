import Foundation

/// The file stem the 2026-11 QA scripts used for a document (`pdf/<stem>.pdf`, `shots/<stem>.png`).
func legacyStem(_ set: SetName, _ doc: ShowcaseDocument) -> String {
    switch set {
    case .set1: return doc.path.replacingOccurrences(of: "/", with: "__")
    case .set2: return doc.id + "__" + doc.path.replacingOccurrences(of: "/", with: "__")
    case .arxiv: return doc.id
    }
}

/// The steps of the old logs (`<key columns>, shot status, seconds, pdf status, seconds`), keyed by the first key
/// column (set 1: the path; set 2 and arXiv: the ID). A `log-retry.csv` row is the second attempt after the first
/// row, so a timeout that passed on the retry stays visible as a flaky step.
func legacySteps(first: String, retry: String?) -> [String: (window: Step, reading: Step)] {
    func status(_ value: String) -> Status {
        switch value {
        case "ok": return .ok
        case "timeout": return .timeout
        case "crash": return .crash
        case "missing-file": return .missing
        default: return .failed
        }
    }
    var attempts: [String: (window: [Attempt], reading: [Attempt])] = [:]
    for csv in [first, retry ?? ""] {
        for row in parseCSV(csv) where row.count >= 5 {
            let n = row.count
            var entry = attempts[row[0]] ?? ([], [])
            entry.window.append(Attempt(status: status(row[n - 4]), seconds: Double(row[n - 3]) ?? 0))
            entry.reading.append(Attempt(status: status(row[n - 2]), seconds: Double(row[n - 1]) ?? 0))
            attempts[row[0]] = entry
        }
    }
    return attempts.mapValues { entry in
        (
            Step(status: entry.window.last?.status ?? .failed, attempts: entry.window),
            Step(status: entry.reading.last?.status ?? .failed, attempts: entry.reading)
        )
    }
}

/// Converts a capture folder of the 2026-11 QA scripts into a run, so a new run can be compared with it.
func importLegacy(corpus: Corpus, from folder: URL, into runFolder: URL, name: String) throws -> RunRecord {
    let statuses = legacySteps(
        first: (try? String(contentsOf: folder.appendingPathComponent("log.csv"), encoding: .utf8)) ?? "",
        retry: try? String(contentsOf: folder.appendingPathComponent("log-retry.csv"), encoding: .utf8))
    guard !statuses.isEmpty else { throw ShowcaseError("No log.csv in \(folder.path)") }
    var record = RunRecord(
        set: corpus.set, run: name, purpose: .imported, ref: folder.path, commit: "unknown", dirty: false,
        appVersion: "unknown", macOS: "unknown", source: corpus.source.path, started: timestamp(), finished: nil,
        documents: [])
    for doc in corpus.documents {
        let key = corpus.set == .set1 ? doc.path : doc.id
        guard let found = statuses[key] else { continue }
        let stem = legacyStem(corpus.set, doc)
        let target = runFolder.appendingPathComponent("docs/" + doc.key, isDirectory: true)
        try fm.createDirectory(at: target, withIntermediateDirectories: true)
        let png = folder.appendingPathComponent("shots/" + stem + ".png")
        let pdf = folder.appendingPathComponent("pdf/" + stem + ".pdf")
        if fm.fileExists(atPath: png.path) { try fm.copyItem(at: png, to: target.appendingPathComponent("window.png")) }
        var result = DocumentResult(id: doc.id, path: doc.path, window: found.window, reading: found.reading)
        if fm.fileExists(atPath: pdf.path) {
            let copy = target.appendingPathComponent("reading.pdf")
            try fm.copyItem(at: pdf, to: copy)
            if let opened = try? ReadingPDF(copy) { result.facts = try? opened.facts() }
        }
        record.documents.append(result)
    }
    guard !record.documents.isEmpty else { throw ShowcaseError("No document of the set matched \(folder.path)") }
    record.finished = timestamp()
    return record
}
