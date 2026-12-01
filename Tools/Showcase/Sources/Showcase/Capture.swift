import Darwin
import Foundation
import ImageIO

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

/// The real path of a running process's executable, or nil once it has gone.
func executablePath(_ pid: Int32) -> String? {
    var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
    guard length > 0 else { return nil }
    let path = String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    return URL(fileURLWithPath: path).resolvingSymlinksInPath().path
}

/// Processes running `executable` (a real path), and when `token` is given, launched with that run token. The
/// token only narrows the search; the executable is confirmed from the kernel (`proc_pidpath`), so the waiting
/// `open` or any other process that merely mentions the token never matches.
func appProcesses(executable: String, token: String?) -> [Int32] {
    guard let list = try? shell("/bin/ps", ["-axww", "-o", "pid=,args="]) else { return [] }
    return list.split(separator: "\n").compactMap { row in
        let trimmed = row.drop { $0 == " " }
        guard let space = trimmed.firstIndex(of: " "), let pid = Int32(trimmed[..<space]) else { return nil }
        let args = String(trimmed[trimmed.index(after: space)...]) + " "
        guard token.map({ args.contains(" -SurimonoRunToken \($0) ") }) ?? true,
            executablePath(pid) == executable
        else { return nil }
        return pid
    }
}

/// Why a written output cannot be used, or nil when it is a readable PNG or PDF with at least one page.
func outputProblem(_ url: URL) -> String? {
    guard let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int else {
        return "no \(url.lastPathComponent) was written"
    }
    guard size > 0 else { return "\(url.lastPathComponent) is empty" }
    if url.pathExtension == "pdf" {
        return (try? ReadingPDF(url)) == nil ? "\(url.lastPathComponent) is not a readable PDF" : nil
    }
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0,
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width > 0, image.height > 0
    else { return "\(url.lastPathComponent) is not a readable image" }
    return nil
}

/// What was seen of one launch, before deciding its status.
struct LaunchObservation: Equatable {
    /// The limit passed (or the run was interrupted) while the app was still running.
    var timedOut = false
    var interrupted = false
    /// The last line the app wrote to its readiness file.
    var readiness: String? = nil
    /// The exit status of `open -W`; nil when it had to be stopped.
    var openStatus: Int32? = nil
    var outputProblem: String? = nil
    var crashed = false
}

/// A launch is ok only when the app neither crashed, hung nor reported a deadline or an issue, `open` exited
/// normally, and the output is a readable image or PDF.
func classify(_ o: LaunchObservation, limit: Int, output: String) -> (Status, String?) {
    let deadline = o.readiness?.hasPrefix("deadline: ") == true
    if o.crashed {
        if o.timedOut || deadline { return (.crash, "crashed while hung") }
        return (.crash, o.outputProblem == nil ? "crashed after writing \(output)" : "crashed before writing \(output)")
    }
    if o.interrupted { return (.timeout, "interrupted") }
    if deadline { return (.timeout, o.readiness) }
    if o.timedOut { return (.timeout, "timed out after \(limit) s at: " + (o.readiness ?? "start")) }
    if let issue = o.readiness, issue.hasPrefix("issue: ") { return (.failed, issue) }
    if let status = o.openStatus, status != 0 { return (.failed, "open exited \(status)") }
    if let problem = o.outputProblem { return (.failed, problem) }
    return (.ok, nil)
}

struct CaptureFailure: Error, CustomStringConvertible {
    let description: String
}

struct Capturer {
    let app: URL
    let corpus: Corpus
    let runFolder: URL
    let interrupt: Interrupt
    let reports = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Logs/DiagnosticReports")
    var executable: String {
        app.appendingPathComponent("Contents/MacOS/Surimono").resolvingSymlinksInPath().path
    }

    /// Captures each document into a fresh folder, and only when the document is complete replaces
    /// `docs/<key>` and calls `saved`, so run.json and the files never disagree: the window image (120 s), then
    /// the reading PDF (180 s), each retried once after any failure.
    func capture(_ documents: [ShowcaseDocument], saved: ([DocumentResult]) throws -> Void) throws {
        let docs = runFolder.appendingPathComponent("docs", isDirectory: true)
        try fm.createDirectory(at: docs, withIntermediateDirectories: true)
        for stale in (try? fm.contentsOfDirectory(atPath: docs.path)) ?? [] where stale.hasPrefix(".partial-") {
            try? fm.removeItem(at: docs.appendingPathComponent(stale))
        }
        var results: [DocumentResult] = []
        for (n, doc) in documents.enumerated() {
            if interrupt.cancelled { break }
            waitForQuietHost()
            let folder = docs.appendingPathComponent(".partial-" + doc.key + "-" + UUID().uuidString, isDirectory: true)
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: folder) }
            let input = corpus.source.appendingPathComponent(doc.path)
            var result: DocumentResult
            if !fm.fileExists(atPath: input.path) {
                let missing = Step(status: .missing, attempts: [Attempt(status: .missing, seconds: 0)])
                result = DocumentResult(id: doc.id, path: doc.path, window: missing, reading: missing)
            } else {
                let window = try step(
                    "window", input: input, output: folder.appendingPathComponent("window.png"), folder: folder,
                    limit: 120, args: ["-AppleReduceDesktopTinting", "YES", "-SurimonoIncreaseContrast", "NO"]
                ) {
                    ["-SurimonoSnapshotPath", $0.path]
                }
                let pdf = folder.appendingPathComponent("reading.pdf")
                let reading = try step("reading", input: input, output: pdf, folder: folder, limit: 180, args: []) {
                    ["-SurimonoExport", "reading", "-SurimonoExportPath", $0.path]
                }
                result = DocumentResult(id: doc.id, path: doc.path, window: window, reading: reading)
                result.sourceSHA256 = (try? Data(contentsOf: input)).map(digest)
                if reading.status == .ok, let opened = try? ReadingPDF(pdf) {
                    result.facts = try? opened.facts()
                    try? write(
                        Data(opened.pageTexts().joined(separator: "\n\u{0C}\n").utf8),
                        folder.appendingPathComponent("reading.txt"))
                }
            }
            // A launch stopped by the interrupt says nothing about the document; the old result stays.
            if interrupt.cancelled { break }
            let final = docs.appendingPathComponent(doc.key, isDirectory: true)
            if fm.fileExists(atPath: final.path) { try fm.removeItem(at: final) }
            try fm.moveItem(at: folder, to: final)
            results.append(result)
            try saved(results)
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
        }
    }

    /// Looks again for crash reports of every recorded PID of `ids` written since `since`: a report can arrive
    /// after its launch was judged. Returns the IDs whose result changed.
    func recheckCrashes(_ record: inout RunRecord, ids: Set<String>, since: Date) -> [String] {
        var changed: [String] = []
        for i in record.documents.indices where ids.contains(record.documents[i].id) {
            var doc = record.documents[i]
            let folder = runFolder.appendingPathComponent("docs/" + doc.key, isDirectory: true)
            var touched = false
            for (name, keyPath) in [("window", \DocumentResult.window), ("reading", \DocumentResult.reading)] {
                var step = doc[keyPath: keyPath]
                for a in step.attempts.indices {
                    let pids = Set((step.attempts[a].pids ?? []).map(Int32.init))
                    let known = Set(step.attempts[a].crashes.compactMap(\.source))
                    for (url, info) in matchingCrashReports(since: since, pids: pids)
                    where !known.contains(url.lastPathComponent) {
                        let copy = "\(name)-crash-\(a + 1)-late-\(step.attempts[a].crashes.count + 1).ips"
                        try? fm.copyItem(at: url, to: folder.appendingPathComponent(copy))
                        step.attempts[a].crashes.append(
                            CrashReport(
                                file: copy, pid: info.pid, exception: info.exception, source: url.lastPathComponent))
                        step.attempts[a].status = .crash
                        step.attempts[a].detail = "crash report arrived after the launch was judged"
                        touched = true
                    }
                }
                step.status = step.attempts.last?.status ?? step.status
                doc[keyPath: keyPath] = step
            }
            if touched {
                record.documents[i] = doc
                changed.append(doc.id)
            }
        }
        return changed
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
    ) throws -> Step {
        var attempts: [Attempt] = []
        for index in 1...2 {
            if interrupt.cancelled && index > 1 { break }
            try? fm.removeItem(at: output)
            let attempt = try launch(
                name: name, attempt: index, input: input, output: output, folder: folder, limit: limit,
                args: args + outputArgs(output))
            attempts.append(attempt)
            if attempt.status == .ok { break }
        }
        if attempts.last?.status != .ok { try? fm.removeItem(at: output) }
        return Step(status: attempts.last?.status ?? .failed, attempts: attempts)
    }

    /// One launch in a private home. Only processes of this build's executable that carry this launch's token are
    /// ever sampled or signalled; a process that cannot be stopped ends the run with a tool error.
    private func launch(
        name: String, attempt: Int, input: URL, output: URL, folder: URL, limit: Int, args: [String]
    ) throws -> Attempt {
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
        let wallStart = Date()
        let clock = ContinuousClock()
        let start = clock.now
        var seen = Set<Int32>()
        func state() -> String? { try? String(contentsOf: readiness, encoding: .utf8) }
        do { try open.run() } catch {
            return Attempt(status: .failed, seconds: 0, detail: "open: \(error)")
        }
        let deadline = start + .seconds(limit)
        var polled = start - .seconds(1)
        while open.isRunning && !interrupt.cancelled && clock.now < deadline {
            if state()?.hasPrefix("deadline: ") == true { break }
            if clock.now - polled > .milliseconds(250) {
                seen.formUnion(appProcesses(executable: executable, token: token))
                polled = clock.now
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        seen.formUnion(appProcesses(executable: executable, token: token))
        var observation = LaunchObservation()
        var result = Attempt(status: .ok, seconds: 0)
        if open.isRunning {
            observation.timedOut = true
            observation.interrupted = interrupt.cancelled
            // Sample the hung app for 2 s, then stop exactly the processes that are still this launch's app.
            let targets = appProcesses(executable: executable, token: token)
            if !interrupt.cancelled, let pid = targets.first {
                let sample = "\(name)-timeout-sample-\(attempt).txt"
                if sampleProcess(pid, to: folder.appendingPathComponent(sample)) { result.sample = sample }
            }
            try stop(token: token)
            if open.isRunning { kill(open.processIdentifier, SIGKILL) }
            open.waitUntilExit()
            // An app that open was still starting when it was stopped may appear only now.
            Thread.sleep(forTimeInterval: 0.5)
            if !appProcesses(executable: executable, token: token).isEmpty { try stop(token: token) }
        } else {
            observation.openStatus = open.terminationStatus
            // open -W returns when the app exits; make sure nothing of this launch is left behind.
            if !appProcesses(executable: executable, token: token).isEmpty { try stop(token: token) }
        }
        observation.readiness = state()
        observation.outputProblem = outputProblem(output)
        let elapsed = (clock.now - start).components
        result.seconds = round1(Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18)
        // A crash report takes a moment to appear; recheckCrashes looks again at the end of the run.
        Thread.sleep(forTimeInterval: observation.outputProblem == nil && !observation.timedOut ? 0.5 : 3)
        for (i, (url, info)) in matchingCrashReports(since: wallStart.addingTimeInterval(-1), pids: seen).enumerated() {
            let copy = "\(name)-crash-\(attempt)-\(i + 1).ips"
            try? fm.copyItem(at: url, to: folder.appendingPathComponent(copy))
            result.crashes.append(
                CrashReport(file: copy, pid: info.pid, exception: info.exception, source: url.lastPathComponent))
        }
        observation.crashed = !result.crashes.isEmpty
        (result.status, result.detail) = classify(observation, limit: limit, output: output.lastPathComponent)
        result.pids = seen.sorted().map(Int.init)
        return result
    }

    /// Sends SIGTERM, then SIGKILL, to the processes that are still this launch's app, and confirms they are gone.
    private func stop(token: String) throws {
        let clock = ContinuousClock()
        for signal in [SIGTERM, SIGKILL] {
            for pid in appProcesses(executable: executable, token: token) { kill(pid, signal) }
            let until = clock.now + .seconds(5)
            while clock.now < until, !appProcesses(executable: executable, token: token).isEmpty {
                Thread.sleep(forTimeInterval: 0.1)
            }
            if appProcesses(executable: executable, token: token).isEmpty { return }
        }
        throw CaptureFailure(description: "Could not stop the app launched with token \(token)")
    }

    /// Crash reports of the Debug bundle written since `since` for one of `pids`.
    func matchingCrashReports(since: Date, pids: Set<Int32>) -> [(URL, CrashReportInfo)] {
        guard !pids.isEmpty else { return [] }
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
