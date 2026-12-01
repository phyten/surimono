import Foundation

/// Thresholds of the comparison; written into report.json so a report says what it measured with.
struct Thresholds: Codable, Equatable {
    /// Pages are drawn at this resolution for the pixel comparison and the thumbnails.
    var dpi = 40.0
    /// A channel difference up to this is noise.
    var channel = 24
    /// A page whose differing-pixel ratio exceeds this has changed.
    var pageRatio = 0.0005
    /// The same for the window image (compared at most 800 pixels wide).
    var windowRatio = 0.002
}

enum Verdict: String, Codable, CaseIterable, Comparable {
    /// Worked before; now times out, crashes or fails.
    case regressed
    /// Failed before and still fails.
    case failing
    /// Succeeded only on the retry, or crashed and then succeeded.
    case flaky
    /// Failed before; works now.
    case fixed
    /// Works on both sides, and pages, text, images or the window differ.
    case changed
    /// Works now, but the other run has no result for this document: nothing was compared.
    case noReference
    case unchanged

    private var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    static func < (a: Verdict, b: Verdict) -> Bool { a.order < b.order }
    /// Verdicts that make the comparison exit with 1: everything but a compared document without differences.
    var counts: Bool { self != .unchanged }
}

struct PageChange: Codable, Equatable {
    /// 1-based; nil on the side that has no such page.
    var before: Int?
    var after: Int?
    var ratio: Double?
    var sizeChanged: Bool
    /// Thumbnails relative to the report folder.
    var beforeImage: String? = nil
    var afterImage: String? = nil
    var diffImage: String? = nil
}

struct TextChange: Codable, Equatable {
    var inserted: Int
    var removed: Int
    /// True when only line breaks or spacing moved: the text without white space is the same.
    var layoutOnly: Bool
    var insertedSample: [String]
    var removedSample: [String]
}

struct StepPair: Codable, Equatable {
    var before: Status?
    var after: Status
}

struct DocumentComparison: Codable {
    var id: String
    var path: String
    var verdict: Verdict
    var window: StepPair
    var reading: StepPair
    var pagesBefore: Int?
    var pagesAfter: Int?
    var imagesBefore: Int?
    var imagesAfter: Int?
    var changedPages: [PageChange] = []
    var text: TextChange?
    var windowRatio: Double?
    var windowChanged = false
    var windowImages: [String] = []
    var crashes: [String] = []
    var flaky: [String] = []
    var notes: [String] = []
    /// Outputs a run records as written that are missing or unreadable; any of these is a tool error.
    var artifactErrors: [String] = []
    var secondsBefore: Double?
    var secondsAfter: Double
}

/// Compares the text of two documents line by line (pages joined).
func compareText(_ before: [String], _ after: [String], sample: Int = 12) -> TextChange? {
    let a = before.flatMap { normalizedLines($0) }
    let b = after.flatMap { normalizedLines($0) }
    guard a != b else { return nil }
    let difference = b.difference(from: a)
    var inserted: [String] = []
    var removed: [String] = []
    for change in difference {
        switch change {
        case .insert(_, let line, _): inserted.append(line)
        case .remove(_, let line, _): removed.append(line)
        }
    }
    let squeeze = { (lines: [String]) in lines.joined().filter { !$0.isWhitespace } }
    return TextChange(
        inserted: inserted.count, removed: removed.count, layoutOnly: squeeze(a) == squeeze(b),
        insertedSample: Array(inserted.prefix(sample)), removedSample: Array(removed.prefix(sample)))
}

/// The verdict from the statuses and the measured differences.
func verdict(
    before: DocumentResult?, after: DocumentResult, pagesDiffer: Bool, textDiffers: Bool, imagesDiffer: Bool,
    windowDiffers: Bool
) -> Verdict {
    // The current run's own failures come first: they count whether or not there is anything to compare with.
    let isOK = after.window.status == .ok && after.reading.status == .ok
    let wasOK = before.map { $0.window.status == .ok && $0.reading.status == .ok }
    if !isOK { return wasOK == true ? .regressed : .failing }
    if after.window.flaky || after.reading.flaky { return .flaky }
    guard wasOK != nil else { return .noReference }
    if wasOK == false { return .fixed }
    return pagesDiffer || textDiffers || imagesDiffer || windowDiffers ? .changed : .unchanged
}

/// 0 every document compared without difference; 1 differences, failures of the current run (even unchanged
/// ones) or documents without a counterpart; 2 an output recorded as written is missing or unreadable; 3 nothing
/// was compared at all.
func exitCode(_ comparisons: [DocumentComparison]) -> Int32 {
    if comparisons.contains(where: { !$0.artifactErrors.isEmpty }) { return 2 }
    if comparisons.isEmpty || comparisons.allSatisfy({ $0.verdict == .noReference }) { return 3 }
    return comparisons.contains { $0.verdict.counts } ? 1 : 0
}

/// Changed documents first: the most serious verdict, then the most changed pages, then the path.
func ordered(_ comparisons: [DocumentComparison]) -> [DocumentComparison] {
    comparisons.sorted {
        if $0.verdict != $1.verdict { return $0.verdict < $1.verdict }
        let a = $0.changedPages.count + ($0.text?.inserted ?? 0) + ($0.text?.removed ?? 0)
        let b = $1.changedPages.count + ($1.text?.inserted ?? 0) + ($1.text?.removed ?? 0)
        if a != b { return a > b }
        return $0.path < $1.path
    }
}

/// Compares one document of two runs, reading the PDFs and images from the run folders and writing thumbnails of
/// changed pages into `images` (relative names are recorded against `reportFolder`).
func compareDocument(
    before: DocumentResult?, beforeFolder: URL?, after: DocumentResult, afterFolder: URL, reportFolder: URL,
    thresholds: Thresholds, maxThumbnails: Int = 8
) -> DocumentComparison {
    var result = DocumentComparison(
        id: after.id, path: after.path, verdict: .unchanged,
        window: StepPair(before: before?.window.status, after: after.window.status),
        reading: StepPair(before: before?.reading.status, after: after.reading.status),
        pagesBefore: before?.facts?.pageCount, pagesAfter: after.facts?.pageCount,
        imagesBefore: before?.facts?.images, imagesAfter: after.facts?.images,
        secondsBefore: before.map { $0.window.seconds + $0.reading.seconds },
        secondsAfter: after.window.seconds + after.reading.seconds)
    result.crashes = (after.window.crashes + after.reading.crashes).map(\.file)
    for (name, step) in [("window", after.window), ("reading PDF", after.reading)] where step.flaky {
        result.flaky.append(name + ": " + step.attempts.map(\.status.rawValue).joined(separator: " → "))
    }
    for (name, step) in [("window", after.window), ("reading PDF", after.reading)] {
        if let detail = step.attempts.last?.detail, step.status != .ok { result.notes.append(name + ": " + detail) }
    }
    let images = reportFolder.appendingPathComponent("images/" + after.key, isDirectory: true)
    let relative = "images/" + after.key + "/"
    var pagesDiffer = false
    var textDiffers = false
    var windowDiffers = false

    for (side, record, folder) in [("before", before, beforeFolder), ("after", Optional(after), Optional(afterFolder))]
    {
        guard let record, let folder else { continue }
        for (step, file) in [(record.window, "window.png"), (record.reading, "reading.pdf")] where step.status == .ok {
            if let problem = outputProblem(folder.appendingPathComponent(file)) {
                result.artifactErrors.append("\(side): \(problem)")
            }
        }
    }
    if let mine = after.sourceSHA256, let theirs = before?.sourceSHA256, mine != theirs {
        result.notes.append("the main file changed between the runs: the input differs, not only the app")
    }
    let afterPDF = try? ReadingPDF(afterFolder.appendingPathComponent("reading.pdf"))
    let beforePDF = beforeFolder.flatMap { try? ReadingPDF($0.appendingPathComponent("reading.pdf")) }
    if let afterPDF, let beforePDF {
        let count = max(afterPDF.pageCount, beforePDF.pageCount)
        pagesDiffer = afterPDF.pageCount != beforePDF.pageCount
        for i in 0..<count {
            var change = PageChange(
                before: i < beforePDF.pageCount ? i + 1 : nil, after: i < afterPDF.pageCount ? i + 1 : nil,
                ratio: nil, sizeChanged: false)
            let a = i < beforePDF.pageCount ? try? beforePDF.raster(i, dpi: thresholds.dpi) : nil
            let b = i < afterPDF.pageCount ? try? afterPDF.raster(i, dpi: thresholds.dpi) : nil
            var overlay: Raster?
            if let a, let b, let pair = try? diffPixels(a, b, channel: thresholds.channel) {
                let (diff, picture) = pair
                change.ratio = diff.ratio
                change.sizeChanged = diff.sizeChanged
                guard diff.sizeChanged || diff.ratio > thresholds.pageRatio else { continue }
                overlay = picture
            }
            pagesDiffer = true
            if result.changedPages.count < maxThumbnails {
                let stem = String(format: "p%04d", i + 1)
                if let a, (try? Imaging.save(a, images.appendingPathComponent(stem + "-before.png"))) != nil {
                    change.beforeImage = relative + stem + "-before.png"
                }
                if let b, (try? Imaging.save(b, images.appendingPathComponent(stem + "-after.png"))) != nil {
                    change.afterImage = relative + stem + "-after.png"
                }
                if let overlay, (try? Imaging.save(overlay, images.appendingPathComponent(stem + "-diff.png"))) != nil {
                    change.diffImage = relative + stem + "-diff.png"
                }
            }
            result.changedPages.append(change)
        }
        result.text = compareText(beforePDF.pageTexts(), afterPDF.pageTexts())
        textDiffers = result.text != nil
    } else if let only = afterPDF ?? beforePDF {
        // One side has no PDF: show its first pages so the failure is visible next to what used to be there.
        for i in 0..<min(only.pageCount, 4) {
            let stem = String(format: "p%04d", i + 1)
            let side = afterPDF != nil ? "after" : "before"
            guard let picture = try? only.raster(i, dpi: thresholds.dpi),
                (try? Imaging.save(picture, images.appendingPathComponent(stem + "-" + side + ".png"))) != nil
            else { continue }
            let name = relative + stem + "-" + side + ".png"
            result.changedPages.append(
                PageChange(
                    before: side == "before" ? i + 1 : nil, after: side == "after" ? i + 1 : nil, ratio: nil,
                    sizeChanged: false, beforeImage: side == "before" ? name : nil,
                    afterImage: side == "after" ? name : nil))
        }
    }

    let afterWindow = afterFolder.appendingPathComponent("window.png")
    let beforeWindow = beforeFolder?.appendingPathComponent("window.png")
    if let beforeWindow, let a = try? Imaging.load(beforeWindow, maxWidth: 800),
        let b = try? Imaging.load(afterWindow, maxWidth: 800)
    {
        if let pair = try? diffPixels(a, b, channel: thresholds.channel) {
            let (diff, overlay) = pair
            result.windowRatio = diff.ratio
            windowDiffers = diff.sizeChanged || diff.ratio > thresholds.windowRatio
            result.windowChanged = windowDiffers
            if windowDiffers {
                for (name, picture) in [
                    ("window-before.png", a), ("window-after.png", b), ("window-diff.png", overlay),
                ]
                where (try? Imaging.save(picture, images.appendingPathComponent(name))) != nil {
                    result.windowImages.append(relative + name)
                }
            }
        }
    }
    let imagesDiffer = before?.facts?.images != nil && before?.facts?.images != after.facts?.images
    result.verdict = verdict(
        before: before, after: after, pagesDiffer: pagesDiffer, textDiffers: textDiffers, imagesDiffer: imagesDiffer,
        windowDiffers: windowDiffers)
    if (result.verdict == .unchanged || result.verdict == .noReference) && result.artifactErrors.isEmpty {
        // Thumbnails are only kept for documents the report lists as changed.
        try? fm.removeItem(at: images)
        result.changedPages = []
        result.windowImages = []
    }
    return result
}
