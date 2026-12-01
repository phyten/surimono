import Foundation

struct VerifyIssue: Equatable {
    let error: Bool
    let message: String
}

/// Checks the numeric baselines on master without the GUI: complete json/txt pairs, an environment record for every
/// case, one macOS version matching meta.json, and the same approval as the store ref's meta.json when the ref is
/// available. Baselines approved before meta.json existed only get warnings, apart from broken pairs. The ref is
/// shared by every branch, so a ref that differs from this branch's meta.json is a warning unless `strict`, which the
/// update flow uses right after an approval.
func verify(base: URL, cases: [SnapshotCase], repository: BaselineRepository?, strict: Bool = false) throws
    -> [VerifyIssue]
{
    var issues: [VerifyIssue] = []
    func error(_ message: String) { issues.append(VerifyIssue(error: true, message: message)) }
    func warning(_ message: String) { issues.append(VerifyIssue(error: false, message: message)) }
    let root = base.appendingPathComponent("baseline")
    let documents = Set(cases.filter { $0.kind == .document }.map(\.id))
    let folders = try fm.contentsOfDirectory(atPath: root.path).filter { !$0.hasPrefix(".") }.sorted()
    for folder in folders {
        guard folder.hasSuffix("x"), let scale = Double(folder.dropLast()), scaleFolder(scale) == folder else {
            error("baseline/\(folder): not a scale folder such as 2x")
            continue
        }
        let numeric = try NumericBaseline(base: base, scale: scale)
        let approved = numeric.meta != nil
        let names = try fm.contentsOfDirectory(atPath: numeric.directory.path)
        let reserved: Set<String> = ["environment", "meta"]
        let jsons = Set(names.filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }).subtracting(reserved)
        let texts = Set(names.filter { $0.hasSuffix(".txt") }.map { String($0.dropLast(4)) })
        for id in jsons.union(texts).sorted() {
            guard jsons.contains(id), texts.contains(id) else {
                error("\(folder)/\(id): " + (jsons.contains(id) ? ".json without .txt" : ".txt without .json"))
                continue
            }
            do {
                let doc = try read(Document.self, numeric.directory.appendingPathComponent(id + ".json"))
                let text = try Data(contentsOf: numeric.directory.appendingPathComponent(id + ".txt"))
                if digest(text) != doc.textSHA256 || text != Data(doc.text.utf8) {
                    error("\(folder)/\(id): .txt and .json differ")
                }
            } catch { issues.append(VerifyIssue(error: true, message: "\(folder)/\(id): \(error)")) }
        }
        guard numeric.exists else {
            if !jsons.isEmpty { error("\(folder): numbers without environment.json") }
            continue
        }
        let unrecorded = jsons.subtracting(numeric.environment.keys).sorted()
        if !unrecorded.isEmpty {
            let message = "\(folder): no environment record for \(unrecorded.joined(separator: ", "))"
            approved ? error(message) : warning(message)
        }
        let orphaned = Set(numeric.environment.keys).subtracting(jsons).sorted()
        if !orphaned.isEmpty {
            error("\(folder): environment records without numbers: \(orphaned.joined(separator: ", "))")
        }
        let stale = jsons.subtracting(documents).sorted()
        if !stale.isEmpty { warning("\(folder): not in cases.json: \(stale.joined(separator: ", "))") }
        let missing = documents.subtracting(jsons).sorted()
        if !missing.isEmpty {
            warning(
                "\(folder): \(missing.count) document cases have no numeric baseline: \(missing.joined(separator: ", "))"
            )
        }
        guard let meta = numeric.meta else {
            warning(
                "\(folder): no meta.json (approved before the baseline store): \(numeric.summary). Re-baseline every case with REBASELINE=1."
            )
            continue
        }
        if meta.scale != scale { error("\(folder)/meta.json: scale \(meta.scale)") }
        for (id, record) in numeric.environment.sorted(by: { $0.key < $1.key }) {
            let major = SystemVersion.parse(record.macOS)?.major
            if major != meta.major {
                error("\(folder)/\(id): recorded on \(record.macOS); meta.json says macOS \(meta.major)")
            }
        }
        guard let repository else { continue }
        guard try repository.tip() != nil else {
            let message = "\(folder): no local \(repository.ref); the cross-check with the visual baseline was skipped"
            strict ? error(message) : warning(message)
            continue
        }
        if let stored = try repository.meta(major: meta.major, scale: scale) {
            if !stored.matches(meta) {
                let message = "\(folder): meta.json (\(meta.label)) differs from \(repository.ref) (\(stored.label))"
                strict ? error(message) : warning(message)
            }
        } else {
            let message = "\(folder): \(repository.ref) has no \(meta.major)/\(folder); fetch it or approve again"
            strict ? error(message) : warning(message)
        }
    }
    return issues
}
