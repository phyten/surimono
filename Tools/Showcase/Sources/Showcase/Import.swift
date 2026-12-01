import Foundation

/// The file stem the 2026-11 QA scripts used for a document (`pdf/<stem>.pdf`, `shots/<stem>.png`).
func legacyStem(_ set: SetName, _ doc: ShowcaseDocument) -> String {
    switch set {
    case .set1: return doc.path.replacingOccurrences(of: "/", with: "__")
    case .set2: return doc.id + "__" + doc.path.replacingOccurrences(of: "/", with: "__")
    case .arxiv: return doc.id
    }
}

/// Statuses of the old `log.csv` rows (`<key columns>, shot status, seconds, pdf status, seconds`), keyed by the
/// first key column (set 1: the path; set 2 and arXiv: the ID). `log-retry.csv` rows replace the first attempt.
func legacyStatuses(_ csv: String) -> [String: (window: Status, windowSeconds: Double, pdf: Status, pdfSeconds: Double)]
{
    func status(_ value: String) -> Status {
        switch value {
        case "ok": return .ok
        case "timeout": return .timeout
        case "crash": return .crash
        case "missing-file": return .missing
        default: return .failed
        }
    }
    var result: [String: (Status, Double, Status, Double)] = [:]
    for row in parseCSV(csv) where row.count >= 5 {
        let n = row.count
        result[row[0]] = (status(row[n - 4]), Double(row[n - 3]) ?? 0, status(row[n - 2]), Double(row[n - 1]) ?? 0)
    }
    return result
}

/// Converts a capture folder of the 2026-11 QA scripts into a run, so a new run can be compared with it.
func importLegacy(corpus: Corpus, from folder: URL, into runFolder: URL, name: String) throws -> RunRecord {
    var statuses = legacyStatuses(
        (try? String(contentsOf: folder.appendingPathComponent("log.csv"), encoding: .utf8)) ?? "")
    if let retry = try? String(contentsOf: folder.appendingPathComponent("log-retry.csv"), encoding: .utf8) {
        statuses.merge(legacyStatuses(retry)) { _, new in new }
    }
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
        var result = DocumentResult(
            id: doc.id, path: doc.path,
            window: Step(status: found.window, attempts: [Attempt(status: found.window, seconds: found.windowSeconds)]),
            reading: Step(status: found.pdf, attempts: [Attempt(status: found.pdf, seconds: found.pdfSeconds)]))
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
