import Foundation
import SurimonoCore
import WebKit

/// Runs the prints that keep headings with their text on one prepared web view (`HeadingKeep`).
///
/// Every print is read before it is kept, and the pages returned are always pages that were printed from the DOM as
/// it is left: a later geometry pass that prints the same DOM again gets the same pages.
@MainActor
struct HeadingKeepPasses {
    enum Mode: Sendable {
        /// Measure the prints and report what was found, without changing the pages.
        case detect
        /// Add page breaks before groups found apart, and print again.
        case correct
    }

    /// A step of the corrections, named for the test hook that makes it fail.
    enum Step: Sendable {
        case apply
        case print
    }

    /// The breaks could not be put in the DOM as asked.
    struct BreaksNotApplied: Error {}

    /// What the headings did to one pagination, for diagnostics and measurements.
    struct Report: Sendable {
        /// The first print, before any correction, and why it could not be read at all, if it could not.
        var initial: HeadingKeep.Summary?
        var initialUnmeasured: HeadingKeep.Unmeasured?
        /// The print that was kept, and why it could not be read at all, if it could not. A summary with no groups
        /// and no reason is a text without headings; with a reason, nothing about its headings is known.
        var final: HeadingKeep.Summary?
        var unmeasured: HeadingKeep.Unmeasured?
        var extraPrints = 0
        var stop: HeadingKeep.Stop?
        var reused = false
        /// A step of the corrections failed, and the best print read before it was kept.
        var failed = false
        var breaks: Set<Int> = []
        /// Time spent reading the DOM and the printed PDFs, without the prints themselves.
        var measuring: Duration = .zero
        var printing: Duration = .zero
        /// The groups of the kept print that are not together, with the start of their text (tests only read it).
        var details: [String] = []
    }

    /// What one print showed, kept by its breaks so that the report describes the print that is returned.
    private struct Record {
        var summary = HeadingKeep.Summary()
        var unmeasured: HeadingKeep.Unmeasured?
        var details: [String] = []
    }

    let view: WKWebView
    let mode: Mode
    /// Whether the report lists the groups that are not together (the corpus harness reads them).
    var collectsDetails = false
    /// Lets tests make a step of the corrections fail, as a deadline running out would.
    var fault: (@MainActor (Step) throws -> Void)?
    let textArea: CGRect
    let deadline: ContinuousClock.Instant
    private(set) var planner: HeadingKeep.Planner
    private(set) var report = Report()
    /// Whether the DOM holds the breaks of the pages returned. After a failed correction it may not, and nothing
    /// that lays the DOM out again may then stand for those pages.
    private(set) var domMatchesPrint = true
    private var collected: HeadingKeepProbe.Collected?
    private var records: [Set<Int>: Record] = [:]
    /// The breaks the DOM was last given.
    private var appliedBreaks: Set<Int> = []

    init(
        view: WKWebView, mode: Mode, textArea: CGRect, deadline: ContinuousClock.Instant,
        limits: HeadingKeep.Limits = HeadingKeep.Limits()
    ) {
        self.view = view
        self.mode = mode
        self.textArea = textArea
        self.deadline = deadline
        planner = HeadingKeep.Planner(limits: limits)
    }

    /// The time one reading of the DOM or of a PDF may take.
    private static let measureBudget: Duration = .seconds(3)

    private func remaining() -> Duration { ContinuousClock.now.duration(to: deadline) }

    /// Read a print. A failure to read leaves the pages alone: it is never taken to mean that the headings are kept.
    mutating func observe(_ bytes: Data, recollect: Bool) async throws -> HeadingKeepProbe.Observation {
        let started = ContinuousClock.now
        defer { report.measuring += ContinuousClock.now - started }
        if recollect || collected == nil {
            let until = min(deadline, .now + Self.measureBudget)
            do {
                collected = try await HeadingKeepProbe.collect(in: view, until: until)
            } catch WebPaginator.PaginationError.timedOut {
                collected = nil
            }
        }
        var observation =
            if let collected {
                try await HeadingKeepProbe.observe(
                    bytes, collected: collected, textArea: textArea, budget: min(remaining(), Self.measureBudget))
            } else {
                HeadingKeepProbe.Observation(unmeasured: .ambiguous)
            }
        // A group this print broke before may be placed by the text around it when its own cannot be found.
        for group in planner.forced {
            guard case .unmeasured = observation.placements[group], let facts = observation.facts[group] else {
                continue
            }
            observation.placements[group] = HeadingKeep.placement(of: facts, afterAddedBreak: true)
        }
        var record = Record(
            summary: HeadingKeep.Summary(observation.placements, limits: planner.limits),
            unmeasured: observation.unmeasured)
        if collectsDetails, let collected { record.details = details(of: observation, collected) }
        if report.initial == nil {
            report.initial = record.summary
            report.initialUnmeasured = record.unmeasured
        }
        records[planner.forced] = record
        adopt(record)
        return observation
    }

    private mutating func adopt(_ record: Record) {
        report.final = record.summary
        report.unmeasured = record.unmeasured
        report.details = record.details
    }

    private func details(of observation: HeadingKeepProbe.Observation, _ collected: HeadingKeepProbe.Collected)
        -> [String]
    {
        observation.placements.keys.sorted().compactMap { id in
            guard let placement = observation.placements[id], let groups = collected.groups,
                let text = collected.text, groups.indices.contains(id)
            else { return nil }
            if case .together = placement { return nil }
            let facts = observation.facts[id].map { f in
                "h\(f.headingFirstPage ?? -1)-\(f.headingLastPage ?? -1) p\(f.previousPage ?? -1) "
                    + "f\(f.followFirstPage ?? -1)-\(f.followLastPage ?? -1) l\(f.linesOnHeadingPage ?? -1)"
            }
            let units = text.utf16
            let start = units.index(units.startIndex, offsetBy: min(groups[id].h[0], units.count))
            let heading = String(units[start...].prefix(24)) ?? ""
            return "\(id) \(groups[id].k) \(placement) \(facts ?? "") \(heading)"
        }
    }

    /// What to do after `observation`: the breaks to print next, or of an earlier print to go back to; nil keeps the
    /// last print. Every way of stopping, a spent budget, no time left or a print that could not be read, goes
    /// through the planner's one choice of the best print. Applies the breaks to the DOM before returning them.
    /// - Parameter mayPrint: Whether another print can follow.
    mutating func decide(after observation: HeadingKeepProbe.Observation, mayPrint: Bool) async throws
        -> HeadingKeep.Decision?
    {
        guard mode == .correct else { return nil }
        var trial = planner
        let decision = trial.next(
            after: observation.unmeasured == nil ? observation.placements : nil, mayPrint: mayPrint)
        switch decision {
        case .finish(let stop):
            report.stop = stop
            planner = trial
            return nil
        case .print(let breaks), .reuse(let breaks):
            try fault?(.apply)
            // A partial answer can leave some breaks in place, so it is a failure, not a print to keep.
            guard
                try await HeadingKeepProbe.apply(
                    breaks, in: view, until: min(deadline, .now + Self.measureBudget))
            else { throw BreaksNotApplied() }
            appliedBreaks = breaks
            planner = trial
            report.breaks = breaks
            if case .reuse = decision {
                report.reused = true
                report.stop = trial.stop
                if let record = records[breaks] { adopt(record) }
            } else {
                report.extraPrints += 1
            }
            return decision
        }
    }

    /// Print, read and correct until the headings settle, the prints run out, or the deadline nears.
    ///
    /// Once the first print is made, a failing correction (a print or a reply that ran out of time) costs only the
    /// correction: the best print read so far is returned. A cancellation still stops everything.
    /// - Parameter print: Prints the DOM as it is; `true` for the first print.
    mutating func run(print: (Bool) async throws -> Data) async throws -> Data {
        var started = ContinuousClock.now
        var bytes = try await print(true)
        var lastPrint = ContinuousClock.now - started
        report.printing += lastPrint
        var printed: [Set<Int>: Data] = [[]: bytes]
        do {
            while true {
                let observation = try await observe(bytes, recollect: false)
                // A new print must fit in the time that is left, with room to read it.
                let mayPrint = remaining() > lastPrint * 2 + Self.measureBudget
                guard let decision = try await decide(after: observation, mayPrint: mayPrint) else {
                    return bytes
                }
                switch decision {
                case .reuse(let breaks):
                    guard let earlier = printed[breaks] else { throw BreaksNotApplied() }
                    return earlier
                case .print(let breaks):
                    try fault?(.print)
                    started = ContinuousClock.now
                    bytes = try await print(false)
                    lastPrint = ContinuousClock.now - started
                    report.printing += lastPrint
                    printed[breaks] = bytes
                case .finish:
                    return bytes
                }
            }
        } catch {
            if error is CancellationError || Task.isCancelled { throw error }
            var fallback = planner
            let breaks = fallback.abandon()
            planner = fallback
            report.failed = true
            report.stop = fallback.stop
            report.breaks = breaks
            if let record = records[breaks] { adopt(record) }
            // Whether the DOM holds these breaks is not known after a failed reply, so only a print made from the
            // breaks the DOM was given counts as matching it.
            domMatchesPrint = breaks == appliedBreaks
            return printed[breaks] ?? printed[[]] ?? bytes
        }
    }
}
