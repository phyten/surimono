import AppKit
import Observation
import SurimonoCore
import SurimonoFormats
import SurimonoRendering

/// Holds only this window's permissions and folder-picker bookkeeping. The document decides what to reload.
@MainActor @Observable
final class DocumentFolderAccess {
    private var folderLease: FolderAccess.Lease?
    /// Folders allowed for this document that do not hold it, as a far folder its images were expected in.
    private var otherFolderLeases: [FolderAccess.Lease] = []
    /// Access to files handed in from outside the app, which this window reads for as long as it is open.
    private var fileAccess: [FolderAccess.Lease] = []
    /// Whether the window of this model has registered and so had its turn to take the access that waited for its
    /// file. A model that ends before that gives the waiting access up; one that ends after it leaves alone what
    /// waits, which is then for a newer request to open the same file.
    @ObservationIgnored var hasTakenItsFileAccess = false
    /// The folders that could let this document read what the last layout could not, one row each, worked out
    /// again when the layout or the allowed folders change (`refreshMissingFolders`). A binder and an image bundle
    /// list none: their notice asks for a folder as before.
    private(set) var missingFolders: [MissingResourceFolder] = []

    /// The folder last allowed from the list and the files it was for (as the issues name them), so that a row
    /// still listing one of them can say the folder did not hold it.
    private(set) var lastFolderGrant: (folder: URL, sources: Set<URL>)?
    /// Whether the list goes on showing after the layout that follows a grant from it.
    private(set) var reopensMissingFolders = false

    var hasDocumentFolder: Bool { folderLease != nil }
    var readableFolders: [URL] { (folderLease.map { [$0.url] } ?? []) + otherFolderLeases.map(\.url) }

    func acquireDocumentFolderIfNeeded(_ document: URL?) -> FolderAccess.Lease? {
        guard folderLease == nil, let document else { return nil }
        return FolderAccess.shared.acquire(for: document)
    }

    func acquireAdditionalFoldersIfNeeded(_ document: URL?) -> Bool {
        guard otherFolderLeases.isEmpty, let document else { return false }
        otherFolderLeases = FolderAccess.shared.acquireOthers(for: document)
        return !otherFolderLeases.isEmpty
    }

    func replaceDocumentFolder(_ lease: FolderAccess.Lease) {
        folderLease?.close()
        folderLease = lease
    }

    func keep(_ access: [FolderAccess.Lease]) { fileAccess += access }

    func close() {
        folderLease?.close()
        folderLease = nil
        for lease in otherFolderLeases { lease.close() }
        otherFolderLeases = []
        for lease in fileAccess { lease.close() }
        fileAccess = []
    }

    func refreshMissingFolders(
        hasDocument: Bool, fileURL: @autoclosure () -> URL?, issues: @autoclosure () -> [PrintIssue]?,
        searchesUpward: @autoclosure () -> Bool
    ) {
        let rows: [MissingResourceFolder]
        if hasDocument, let fileURL = fileURL(), let issues = issues() {
            rows = MissingResourceFolders.rows(
                in: issues, documentURL: fileURL, permitted: readableFolders, searchesUpward: searchesUpward())
        } else {
            rows = []
        }
        if rows != missingFolders { missingFolders = rows }
    }

    /// The folder last allowed, when it did not hold a file of this row.
    func unfoundFolder(for row: MissingResourceFolder) -> String? {
        guard let grant = lastFolderGrant, row.sources.contains(where: grant.sources.contains) else { return nil }
        return grant.folder.lastPathComponent
    }

    func markGrant(folder: URL, files: [URL]) {
        lastFolderGrant = (folder, Set(files))
        reopensMissingFolders = true
    }

    func clearGrant() { lastFolderGrant = nil }
    func finishGrantReview() { reopensMissingFolders = false }

    func chooseFolder(
        in window: NSWindow, startingAt directory: URL, message: String? = nil,
        completion: @escaping @MainActor (URL?) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = directory
        if let message { panel.message = message }
        panel.prompt = String(localized: "Allow Access")
        panel.beginSheetModal(for: window) { response in
            completion(response == .OK ? panel.url : nil)
        }
    }

    func suggestedDirectory(_ folder: URL, for refused: [URL]) -> URL {
        // Open where one folder holds both the document and the files where they really are, links followed. Only
        // where the panel starts: what may be read is still checked when it is read.
        return refused.reduce(folder.resolvingSymlinksInPath()) {
            let shared = zip($0.pathComponents, $1.resolvingSymlinksInPath().deletingLastPathComponent().pathComponents)
                .prefix { $0 == $1 }.map(\.0)
            return URL(fileURLWithPath: NSString.path(withComponents: shared), isDirectory: true)
        }
    }

    func rememberAdditionalFolder(_ selected: URL, for fileURL: URL?) throws {
        try FolderAccess.shared.remember(selected, for: fileURL)
    }

    func rememberDocumentFolder(_ selected: URL, for fileURL: URL) throws -> FolderAccess.Lease {
        try FolderAccess.shared.remember(selected)
        guard let lease = FolderAccess.shared.acquire(for: fileURL) else {
            throw CocoaError(.fileReadNoPermission)
        }
        return lease
    }

    /// Returns a new primary lease for the caller to adopt; additional folders are adopted here.
    func grant(_ folder: URL, for fileURL: URL, lease: FolderAccess.Lease?) throws -> FolderAccess.Lease? {
        if LocalResourceAccess.contains(fileURL.deletingLastPathComponent(), in: folder) {
            guard let lease = lease ?? FolderAccess.shared.acquire(for: fileURL) else {
                throw CocoaError(.fileReadNoPermission)
            }
            return lease
        } else if let lease {
            // A debug grant adds to the others, so that several can stand together.
            for old in otherFolderLeases where old.url == lease.url { old.close() }
            otherFolderLeases.removeAll { $0.url == lease.url }
            otherFolderLeases.append(lease)
        } else {
            let saved = FolderAccess.shared.acquireOthers(for: fileURL)
            // Only a folder that can really be read counts as allowed.
            guard saved.contains(where: { LocalResourceAccess.contains(folder, in: $0.url) }) else {
                for lease in saved { lease.close() }
                throw CocoaError(.fileReadNoPermission)
            }
            for old in otherFolderLeases { old.close() }
            otherFolderLeases = saved
        }
        return nil
    }
}
