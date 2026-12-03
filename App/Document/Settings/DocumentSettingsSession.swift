import Foundation
import OSLog
import SurimonoCore

typealias DocumentSettingsStore = KeyedRecordStore<DocumentSettings>

/// Owns one window's content-hash work, pending save and record claims. The window decides which values to save.
@MainActor
final class DocumentSettingsSession {
    private static let logger = Logger(subsystem: "app.surimono.Surimono", category: "DocumentSettings")

    private let store: DocumentSettingsStore?
    private let location: (key: String, store: KeyedRecordStore<ContentHash>)?
    private var saveTask: Task<Void, Never>?
    private var hashTask: Task<Void, Never>?

    @discardableResult
    func computeHash(
        for snapshot: @autoclosure () -> Data,
        using hash: @escaping @Sendable (Data) async -> ContentHash = { bytes in
            await Task.detached(priority: .userInitiated) { ContentHash.of(bytes) }.value
        },
        receive: @escaping @MainActor (ContentHash) -> Void
    ) -> Task<Void, Never> {
        cancelHash()
        let snapshot = snapshot()
        let task = Task {
            let value = await hash(snapshot)
            guard !Task.isCancelled else { return }
            receive(value)
        }
        hashTask = task
        return task
    }

    func cancelHash() {
        hashTask?.cancel()
    }

    /// A record from before, or one used in another window since our write, may belong to a copy of the file.
    private var ownedRecordTokens: [String: DocumentSettingsStore.Token] = [:]

    init(store: DocumentSettingsStore?, locationURL: URL?) {
        self.store = store
        if let store, let locationURL, locationURL.isFileURL {
            let root = store.directory.deletingLastPathComponent()
            location = (
                ContentHash.of(Data(locationURL.standardizedFileURL.path.utf8)).hex,
                KeyedRecordStore(directory: root.appendingPathComponent("DocumentLocations"), capacity: store.capacity)
            )
        } else {
            location = nil
        }
    }

    var canPersist: Bool { store != nil }
    var hasPendingSave: Bool { saveTask != nil }

    func scheduleSave(_ save: @escaping @MainActor () -> Void) {
        guard canPersist else { return }
        cancelPendingSave()
        saveTask = Task {
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            save()
        }
    }

    func cancelPendingSave() {
        saveTask?.cancel()
        saveTask = nil
    }

    struct ReadResult {
        let settings: DocumentSettings
        let migratedFromLocation: Bool
    }

    func readSettings(for hash: ContentHash, allowsLocationFallback: Bool) -> ReadResult? {
        guard let store else { return nil }
        if let saved = store.record(for: hash.hex) {
            rememberLocation(for: hash)
            return ReadResult(settings: saved, migratedFromLocation: false)
        }
        guard allowsLocationFallback, let location, let previous = location.store.record(for: location.key),
            previous != hash, let saved = store.record(for: previous.hex)
        else { return nil }
        // A newly opened window has no claim on the previous record. A copy of the file may still use it.
        do {
            try writeRecord(saved, for: hash)
            rememberLocation(for: hash)
        } catch {
            Self.logger.error("Saving document settings for the changed file failed.")
        }
        return ReadResult(settings: saved, migratedFromLocation: true)
    }

    func writeRecord(_ settings: DocumentSettings, for hash: ContentHash) throws {
        guard let store else { return }
        let key = hash.hex
        // Reading the record would itself change its claim.
        let before = store.token(for: key)
        let owns = before == nil || before == ownedRecordTokens[key]
        try store.save(settings, for: key)
        ownedRecordTokens[key] = owns ? store.token(for: key) : nil
    }

    /// A save is complete for retirement purposes only when the record and its location both persisted.
    func writeSettings(_ settings: DocumentSettings, for hash: ContentHash, didWriteRecord: () -> Void) -> Bool {
        do {
            try writeRecord(settings, for: hash)
            didWriteRecord()
            return rememberLocation(for: hash)
        } catch {
            Self.logger.error("Saving document settings failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func ownsRecord(for hash: ContentHash) -> Bool {
        guard let token = ownedRecordTokens[hash.hex] else { return false }
        return store?.token(for: hash.hex) == token
    }

    func retire(_ hash: ContentHash, sameSources: @autoclosure () -> Bool) {
        let key = hash.hex
        guard let token = ownedRecordTokens.removeValue(forKey: key), sameSources(),
            store?.token(for: key) == token, location?.store.contains(hash) != true
        else { return }
        try? store?.removeRecord(for: key)
    }

    @discardableResult
    func rememberLocation(for hash: ContentHash) -> Bool {
        guard let location else { return true }
        do {
            if location.store.record(for: location.key) != hash {
                try location.store.save(hash, for: location.key)
            }
            return true
        } catch {
            Self.logger.error("Updating the location for document settings failed.")
            return false
        }
    }

    func beginReset(for hash: ContentHash?, preservingBookmarks: Bool) {
        cancelPendingSave()
        if let location { try? location.store.removeRecord(for: location.key) }
        if !preservingBookmarks, let hash {
            try? store?.removeRecord(for: hash.hex)
            ownedRecordTokens[hash.hex] = nil
        }
    }

    /// Reset deliberately replaces the record and claims the new one; this is not an ordinary save.
    func saveBookmarksAfterReset(_ bookmarks: Bookmarks, for hash: ContentHash) throws -> Bool {
        try store?.save(DocumentSettings(bookmarks: bookmarks), for: hash.hex)
        ownedRecordTokens[hash.hex] = store?.token(for: hash.hex)
        return canPersist
    }
}
