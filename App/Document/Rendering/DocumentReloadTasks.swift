import Foundation
import Observation
import SurimonoFormats

/// Owns the reload and watcher reconciliation work for a single document window.
@Observable
final class DocumentReloadTasks {
    typealias Reader = @Sendable (URL, DocumentFormat) async throws -> Data
    typealias ArchiveComparator = @Sendable (URL, Data) async throws -> Bool

    var readReloadData: Reader = { url, format in
        try await Task.detached(priority: .utility) { try SourceFileOpening.read(url, format: format) }.value
    }
    var compareReloadArchive: ArchiveComparator = { url, snapshot in
        let comparison = Task.detached(priority: .utility) { try ConfinedFile.matches(url, snapshot: snapshot) }
        return try await withTaskCancellationHandler {
            try await comparison.value
        } onCancel: {
            comparison.cancel()
        }
    }

    struct ReconciliationInput {
        fileprivate let predecessor: Task<Void, Never>?
        fileprivate let generation: Int
        fileprivate let url: URL
        fileprivate let format: DocumentFormat
        fileprivate let archiveSnapshot: Data?
        fileprivate let reader: Reader
        fileprivate let compareArchive: ArchiveComparator
    }

    enum Comparison {
        case source(Data?)
        case archive(Bool?)

        var isArchive: Bool {
            if case .archive = self { return true }
            return false
        }

        func matches(_ current: @autoclosure () -> Data) -> Bool? {
            switch self {
            case .source(let bytes): bytes.map { $0 == current() }
            case .archive(let matches): matches
            }
        }
    }

    func accepts(_ generation: Int) -> Bool {
        !Task.isCancelled && self.generation == generation
    }

    func reconciliationInput(url: URL, format: DocumentFormat, archiveSnapshot: Data?) -> ReconciliationInput {
        .init(
            predecessor: reload, generation: generation, url: url, format: format,
            archiveSnapshot: archiveSnapshot, reader: readReloadData, compareArchive: compareReloadArchive)
    }

    /// A watcher reconciles once an explicit reload finishes, without keeping the view model alive during I/O.
    func reconcile(_ input: ReconciliationInput, receive: @escaping @MainActor (Comparison) -> Void) {
        reconciliation = Task { [weak self] in
            await input.predecessor?.value
            guard self?.accepts(input.generation) == true else { return }
            let comparison: Comparison
            if let snapshot = input.archiveSnapshot {
                comparison = .archive(try? await input.compareArchive(input.url, snapshot))
            } else {
                comparison = .source(try? await input.reader(input.url, input.format))
            }
            guard self?.accepts(input.generation) == true else { return }
            receive(comparison)
        }
    }

    /// Read off the main actor and deliver only the latest request's result. The receiver rechecks after any diff.
    func read(
        url: URL, format: DocumentFormat, generation: Int,
        onRead: @escaping @MainActor (Data) async throws -> Void, onFailure: @escaping @MainActor (any Error) -> Void
    ) {
        let reader = readReloadData
        reload = Task { [weak self] in
            do {
                let bytes = try await reader(url, format)
                guard self?.accepts(generation) == true else { return }
                try await onRead(bytes)
            } catch {
                guard self?.accepts(generation) == true else { return }
                onFailure(error)
            }
        }
    }

    private(set) var requiresRefresh = false
    private var requiresWebRefresh = false
    var ownsProgress = false

    /// A competing watcher read inherits an outstanding manual refresh, but does not turn a library refresh
    /// into a WebKit reload of the same bytes.
    func recordRefresh(onlyIfChanged: Bool, reloadsWeb: Bool) {
        requiresRefresh = requiresRefresh || !onlyIfChanged
        requiresWebRefresh = requiresWebRefresh || (reloadsWeb && !onlyIfChanged)
    }

    func clearRefresh() {
        requiresRefresh = false
        clearWebRefresh()
    }

    func clearWebRefresh() {
        requiresWebRefresh = false
    }

    /// Keep the current paper when a watcher saw the same source, or stopped being relevant during the read.
    func keepsCurrentPages(
        watching: @autoclosure () -> Bool, sameSource: @autoclosure () -> Bool
    ) -> Bool {
        !requiresRefresh && (!watching() || sameSource())
    }

    func refreshesWeb(
        sameSource: Bool, onlyIfChanged: Bool, reloadsWeb: Bool, watching: @autoclosure () -> Bool
    ) -> Bool {
        requiresWebRefresh || (onlyIfChanged && reloadsWeb && watching() && !sameSource)
    }

    private(set) var generation = 0
    var reload: Task<Void, Never>? {
        didSet { releaseSourceCheckWaiters() }
    }
    var reconciliation: Task<Void, Never>? {
        didSet { releaseSourceCheckWaiters() }
    }
    @ObservationIgnored private var sourceCheckWaiters: [UUID: AsyncStream<Void>.Continuation] = [:]

    isolated deinit { releaseSourceCheckWaiters() }

    /// Wait for the current slot to change, not for cancelled file I/O to return.
    func sourceCheckChange() -> AsyncStream<Void>? {
        guard reload != nil || reconciliation != nil else { return nil }
        let id = UUID()
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.sourceCheckWaiters[id] = nil }
        }
        sourceCheckWaiters[id] = continuation
        return stream
    }

    private func releaseSourceCheckWaiters() {
        let waiters = sourceCheckWaiters
        sourceCheckWaiters.removeAll()
        for waiter in waiters.values { waiter.finish() }
    }

    /// The next read supersedes the previous one even if no new file task is needed.
    func beginReload() -> Int {
        generation += 1
        reload?.cancel()
        return generation
    }

    func invalidateReload() {
        _ = beginReload()
        clearReload()
    }

    func clearReload() {
        reload = nil
    }

    func cancelReconciliation() {
        reconciliation?.cancel()
    }

    func clearReconciliation() {
        cancelReconciliation()
        reconciliation = nil
    }
}
