import Foundation
import SurimonoCore
import SurimonoFormats

@MainActor
final class FolderAccess {
    struct Backend {
        var create: (URL) throws -> Data
        var resolve: (Data) throws -> (url: URL, stale: Bool)
        var start: (URL) -> Bool
        var stop: (URL) -> Void

        static let system = Backend(
            create: { try $0.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess]) },
            resolve: {
                var stale = false
                let url = try URL(
                    resolvingBookmarkData: $0, options: [.withSecurityScope, .withoutUI],
                    bookmarkDataIsStale: &stale)
                return (url, stale)
            },
            start: { $0.startAccessingSecurityScopedResource() },
            stop: { $0.stopAccessingSecurityScopedResource() })
    }

    final class Lease {
        let url: URL
        private var release: (() -> Void)?

        init(url: URL, release: @escaping () -> Void) {
            self.url = url
            self.release = release
        }

        func close() {
            release?()
            release = nil
        }
    }

    static let shared = FolderAccess()
    private let defaults: UserDefaults
    private let backend: Backend
    private let key = "ResourceFolderBookmarks"

    init(defaults: UserDefaults = .standard, backend: Backend = .system) {
        self.defaults = defaults
        self.backend = backend
    }

    /// Folders allowed for the documents of one folder that do not hold them, apart from the shared records: by
    /// that folder's path, each folder's bookmark by its path. `acquire(for:)` never reads them, so a far folder
    /// a document's images were expected in is read for documents of that folder only, never for every document,
    /// not even one that lies inside it.
    private let limitedKey = "ResourceFolderLimitedBookmarks"

    /// Remembers a folder the reader chose. One that does not hold `document` is kept for documents next to it only.
    func remember(_ folder: URL, for document: URL? = nil) throws {
        let started = backend.start(folder)
        defer { if started { backend.stop(folder) } }
        let data = try backend.create(folder)
        let path = folder.standardizedFileURL.path
        if let document, !LocalResourceAccess.contains(document.deletingLastPathComponent(), in: folder) {
            var limited = defaults.dictionary(forKey: limitedKey) as? [String: [String: Data]] ?? [:]
            limited[Self.owner(of: document), default: [:]][path] = data
            defaults.set(limited, forKey: limitedKey)
            return
        }
        var records = defaults.dictionary(forKey: key) as? [String: Data] ?? [:]
        records[path] = data
        defaults.set(records, forKey: key)
    }

    /// The folders allowed for the documents of `document`'s folder that do not hold it (`remember(_:for:)`), each
    /// started. A stale bookmark is renewed; one that no longer resolves, starts or renews is forgotten.
    func acquireOthers(for document: URL) -> [Lease] {
        let owner = Self.owner(of: document)
        let saved = defaults.dictionary(forKey: limitedKey) as? [String: [String: Data]]
        guard var limited = saved, var records = limited[owner] else { return [] }
        var leases: [Lease] = []
        for (path, data) in records.sorted(by: { $0.key < $1.key }) {
            guard let resolved = try? backend.resolve(data), backend.start(resolved.url) else {
                records.removeValue(forKey: path)
                continue
            }
            if resolved.stale {
                guard let renewed = try? backend.create(resolved.url) else {
                    backend.stop(resolved.url)
                    records.removeValue(forKey: path)
                    continue
                }
                records[path] = renewed
            }
            let stop = backend.stop
            leases.append(Lease(url: resolved.url, release: { stop(resolved.url) }))
        }
        limited[owner] = records.isEmpty ? nil : records
        if limited != saved ?? [:] { defaults.set(limited, forKey: limitedKey) }
        return leases
    }

    /// The document's folder in one spelling, so that reopening it through an alias (`/System/Volumes/Data/Users`
    /// for `/Users`) finds what was allowed for it.
    private static func owner(of document: URL) -> String {
        URL.lexicalPath(document.deletingLastPathComponent().path)
    }

    func acquire(for document: URL) -> Lease? {
        let saved = defaults.dictionary(forKey: key) as? [String: Data]
        var records = saved ?? [:]
        // Every document asks when it opens, so leave the defaults alone unless a record changed.
        defer { if records != saved ?? [:] { defaults.set(records, forKey: key) } }
        var selected: (url: URL, path: String)?
        for (name, data) in records.sorted(by: { $0.key < $1.key }) {
            do {
                let resolved = try backend.resolve(data)
                guard backend.start(resolved.url) else {
                    records.removeValue(forKey: name)
                    continue
                }
                guard LocalResourceAccess.contains(document.deletingLastPathComponent(), in: resolved.url) else {
                    backend.stop(resolved.url)
                    continue
                }
                if resolved.stale {
                    do {
                        records[name] = try backend.create(resolved.url)
                    } catch {
                        backend.stop(resolved.url)
                        records.removeValue(forKey: name)
                        continue
                    }
                }
                // Bookmarks can move, so compare resolved roots rather than their saved dictionary keys.
                let path = resolved.url.standardizedFileURL.resolvingSymlinksInPath().path
                if let current = selected, current.path.count <= path.count {
                    backend.stop(resolved.url)
                } else {
                    if let current = selected { backend.stop(current.url) }
                    selected = (resolved.url, path)
                }
            } catch {
                records.removeValue(forKey: name)
            }
        }
        guard let selected else { return nil }
        let stop = backend.stop
        return Lease(url: selected.url, release: { stop(selected.url) })
    }
}
