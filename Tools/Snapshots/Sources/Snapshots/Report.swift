import Foundation

struct EnvironmentRecord: Codable, Equatable {
    let macOS: String
    let fonts: [String]
}

/// The numbers and text kept in Git under `Snapshots/baseline/<scale>x/`.
struct NumericBaseline {
    let directory: URL
    let scale: Double
    let exists: Bool
    let environment: [String: EnvironmentRecord]
    let meta: BaselineMeta?

    init(base: URL, scale: Double) throws {
        guard scale.isFinite, scale > 0 else { throw SnapshotError("Invalid main display scale") }
        self.scale = scale
        directory = base.appendingPathComponent("baseline/" + scaleFolder(scale))
        let environmentFile = directory.appendingPathComponent("environment.json")
        exists = fm.fileExists(atPath: environmentFile.path)
        environment = exists ? try read([String: EnvironmentRecord].self, environmentFile) : [:]
        let metaFile = directory.appendingPathComponent("meta.json")
        meta = fm.fileExists(atPath: metaFile.path) ? try read(BaselineMeta.self, metaFile) : nil
    }

    /// How many records each macOS version wrote.
    var versions: [String: Int] {
        Dictionary(grouping: environment.values, by: \.macOS).mapValues(\.count)
    }
    /// The one major version of the baseline: the meta's, or for an older baseline without one, the version every
    /// record shares. Nil when the records mix versions or none is readable.
    var major: Int? {
        if let meta { return meta.major }
        let majors = Set(environment.values.map { SystemVersion.parse($0.macOS)?.major })
        guard majors.count == 1, let only = majors.first else { return nil }
        return only
    }
    var summary: String {
        if let meta { return "macOS \(meta.macOS) (\(meta.build)) · \(meta.sourceCommit.prefix(10))" }
        guard exists else { return "none" }
        let parts = versions.sorted { $0.value > $1.value }.map {
            (SystemVersion.parse($0.key)?.label ?? $0.key) + " ×\($0.value)"
        }
        return (parts.count == 1 ? "" : "mixed: ") + parts.joined(separator: ", ") + " (no meta.json)"
    }
}

/// What a run is compared with: the approved baselines, or another run such as a previous release's reference run.
enum ComparisonBase {
    case approved(numeric: NumericBaseline, visual: URL?, ref: String)
    case run(name: String, directory: URL, run: Run)

    func numericFile(_ id: String) -> (json: URL, text: URL)? {
        let pair: (URL, URL)
        switch self {
        case .approved(let numeric, _, _):
            pair = (
                numeric.directory.appendingPathComponent(id + ".json"),
                numeric.directory.appendingPathComponent(id + ".txt")
            )
        case .run(_, let directory, _):
            let folder = directory.appendingPathComponent(id)
            pair = (folder.appendingPathComponent("document.json"), folder.appendingPathComponent("document.txt"))
        }
        return fm.fileExists(atPath: pair.0.path) ? pair : nil
    }
    func visualFile(_ item: SnapshotCase, scale: Double?) -> URL? {
        let url: URL
        switch self {
        case .approved(_, let visual, _):
            guard let visual else { return nil }
            url = visual.appendingPathComponent(visualName(item, scale: scale))
        case .run(_, let directory, _):
            let folder = directory.appendingPathComponent(item.id)
            url = folder.appendingPathComponent(
                item.kind == .document ? "document.pdf" : visualName(item, scale: scale))
        }
        return fm.fileExists(atPath: url.path) ? url : nil
    }
}

struct CaseReport: Codable {
    let id: String
    let kind: Kind
    let tags: [String]
    var status: Status = .unbaselined
    var capture: CaptureObservation?
    var notes: [String] = []
    var regression: Comparison?
    var fidelity: Comparison?
    var previousFidelity: Magnitude?
    var trend: String?
    var referenceError: String?
    var visualSource: String?
}
struct Report: Codable {
    var cases: [CaseReport]
    var tolerances: Tolerance
    let counts: [String: Int]
    let runScale: Double
    let baselineScale: Double?
    var run: String?
    var runOS: String?
    var baselineOS: String?
    var visualOS: String?
    var store: String?
    var against: String?
    var banners: [String]?
    var baselineMissing: Bool?
    var osMismatch: Bool?
    /// Fingerprints of the approved baselines this report compared with; approval refuses when they changed since.
    var numericDigest: String?
    var visualDigest: String?

    init(cases: [CaseReport], tolerances: Tolerance, runScale: Double, baselineScale: Double?) {
        self.runScale = runScale
        self.baselineScale = baselineScale
        self.cases = cases
        self.tolerances = tolerances
        counts = Dictionary(grouping: cases, by: { $0.status.rawValue }).mapValues(\.count)
    }
    /// 4 for another macOS version, 3 for a missing or incomplete baseline, 1 for differences, 0 for none.
    var exitCode: Int32 {
        if osMismatch == true || cases.contains(where: { $0.status == .osMismatch }) { return 4 }
        if baselineScale == nil || baselineMissing == true || cases.contains(where: { $0.status == .missingVisual }) {
            return 3
        }
        return fails ? 1 : 0
    }
    var fails: Bool {
        cases.contains { [.changed, .unstable, .error, .unbaselined, .missingVisual, .osMismatch].contains($0.status) }
    }
}

func trend(_ old: Magnitude, _ new: Magnitude) -> String {
    func values(_ m: Magnitude) -> [Double] {
        [
            Double(abs(m.pageDelta)), m.maxShiftPt, m.maxBoxDeltaPt, m.changedAreaRatio, m.maxLuminance,
            Double(m.textEdits),
            Double(m.lineCountChangedPages), Double(m.repaginatedLines), m.dimensionsChanged ? 1 : 0,
        ]
    }
    let pairs = zip(values(old), values(new))
    let up = pairs.contains { $0 < $1 }
    let down = pairs.contains { $0 > $1 }
    return up && down ? "mixed" : up ? "worse" : down ? "better" : "unchanged"
}

private func comparison(
    item: RunCase, out: URL, oldFile: URL?, old: Document?, current: Document?,
    prefix: String, tolerance: Tolerance, texReference: Bool = false
) throws -> Comparison {
    let isUI = item.item.kind == .ui
    let pdf = try oldFile.flatMap { isUI ? nil : try PDFInput($0) }
    let layout = try old ?? pdf?.document()
    var result = Comparison()
    if let layout, let current { result = compareLayout(layout, current, texReference: texReference) }
    let imagesBefore = pdf?.pdf.pageCount ?? (oldFile == nil ? 0 : 1)
    let currentCount = current?.pageCount ?? 1
    if let pdf, imagesBefore != currentCount {
        // The visual ref can differ from the independently approved numeric baseline.
        result.metrics.dimensionsChanged = true
        if old == nil { result.metrics.pageDelta = currentCount - pdf.pdf.pageCount }
    }
    for i in 0..<max(layout?.pageCount ?? 0, imagesBefore, currentCount) {
        let page = try autoreleasepool {
            var page = PageComparison(number: i + 1)
            page.beforeLayout = layout.flatMap { $0.pages.indices.contains(i) ? $0.pages[i] : nil }
            page.currentLayout = current.flatMap { $0.pages.indices.contains(i) ? $0.pages[i] : nil }
            let name = isUI ? visualName(item.item, scale: item.scale) : pageFile(i)
            if i < currentCount { page.current = item.item.id + "/" + name }
            guard let oldFile, i < imagesBefore else { return page }
            let before = try pdf?.raster(i) ?? Imaging.load(oldFile)
            let baseline = prefix + "-" + pageFile(i)
            try Imaging.save(before, out.appendingPathComponent(baseline))
            page.before = item.item.id + "/" + baseline
            if i < currentCount {
                let after = try Imaging.load(out.appendingPathComponent(name))
                let (diff, overlay) = try diffPixels(before, after, tolerance)
                let overlayName = prefix + "-diff-" + pageFile(i)
                try Imaging.save(overlay, out.appendingPathComponent(overlayName))
                page.overlay = item.item.id + "/" + overlayName
                page.pixels = diff
                result.metrics.include(diff)
            }
            return page
        }
        result.pages.append(page)
    }
    return result
}

func makeReport(
    base: URL, dir: URL, run: Run, tolerance: Tolerance, against: ComparisonBase, store: URL? = nil
) throws -> Report {
    let runSystem = run.system
    let runMajor = runSystem?.major
    var banners: [String] = []
    var prefix = "baseline"
    var baselineScale: Double? = run.displayScale
    var baselineOS: String
    var visualOS: String?
    var baselineMissing = false
    var osMismatch = false
    var sources: [String: String] = [:]
    var visualCases: Set<String>?
    var otherCases: [String: RunCase] = [:]
    var againstName: String?
    switch against {
    case .approved(let numeric, let visual, let ref):
        baselineOS = numeric.summary
        if !numeric.exists {
            baselineScale = nil
            baselineMissing = true
            banners.append(
                "No numeric baseline in Snapshots/baseline/\(scaleFolder(run.displayScale)). Review this run, then approve every case with REBASELINE=1."
            )
        } else if numeric.major == nil || numeric.major != runMajor {
            osMismatch = true
            banners.append(
                "The numeric baseline is from \(numeric.summary); this run is \(runSystem?.label ?? "an unknown macOS"). The numbers are for reference only and approval is refused. After a macOS upgrade, re-baseline every case at once with REBASELINE=1."
            )
        }
        if let visual {
            sources = try visualSources(visual)
            let meta = try? read(BaselineMeta.self, visual.appendingPathComponent("meta.json"))
            visualOS = meta?.label ?? "no meta.json"
            visualCases = meta.map { Set($0.cases) }
            if let meta, let numericMeta = numeric.meta, !meta.matches(numericMeta) {
                banners.append(
                    "The numeric baseline (\(numericMeta.label)) and the visual baseline (\(meta.label)) come from different approvals."
                )
            }
        } else {
            baselineMissing = true
            visualOS = "missing"
            banners.append(
                "No visual baseline for macOS \(runMajor.map(String.init) ?? "?") at \(scaleFolder(run.displayScale)) in \(ref)\(store.map { " (store \($0.path))" } ?? ""). Pixel comparisons did not run. make snapshots-check fetches it; if it does not exist yet, review a full run and approve it with REBASELINE=1, then make snapshots-publish."
            )
        }
    case .run(let name, let directory, let other):
        guard other.system?.major == runMajor, runMajor != nil else {
            throw ExitError(
                4,
                "\(name) was taken on \(other.system?.label ?? other.macOS), this run on \(runSystem?.label ?? run.macOS). Compare runs from the same macOS version."
            )
        }
        guard other.displayScale == run.displayScale else {
            throw ExitError(
                2,
                "\(name) is at \(other.displayScale)×, this run at \(run.displayScale)×. Compare runs at the same scale."
            )
        }
        _ = directory
        prefix = "against"
        againstName = name
        baselineOS = other.system?.label ?? other.macOS
        otherCases = Dictionary(other.cases.map { ($0.item.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
    var cases: [CaseReport] = []
    for capture in run.cases {
        let item = capture.item
        let out = dir.appendingPathComponent(item.id)
        var row = CaseReport(id: item.id, kind: item.kind, tags: item.tags, capture: capture.capture)
        if let timeouts = capture.timeouts, timeouts > 0 {
            row.notes.append(
                "Timeouts: \(timeouts), retry succeeded: \(capture.retrySucceeded == true). See run.json and timeout-sample files in the case folder."
            )
        }
        do {
            if let error = capture.error { throw SnapshotError(error) }
            if let unavailable = capture.unavailable {
                row.status = .unavailable
                row.notes.append(unavailable)
                cases.append(row)
                continue
            }
            var unavailableBefore: String?
            var failedBefore: String?
            var unstableBefore = false
            if let againstName {
                if let entry = otherCases[item.id] {
                    unavailableBefore = entry.unavailable
                    failedBefore = entry.error
                    unstableBefore = entry.capture?.stable == false
                } else {
                    row.notes.append("Not in \(againstName)")
                }
            }
            let numeric = unavailableBefore == nil ? against.numericFile(item.id) : nil
            let old = try numeric.map { try read(Document.self, $0.json) }
            if let old, let numeric {
                let text = try Data(contentsOf: numeric.text)
                guard digest(text) == old.textSHA256, text == Data(old.text.utf8) else {
                    throw SnapshotError("Baseline .txt and .json differ")
                }
            }
            let current =
                item.kind == .document ? try read(Document.self, out.appendingPathComponent("document.json")) : nil
            let name = visualName(item, scale: capture.scale)
            let visual = unavailableBefore == nil ? against.visualFile(item, scale: capture.scale) : nil
            row.visualSource = sources[name]
            row.regression = try comparison(
                item: capture, out: out, oldFile: visual, old: old, current: current, prefix: prefix,
                tolerance: tolerance)
            row.status = row.regression?.metrics.classify(tolerance) ?? .unbaselined
            if item.tags.contains("theme"), let current, current.pageCount != 1 {
                row.notes.append("Expected a one-page theme specimen; captured \(current.pageCount) pages")
                row.status = .changed
            }
            if let unavailableBefore {
                row.notes.append("\(againstName ?? "Baseline"): \(unavailableBefore)")
                row.status = .unavailable
            } else if item.kind == .document && old == nil {
                row.notes.append(
                    visual == nil
                        ? "No numeric baseline"
                        : "No numeric baseline; layout and text are from the visual baseline PDF")
                row.status = .unbaselined
            } else if visual == nil {
                if case .approved(_, let folder, _) = against, folder != nil,
                    item.kind == .ui && visualCases?.contains(item.id) == false
                {
                    row.notes.append("A new case: the visual baseline has no image for it")
                    row.status = .unbaselined
                } else {
                    row.notes.append("No visual baseline image for this case (\(name))")
                    row.status = againstName == nil ? .missingVisual : .unbaselined
                }
            }
            if case .approved(let numericBaseline, _, _) = against, item.kind == .document, old != nil {
                let record = numericBaseline.environment[item.id]
                if record.flatMap({ SystemVersion.parse($0.macOS)?.major }) != runMajor {
                    row.notes.append(
                        "Numeric baseline taken on \(record.map { SystemVersion.parse($0.macOS)?.label ?? $0.macOS } ?? "an unrecorded macOS"); this run is \(runSystem?.label ?? run.macOS)"
                    )
                    row.status = .osMismatch
                }
            }
            if item.kind == .ui, let observation = capture.capture {
                row.notes.append(
                    "Capture: \(observation.attempts) attempts, key window: \(observation.isKeyWindow), active app: \(observation.appActive)"
                )
                if !observation.stable { row.status = .unstable }
            }
            // A broken capture on the other side is not a missing feature: it fails like one on this side.
            if unstableBefore {
                row.notes.append("\(againstName ?? "Baseline"): unstable capture")
                row.status = .unstable
            }
            if let failedBefore {
                row.notes.append("\(againstName ?? "Baseline"): \(failedBefore)")
                row.status = .error
            }
            if let ref = item.reference {
                let url = base.appendingPathComponent("reference/latex/" + ref + ".pdf")
                if fm.fileExists(atPath: url.path) {
                    do {
                        let doc = try PDFInput(url).document()
                        row.fidelity = try comparison(
                            item: capture, out: out, oldFile: url, old: doc, current: current,
                            prefix: "reference", tolerance: tolerance, texReference: true)
                        row.previousFidelity = old.flatMap { comparableFidelity(of: $0, against: doc) }
                        if let previous = row.previousFidelity, let latest = row.fidelity?.metrics {
                            row.trend = trend(previous, latest)
                        }
                    } catch { row.referenceError = String(describing: error) }
                } else {
                    row.notes.append("No real-TeX reference")
                }
            }
        } catch {
            row.status = .error
            row.notes.append(String(describing: error))
        }
        cases.append(row)
    }
    func magnitude(_ row: CaseReport) -> [Double] {
        let m = row.regression?.metrics ?? Magnitude()
        let rank: Double =
            switch row.status {
            case .error, .unstable: 3
            case .changed, .missingVisual, .osMismatch: 2
            case .unbaselined: 1
            default: 0
            }
        return [
            rank, Double(abs(m.pageDelta)), Double(m.textEdits), max(m.maxShiftPt, m.maxBoxDeltaPt),
            m.changedAreaRatio, m.maxLuminance,
        ]
    }
    cases.sort {
        let a = magnitude($0)
        let b = magnitude($1)
        return a == b ? $0.id < $1.id : b.lexicographicallyPrecedes(a)
    }
    let missing = cases.filter { $0.status == .missingVisual }.count
    if missing > 0 && !baselineMissing {
        banners.append("\(missing) cases have no visual baseline image. They count as a missing baseline (exit 3).")
    }
    let unavailable = cases.filter { $0.status == .unavailable }.count
    if unavailable > 0 {
        banners.append(
            "\(unavailable) cases are unavailable: the version \(againstName.map { "in \($0)" } ?? "captured") lacks the feature."
        )
    }
    var report = Report(
        cases: cases, tolerances: tolerance, runScale: run.displayScale, baselineScale: baselineScale)
    report.runOS = runSystem?.label ?? run.macOS
    report.baselineOS = baselineOS
    report.visualOS = visualOS
    report.store = store?.path
    report.against = againstName
    report.banners = banners
    report.baselineMissing = baselineMissing
    report.osMismatch = osMismatch
    if case .approved(let numeric, let visual, _) = against {
        report.numericDigest = try directoryDigest(numeric.directory)
        report.visualDigest = try visual.flatMap { try directoryDigest($0) }
    }
    return report
}

func visualSources(_ directory: URL) throws -> [String: String] {
    let file = directory.appendingPathComponent("sources.json")
    return fm.fileExists(atPath: file.path) ? try read([String: String].self, file) : [:]
}
func summary(_ report: Report) {
    print("Run: \(report.run ?? "?") · \(report.runOS ?? "unknown macOS") · \(report.runScale)×")
    if let against = report.against {
        print("Against: \(against) · \(report.baselineOS ?? "unknown macOS")")
    } else {
        print(
            "Baseline: numeric \(report.baselineOS ?? "unknown") · visual \(report.visualOS ?? "unknown")"
                + (report.baselineScale.map { " · \($0)×" } ?? ""))
    }
    if let store = report.store { print("Store: \(store)") }
    for banner in report.banners ?? [] { print("! " + banner) }
    let noBaseline = report.baselineScale == nil
    print("status        Δpages   max pt    area %   text ±   case / TeX fidelity")
    for row in report.cases {
        if noBaseline && row.status == .unbaselined && row.fidelity == nil && row.referenceError == nil { continue }
        let m = noBaseline ? nil : row.regression?.metrics
        let values =
            m.map {
                String(
                    format: "%+6d  %7.1f  %8.3f  %7d", $0.pageDelta, $0.maxShiftPt, $0.changedAreaRatio * 100,
                    $0.textEdits)
            } ?? "     —        —         —        —"
        let fidelity =
            row.fidelity.map {
                String(
                    format: " · TeX Δp %+d, %.1f pt, %.3f%% · %@", $0.metrics.pageDelta, $0.metrics.maxShiftPt,
                    $0.metrics.changedAreaRatio * 100, row.trend ?? "first comparison")
            } ?? ""
        let status = noBaseline && row.status == .unbaselined ? "TeX" : row.status.rawValue
        print("\(status.padding(toLength:12,withPad:" ",startingAt:0)) \(values)   \(row.id)\(fidelity)")
    }
    print(report.counts.keys.sorted().map { "\($0) \(report.counts[$0,default:0])" }.joined(separator: " · "))
}
