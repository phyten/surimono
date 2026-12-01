import Foundation
import SurimonoCore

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

    /// Folders allowed for the documents of a folder that they do not contain, by that folder's path: a far folder
    /// a document's images were expected in is read for documents of that folder only, never for every document.
    private let usesKey = "ResourceFolderUses"

    /// Remembers a folder the reader chose. One that does not hold `document` is kept for documents next to it only.
    func remember(_ folder: URL, for document: URL? = nil) throws {
        let started = backend.start(folder)
        defer { if started { backend.stop(folder) } }
        let data = try backend.create(folder)
        var records = defaults.dictionary(forKey: key) as? [String: Data] ?? [:]
        let path = folder.standardizedFileURL.path
        records[path] = data
        defaults.set(records, forKey: key)
        guard let document else { return }
        let documentFolder = document.deletingLastPathComponent()
        guard !LocalResourceAccess.contains(documentFolder, in: folder) else { return }
        var uses = defaults.dictionary(forKey: usesKey) as? [String: [String]] ?? [:]
        let owner = documentFolder.standardizedFileURL.path
        if uses[owner]?.contains(path) != true { uses[owner, default: []].append(path) }
        defaults.set(uses, forKey: usesKey)
    }

    /// The folders allowed for the documents of `document`'s folder outside it (`remember(_:for:)`), each started.
    func acquireOthers(for document: URL) -> [Lease] {
        let owner = document.deletingLastPathComponent().standardizedFileURL.path
        guard var uses = defaults.dictionary(forKey: usesKey) as? [String: [String]], let paths = uses[owner] else {
            return []
        }
        let records = defaults.dictionary(forKey: key) as? [String: Data] ?? [:]
        var leases: [Lease] = []
        var kept: [String] = []
        for path in paths {
            guard let data = records[path], let resolved = try? backend.resolve(data), backend.start(resolved.url)
            else { continue }
            kept.append(path)
            let stop = backend.stop
            leases.append(Lease(url: resolved.url, release: { stop(resolved.url) }))
        }
        // A folder whose permission is gone is no longer offered to the documents it was for.
        if kept != paths {
            uses[owner] = kept.isEmpty ? nil : kept
            defaults.set(uses, forKey: usesKey)
        }
        return leases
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
