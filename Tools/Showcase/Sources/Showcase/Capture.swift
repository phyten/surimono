import Darwin
import Foundation

let debugBundle = "app.surimono.Surimono.debug"

/// Set by SIGINT, SIGTERM or SIGHUP; the capture stops after the current launch and keeps what it has.
final class Interrupt: @unchecked Sendable {
    // The signal handlers and the capture loop share only this locked flag.
    private let lock = NSLock()
    private var stopped = false
    private var sources: [DispatchSourceSignal] = []
    var cancelled: Bool { lock.withLock { stopped } }
    init() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .global())
            source.setEventHandler { [weak self] in self?.stop() }
            sources.append(source)
            source.resume()
        }
    }
    private func stop() { lock.withLock { stopped = true } }
}

/// A crash report header and body as macOS writes them (`.ips`: one JSON line, then a JSON document).
struct CrashReportInfo: Equatable {
    var bundleID: String?
    var pid: Int?
    var exception: String?

    static func parse(_ text: String) -> CrashReportInfo? {
        let parts = text.split(separator: "\n", maxSplits: 1)
        guard parts.count == 2,
            let head = try? JSONSerialization.jsonObject(with: Data(parts[0].utf8)) as? [String: Any],
            let body = try? JSONSerialization.jsonObject(with: Data(parts[1].utf8)) as? [String: Any]
        else { return nil }
        let exception = body["exception"] as? [String: Any]
        let kind = [exception?["type"] as? String, exception?["signal"] as? String].compactMap { $0 }
        return CrashReportInfo(
            bundleID: head["bundleID"] as? String, pid: body["pid"] as? Int,
            exception: kind.isEmpty ? nil : kind.joined(separator: " "))
    }
}

/// Processes whose command line carries `token`.
func processes(withToken token: String) -> [Int32] {
    guard let list = try? shell("/bin/ps", ["-axww", "-o", "pid=,command="]) else { return [] }
    return list.split(separator: "\n").compactMap { row in
        guard (row + " ").contains(" -SurimonoRunToken \(token) "),
            let field = row.split(whereSeparator: \.isWhitespace).first
        else { return nil }
        return Int32(field)
    }
}

/// Processes running the executable of `app`, whoever started them.
func processes(of app: URL) -> [Int32] {
    let executable = app.appendingPathComponent("Contents/MacOS/Surimono").resolvingSymlinksInPath().path
    guard let list = try? shell("/bin/ps", ["-axww", "-o", "pid=,command="]) else { return [] }
    return list.split(separator: "\n").compactMap { row in
        let fields = row.split(whereSeparator: \.isWhitespace)
        guard fields.count >= 2, String(fields[1]) == executable || (row + " ").contains(" " + executable + " ")
        else { return nil }
        return Int32(fields[0])
    }
}

struct Capturer {
    let app: URL
    let corpus: Corpus
    let runFolder: URL
    let interrupt: Interrupt
    let reports = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Logs/DiagnosticReports")

    /// Captures each document: the window image (120 s), then the reading PDF (180 s), each retried once after
    /// any failure. `saved` is called after every document so an interrupted run keeps its results.
    func capture(_ documents: [ShowcaseDocument], saved: ([DocumentResult]) throws -> Void) throws {
        var results: [DocumentResult] = []
        for (n, doc) in documents.enumerated() {
            if interrupt.cancelled { break }
            waitForQuietHost()
            let folder = runFolder.appendingPathComponent("docs/" + doc.key, isDirectory: true)
            try? fm.removeItem(at: folder)
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let input = corpus.source.appendingPathComponent(doc.path)
            var result: DocumentResult
            if !fm.fileExists(atPath: input.path) {
                let missing = Step(status: .missing, attempts: [Attempt(status: .missing, seconds: 0)])
                result = DocumentResult(id: doc.id, path: doc.path, window: missing, reading: missing)
            } else {
                let window = step(
                    "window", input: input, output: folder.appendingPathComponent("window.png"), folder: folder,
                    limit: 120, args: ["-AppleReduceDesktopTinting", "YES", "-SurimonoIncreaseContrast", "NO"]
                ) {
                    ["-SurimonoSnapshotPath", $0.path]
                }
                let pdf = folder.appendingPathComponent("reading.pdf")
                let reading = step("reading", input: input, output: pdf, folder: folder, limit: 180, args: []) {
                    ["-SurimonoExport", "reading", "-SurimonoExportPath", $0.path]
                }
                result = DocumentResult(id: doc.id, path: doc.path, window: window, reading: reading)
                if reading.status == .ok || fm.fileExists(atPath: pdf.path), let opened = try? ReadingPDF(pdf) {
                    result.facts = try? opened.facts()
                    try? write(
                        Data(opened.pageTexts().joined(separator: "\n\u{0C}\n").utf8),
                        folder.appendingPathComponent("reading.txt"))
                }
            }
            // A launch stopped by the interrupt says nothing about the document.
            if interrupt.cancelled { break }
            results.append(result)
            let line = [
                String(format: "%3d/%d", n + 1, documents.count), doc.id, "window", result.window.status.rawValue,
                String(format: "%.1fs", result.window.seconds), "pdf", result.reading.status.rawValue,
                String(format: "%.1fs", result.reading.seconds),
                result.facts.map { "\($0.pageCount)p" } ?? "-",
                (result.window.flaky || result.reading.flaky) ? "flaky" : "",
                (result.window.crashes + result.reading.crashes).isEmpty ? "" : "CRASH REPORT",
            ].filter { !$0.isEmpty }.joined(separator: "  ")
            print(line)
            appendLog(line)
            try saved(results)
        }
    }

    private func appendLog(_ line: String) {
        let log = runFolder.appendingPathComponent("log.txt")
        let data = Data((line + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: log) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: log)
        }
    }

    private func step(
        _ name: String, input: URL, output: URL, folder: URL, limit: Int, args: [String],
        outputArgs: (URL) -> [String]
    ) -> Step {
        var attempts: [Attempt] = []
        for index in 1...2 {
            if interrupt.cancelled && index > 1 { break }
            try? fm.removeItem(at: output)
            let attempt = launch(
                name: name, attempt: index, input: input, output: output, folder: folder, limit: limit,
                args: args + outputArgs(output))
            attempts.append(attempt)
            if attempt.status == .ok { break }
        }
        return Step(status: attempts.last?.status ?? .failed, attempts: attempts)
    }

    /// One launch in a private home. Only processes carrying this launch's token are ever signalled.
    private func launch(
        name: String, attempt: Int, input: URL, output: URL, folder: URL, limit: Int, args: [String]
    ) -> Attempt {
        let token = UUID().uuidString
        let home = fm.temporaryDirectory.appendingPathComponent("surimono-showcase-" + token, isDirectory: true)
        defer { try? fm.removeItem(at: home) }
        try? fm.createDirectory(at: home, withIntermediateDirectories: true)
        let readiness = home.appendingPathComponent("readiness.txt")
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments =
            [
                "-g", "-n", "-W", "-a", app.path, "--env", "CFFIXED_USER_HOME=\(home.path)", "--env",
                "HOME=\(home.path)", "--env", "SURIMONO_SNAPSHOT_STATE=\(readiness.path)", input.path, "--args",
                "-SurimonoRunToken", token, "-ApplePersistenceIgnoreState", "YES", "-SurimonoHidePrinters", "YES",
                "-SurimonoSnapshotQuit", "YES", "-NSRecentDocumentsLimit", "0", "-AppleLanguages", "(ja)",
            ] + args
        open.standardOutput = FileHandle.nullDevice
        open.standardError = FileHandle.nullDevice
        let started = Date()
        var seen = Set<Int32>()
        func state() -> String? { try? String(contentsOf: readiness, encoding: .utf8) }
        do { try open.run() } catch {
            return Attempt(status: .failed, seconds: 0, detail: "open: \(error)")
        }
        let deadline = Date().addingTimeInterval(TimeInterval(limit))
        var polled = Date.distantPast
        while open.isRunning && !interrupt.cancelled && Date() < deadline {
            if state()?.hasPrefix("deadline: ") == true { break }
            if Date().timeIntervalSince(polled) > 0.5 {
                seen.formUnion(processes(withToken: token))
                polled = Date()
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        seen.formUnion(processes(withToken: token))
        var result = Attempt(status: .ok, seconds: 0)
        if open.isRunning {
            // Timed out: sample the hung app for 2 s, then stop only this launch's processes.
            let live = processes(withToken: token)
            if !interrupt.cancelled, let pid = live.first {
                let sample = "\(name)-timeout-sample-\(attempt).txt"
                if sampleProcess(pid, to: folder.appendingPathComponent(sample)) { result.sample = sample }
            }
            for pid in live { kill(pid, SIGTERM) }
            for _ in 0..<30 where !processes(withToken: token).isEmpty { Thread.sleep(forTimeInterval: 0.1) }
            for pid in processes(withToken: token) { kill(pid, SIGKILL) }
            if open.isRunning { kill(open.processIdentifier, SIGKILL) }
            open.waitUntilExit()
            result.status = .timeout
            let last = state()
            result.detail =
                interrupt.cancelled
                ? "interrupted"
                : last?.hasPrefix("deadline: ") == true ? last : "timed out after \(limit) s at: " + (last ?? "start")
        } else if let issue = state(), issue.hasPrefix("issue: ") {
            result.status = .failed
            result.detail = issue
        } else if !fm.fileExists(atPath: output.path) {
            result.status = .failed
            result.detail = "exited (\(open.terminationStatus)) without writing \(output.lastPathComponent)"
        }
        result.seconds = round1(Date().timeIntervalSince(started))
        // A crash report takes a moment to appear.
        Thread.sleep(forTimeInterval: result.status == .ok ? 0.5 : 3)
        let crashes = matchingCrashReports(since: started.addingTimeInterval(-1), pids: seen)
        for (i, (url, info)) in crashes.enumerated() {
            let copy = "\(name)-crash-\(attempt)-\(i + 1).ips"
            try? fm.copyItem(at: url, to: folder.appendingPathComponent(copy))
            result.crashes.append(CrashReport(file: copy, pid: info.pid, exception: info.exception))
        }
        if !crashes.isEmpty {
            if result.status == .ok { result.detail = "crashed after writing \(output.lastPathComponent)" }
            result.status = .crash
        }
        return result
    }

    /// Crash reports of the Debug bundle written since `since` for one of `pids`.
    private func matchingCrashReports(since: Date, pids: Set<Int32>) -> [(URL, CrashReportInfo)] {
        let files =
            (try? fm.contentsOfDirectory(at: reports, includingPropertiesForKeys: [.contentModificationDateKey]))
        return (files ?? []).compactMap { url in
            guard url.lastPathComponent.hasPrefix("Surimono"), url.pathExtension == "ips",
                let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                modified >= since, let text = try? String(contentsOf: url, encoding: .utf8),
                let info = CrashReportInfo.parse(text), info.bundleID == debugBundle,
                let pid = info.pid, pids.contains(Int32(pid))
            else { return nil }
            return (url, info)
        }
    }

    /// Waits up to ten minutes while the one-minute load is above the number of cores, so a busy host does not
    /// turn slow documents into timeouts.
    private func waitForQuietHost() {
        var load = [0.0, 0.0, 0.0]
        let cores = Double(ProcessInfo.processInfo.activeProcessorCount)
        var waited = 0
        while getloadavg(&load, 3) > 0, load[0] > cores, waited < 600, !interrupt.cancelled {
            if waited == 0 { print(String(format: "Host load %.1f > %.0f cores; waiting…", load[0], cores)) }
            Thread.sleep(forTimeInterval: 15)
            waited += 15
        }
    }
}

private func sampleProcess(_ pid: Int32, to file: URL) -> Bool {
    let sampler = Process()
    sampler.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
    sampler.arguments = [String(pid), "2", "-file", file.path]
    sampler.standardOutput = FileHandle.nullDevice
    sampler.standardError = FileHandle.nullDevice
    guard (try? sampler.run()) != nil else { return false }
    let deadline = Date().addingTimeInterval(8)
    while sampler.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.1) }
    if sampler.isRunning { kill(sampler.processIdentifier, SIGKILL) }
    sampler.waitUntilExit()
    return sampler.terminationStatus == 0 && fm.fileExists(atPath: file.path)
}

/// Keeps the Debug app's recent-files list as it was: CFFIXED_USER_HOME does not isolate every preference write.
func preservingRecentFiles<T>(_ body: () throws -> T) rethrows -> T {
    let key = "recentFiles" as CFString
    let domain = debugBundle as CFString
    CFPreferencesAppSynchronize(domain)
    let recent = CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    defer {
        CFPreferencesAppSynchronize(domain)
        let current = CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        if !((recent == nil && current == nil) || (recent != nil && current != nil && CFEqual(recent, current))) {
            CFPreferencesSetValue(key, recent, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            CFPreferencesAppSynchronize(domain)
        }
    }
    return try body()
}
