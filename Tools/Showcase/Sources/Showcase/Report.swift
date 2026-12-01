import Foundation

struct RunSummary: Codable {
    var run: String
    var purpose: RunRecord.Purpose
    var ref: String?
    var commit: String
    var dirty: Bool
    var appVersion: String
    var macOS: String
    var documents: Int

    init(_ record: RunRecord) {
        run = record.run
        purpose = record.purpose
        ref = record.ref
        commit = record.commit
        dirty = record.dirty
        appVersion = record.appVersion
        macOS = record.macOS
        documents = record.documents.count
    }
}

struct Report: Codable {
    var set: SetName
    var current: RunSummary
    var against: RunSummary?
    var thresholds: Thresholds
    var counts: [String: Int]
    /// Documents of the current run that crashed or timed out on any attempt, whatever the verdict.
    var crashes: [String]
    var timeouts: [String]
    /// Conditions that differ between the two runs (macOS, display scale, appearance, input files).
    var warnings: [String]
    /// Documents whose recorded outputs are missing or unreadable (exit code 2).
    var artifactErrors: [String]
    var exitCode: Int32
    var documents: [DocumentComparison]
}

func makeReport(
    set: SetName, current: RunRecord, against: RunRecord?, thresholds: Thresholds,
    comparisons: [DocumentComparison]
) -> Report {
    let sorted = ordered(comparisons)
    var counts: [String: Int] = [:]
    for item in sorted { counts[item.verdict.rawValue, default: 0] += 1 }
    func any(_ status: Status) -> [String] {
        current.documents.filter { doc in
            (doc.window.attempts + doc.reading.attempts).contains { $0.status == status }
        }.map(\.id)
    }
    let crashes = any(.crash)
    let timeouts = any(.timeout)
    return Report(
        set: set, current: RunSummary(current), against: against.map(RunSummary.init), thresholds: thresholds,
        counts: counts, crashes: crashes, timeouts: timeouts,
        warnings: against.map { conditionWarnings(current, $0) } ?? [],
        artifactErrors: sorted.filter { !$0.artifactErrors.isEmpty }.map(\.id), exitCode: exitCode(sorted),
        documents: sorted)
}

/// One line per document that needs attention, for the terminal.
func summaryLines(_ report: Report) -> [String] {
    var lines = [
        "Set \(report.set.rawValue): \(report.current.run) against \(report.against?.run ?? "(nothing)")",
        Verdict.allCases.compactMap { v in report.counts[v.rawValue].map { "\(v.rawValue) \($0)" } }
            .joined(separator: ", "),
    ]
    if !report.crashes.isEmpty { lines.append("CRASHED: " + report.crashes.joined(separator: " ")) }
    if !report.timeouts.isEmpty { lines.append("TIMED OUT: " + report.timeouts.joined(separator: " ")) }
    if !report.artifactErrors.isEmpty {
        lines.append("MISSING OR UNREADABLE OUTPUTS: " + report.artifactErrors.joined(separator: " "))
    }
    for warning in report.warnings { lines.append("warning: " + warning) }
    // After an ONLY= run the automatic counterpart may cover only a part: count those documents, do not list them.
    let unmatched = report.documents.filter { $0.verdict == .noReference }.count
    if unmatched > 0 {
        lines.append("  \(unmatched) documents have no result in the other run (pass AGAINST=<run> to choose one)")
    }
    for doc in report.documents where doc.verdict.counts && doc.verdict != .noReference {
        var parts = [doc.verdict.rawValue, doc.id, doc.path]
        if doc.window.after != .ok || doc.reading.after != .ok {
            parts.append("window \(doc.window.before?.rawValue ?? "-")→\(doc.window.after.rawValue)")
            parts.append("pdf \(doc.reading.before?.rawValue ?? "-")→\(doc.reading.after.rawValue)")
        }
        if doc.pagesBefore != doc.pagesAfter {
            parts.append("pages \(doc.pagesBefore.map(String.init) ?? "-")→\(doc.pagesAfter.map(String.init) ?? "-")")
        } else if !doc.changedPages.isEmpty {
            parts.append("\(doc.changedPages.count) pages differ")
        }
        if let text = doc.text {
            parts.append("text +\(text.inserted) -\(text.removed)\(text.layoutOnly ? " (line breaks only)" : "")")
        }
        if doc.imagesBefore != doc.imagesAfter {
            parts.append(
                "images \(doc.imagesBefore.map(String.init) ?? "-")→\(doc.imagesAfter.map(String.init) ?? "-")")
        }
        if doc.windowChanged { parts.append("window image differs") }
        lines.append("  " + parts.joined(separator: "  "))
    }
    return lines
}

private func esc(_ s: String) -> String {
    s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
}

private let verdictLabel: [Verdict: String] = [
    .regressed: "悪化（新たに失敗）", .failing: "失敗が続いている", .flaky: "再試行で成功・クラッシュ後に成功", .fixed: "直った",
    .changed: "変化あり", .noReference: "比べる相手なし", .unchanged: "変化なし",
]

func reportHTML(_ report: Report, sourceRoot: String) -> String {
    func runLine(_ r: RunSummary) -> String {
        let ref = r.ref.map { " ref \(esc($0))" } ?? ""
        return
            "<code>\(esc(r.run))</code> (\(r.purpose.rawValue)\(ref), \(esc(String(r.commit.prefix(10))))\(r.dirty ? "+dirty" : ""), \(esc(r.appVersion)), \(esc(r.macOS)), \(r.documents) 件)"
    }
    var html = """
        <!doctype html><html lang="ja"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>Showcase \(report.set.rawValue)</title>
        <style>
        :root { --bg:#fff; --fg:#1d1d1f; --muted:#6e6e73; --line:#d2d2d7; --bad:#c62828; --warn:#a15c00; --ok:#2e7d32; --card:#f5f5f7; }
        @media (prefers-color-scheme: dark) { :root { --bg:#1c1c1e; --fg:#f2f2f7; --muted:#a1a1a6; --line:#3a3a3c; --bad:#ff6b6b; --warn:#ffb74d; --ok:#81c784; --card:#2c2c2e; } }
        body { background:var(--bg); color:var(--fg); font:14px/1.5 -apple-system, "Hiragino Sans", sans-serif; margin:16px; overflow-wrap:anywhere; }
        h1 { font-size:20px; } h2 { font-size:16px; margin-top:28px; border-bottom:1px solid var(--line); }
        .alert { border:2px solid var(--bad); color:var(--bad); padding:8px 12px; border-radius:6px; margin:8px 0; }
        .warn { border:1px solid var(--warn); color:var(--warn); padding:6px 12px; border-radius:6px; margin:8px 0; }
        .doc { background:var(--card); border-radius:8px; padding:10px 12px; margin:12px 0; }
        .doc h3 { margin:0 0 4px; font-size:15px; } .muted { color:var(--muted); }
        .regressed h3, .failing h3 { color:var(--bad); } .flaky h3 { color:var(--warn); } .fixed h3 { color:var(--ok); }
        .pages { display:flex; flex-wrap:wrap; gap:12px; margin-top:8px; }
        .pair { display:flex; gap:4px; align-items:flex-start; } .pair figure { margin:0; text-align:center; }
        .pair img { max-width:260px; border:1px solid var(--line); background:#fff; }
        figcaption { font-size:11px; color:var(--muted); }
        pre { white-space:pre-wrap; font-size:12px; margin:4px 0; } .ins { color:var(--ok); } .del { color:var(--bad); }
        table { border-collapse:collapse; } td, th { border-bottom:1px solid var(--line); padding:2px 8px; text-align:left; }
        </style></head><body>
        <h1>Showcase \(report.set.rawValue) の比較</h1>
        <p>今回: \(runLine(report.current))<br>相手: \(report.against.map(runLine) ?? "なし")<br>
        <span class="muted">原稿: \(esc(sourceRoot))。頁は \(report.thresholds.dpi) dpi で比べ、チャンネル差 \(report.thresholds.channel) を超える画素が頁の \(report.thresholds.pageRatio * 100)% を超えたら変化（窓は \(report.thresholds.windowRatio * 100)%）。</span></p>
        """
    if !report.crashes.isEmpty {
        html +=
            "<div class=\"alert\"><b>クラッシュ \(report.crashes.count) 件:</b> \(report.crashes.map(esc).joined(separator: " "))</div>"
    }
    if !report.timeouts.isEmpty {
        html +=
            "<div class=\"alert\"><b>タイムアウト \(report.timeouts.count) 件:</b> \(report.timeouts.map(esc).joined(separator: " "))</div>"
    }
    if !report.artifactErrors.isEmpty {
        html +=
            "<div class=\"alert\"><b>記録と合わない出力（ツールの誤り）:</b> \(report.artifactErrors.map(esc).joined(separator: " "))</div>"
    }
    for warning in report.warnings { html += "<div class=\"warn\">条件の違い: \(esc(warning))</div>" }
    html += "<table><tr><th>判定</th><th>件数</th></tr>"
    for v in Verdict.allCases {
        if let n = report.counts[v.rawValue] {
            html += "<tr><td>\(verdictLabel[v] ?? v.rawValue)</td><td>\(n)</td></tr>"
        }
    }
    html += "</table>"
    var section: Verdict?
    for doc in report.documents {
        if doc.verdict != section {
            section = doc.verdict
            html += "<h2>\(verdictLabel[doc.verdict] ?? doc.verdict.rawValue)</h2>"
        }
        if (doc.verdict == .unchanged || doc.verdict == .noReference) && doc.artifactErrors.isEmpty {
            html +=
                "<div><code>\(esc(doc.id))</code> \(esc(doc.path)) <span class=\"muted\">\(doc.pagesAfter.map { "\($0) 頁" } ?? "")</span></div>"
            continue
        }
        html +=
            "<div class=\"doc \(doc.verdict.rawValue)\"><h3>\(esc(doc.id)) <span class=\"muted\">\(esc(doc.path))</span></h3>"
        func pair(_ p: StepPair) -> String { "\(p.before?.rawValue ?? "-") → \(p.after.rawValue)" }
        var facts = ["窓 \(pair(doc.window))", "読書用 PDF \(pair(doc.reading))"]
        facts.append("頁 \(doc.pagesBefore.map(String.init) ?? "-") → \(doc.pagesAfter.map(String.init) ?? "-")")
        facts.append("画像 \(doc.imagesBefore.map(String.init) ?? "-") → \(doc.imagesAfter.map(String.init) ?? "-")")
        facts.append(
            String(
                format: "時間 %@ → %.1f 秒", doc.secondsBefore.map { String(format: "%.1f", $0) } ?? "-", doc.secondsAfter)
        )
        html += "<div>\(facts.map(esc).joined(separator: "　"))</div>"
        for problem in doc.artifactErrors { html += "<div class=\"alert\">\(esc(problem))</div>" }
        for note in doc.notes + doc.flaky { html += "<div class=\"muted\">\(esc(note))</div>" }
        if !doc.crashes.isEmpty {
            html +=
                "<div class=\"alert\">クラッシュレポート: \(doc.crashes.map(esc).joined(separator: " "))（run の docs/\(esc(safeName(doc.id)))/ にある）</div>"
        }
        if let text = doc.text {
            html += "<div>本文: +\(text.inserted) 行 / −\(text.removed) 行\(text.layoutOnly ? "（改行・空白の位置だけ）" : "")</div>"
            if !text.removedSample.isEmpty {
                html += "<pre class=\"del\">\(text.removedSample.map { "− " + esc($0) }.joined(separator: "\n"))</pre>"
            }
            if !text.insertedSample.isEmpty {
                html += "<pre class=\"ins\">\(text.insertedSample.map { "+ " + esc($0) }.joined(separator: "\n"))</pre>"
            }
        }
        if !doc.windowImages.isEmpty {
            html += "<div>窓の画像 \(String(format: "%.2f", (doc.windowRatio ?? 0) * 100))%</div><div class=\"pair\">"
            for (src, label) in zip(doc.windowImages, ["前", "後", "差"]) {
                html += "<figure><img loading=\"lazy\" src=\"\(esc(src))\"><figcaption>\(label)</figcaption></figure>"
            }
            html += "</div>"
        }
        if !doc.changedPages.isEmpty {
            let shown = doc.changedPages.filter { $0.beforeImage != nil || $0.afterImage != nil }
            html += "<div>変化した頁 \(doc.changedPages.count)（画像は先頭 \(shown.count) 頁）</div><div class=\"pages\">"
            for page in shown {
                let label =
                    "頁 \(page.before.map(String.init) ?? "-") / \(page.after.map(String.init) ?? "-")"
                    + (page.ratio.map { String(format: " %.2f%%", $0 * 100) } ?? "")
                html += "<div><div class=\"muted\">\(label)</div><div class=\"pair\">"
                for (src, cap) in [(page.beforeImage, "前"), (page.afterImage, "後"), (page.diffImage, "差")] {
                    if let src {
                        html +=
                            "<figure><img loading=\"lazy\" src=\"\(esc(src))\"><figcaption>\(cap)</figcaption></figure>"
                    }
                }
                html += "</div></div>"
            }
            html += "</div>"
        }
        html += "</div>"
    }
    return html + "</body></html>\n"
}
