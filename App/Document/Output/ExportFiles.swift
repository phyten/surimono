import Darwin
import Foundation

enum ExportFiles {
    typealias StagePage = (String, Data) throws -> Void

    enum PublicationError: LocalizedError {
        case exclusiveRenameUnavailable

        var errorDescription: String? {
            String(localized: "This location cannot safely publish a folder of PNG files. Choose a different folder.")
        }
    }

    /// Stage below the chosen folder. Publish by exclusive rename when the destination supports it.
    static func publishPNGFolder(
        in parent: URL, name: String, canPublish: (URL) -> Bool,
        renameExclusively: (URL, URL) -> Int32 = { source, target in
            renamex_np(source.path, target.path, UInt32(RENAME_EXCL)) == 0 ? 0 : errno
        },
        populate: (StagePage) async throws -> Void
    ) async throws -> URL {
        guard canPublish(parent) else { throw CocoaError(.fileWriteNoPermission) }
        let stagingURL = parent.appendingPathComponent(".surimono-export-" + UUID().uuidString, isDirectory: true)
        // The previous export folder used this same mode. Renaming preserves it.
        guard Darwin.mkdir(stagingURL.path, 0o700) == 0 else { throw posixError(errno) }
        var stage: PageDirectory
        do {
            stage = try PageDirectory(stagingURL)
        } catch {
            // The directory is still empty; never remove it recursively.
            _ = rmdir(stagingURL.path)
            throw error
        }
        var moved = false
        defer {
            stage.closeDirectory()
            if !moved { stage.rollback() }
        }
        try await populate { filename, data in try stage.write(filename, data) }
        try Task.checkCancellation()
        guard canPublish(parent) else { throw CocoaError(.fileWriteNoPermission) }
        // Some filesystems refuse to rename a directory while a descriptor for it is open.
        stage.closeDirectory()

        let name = name.isEmpty || name == "." || name == ".." ? "Document" : name
        for suffix in 1...10_000 {
            let folder = parent.appendingPathComponent(suffix == 1 ? name : "\(name) \(suffix)", isDirectory: true)
            guard canPublish(folder) else { continue }
            guard stage.isIntact else { throw CocoaError(.fileWriteUnknown) }
            try Task.checkCancellation()
            switch renameExclusively(stagingURL, folder) {
            case 0:
                moved = true
                return folder
            case EEXIST: continue
            case ENOTSUP, EXDEV:
                // Do not create a public folder that could later need rollback while it is shared.
                throw PublicationError.exclusiveRenameUnavailable
            case let code: throw posixError(code)
            }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    private struct PageDirectory {
        struct Page {
            let name: String
            let identity: stat
        }

        let url: URL
        private var fd: Int32
        let identity: stat
        private(set) var pages: [Page] = []

        init(_ url: URL) throws {
            self.url = url
            fd = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { throw posixError(errno) }
            var identity = stat()
            if fstat(fd, &identity) != 0 {
                let code = errno
                _ = close(fd)
                throw posixError(code)
            }
            self.identity = identity
        }

        mutating func closeDirectory() {
            if fd >= 0 {
                _ = Darwin.close(fd)
                fd = -1
            }
        }

        var stillAtURL: Bool {
            var current = stat()
            return lstat(url.path, &current) == 0 && sameFile(identity, current)
        }

        var isIntact: Bool {
            guard stillAtURL,
                let names = try? FileManager.default.contentsOfDirectory(atPath: url.path),
                Set(names) == Set(pages.map(\.name))
            else { return false }
            return pages.allSatisfy { matches($0) } && stillAtURL
        }

        private func matches(_ page: Page, in directory: Int32? = nil) -> Bool {
            var current = stat()
            let result =
                if let directory { fstatat(directory, page.name, &current, AT_SYMLINK_NOFOLLOW) } else {
                    lstat(url.appendingPathComponent(page.name).path, &current)
                }
            return result == 0 && sameFile(page.identity, current)
                && page.identity.st_size == current.st_size
                && page.identity.st_mtimespec.tv_sec == current.st_mtimespec.tv_sec
                && page.identity.st_mtimespec.tv_nsec == current.st_mtimespec.tv_nsec
        }

        mutating func write(_ name: String, _ data: Data) throws {
            guard !name.isEmpty, name != ".", name != "..", !name.contains("/") else {
                throw CocoaError(.fileWriteInvalidFileName)
            }
            let output = openat(fd, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o666)
            guard output >= 0 else { throw posixError(errno) }
            let handle = FileHandle(fileDescriptor: output, closeOnDealloc: true)
            var identity = stat()
            guard fstat(output, &identity) == 0 else { throw posixError(errno) }
            // Record the descriptor's final state even after a partial write, before FileHandle closes it.
            do {
                try handle.write(contentsOf: data)
            } catch {
                if fstat(output, &identity) == 0 { pages.append(Page(name: name, identity: identity)) }
                throw error
            }
            guard fstat(output, &identity) == 0 else { throw posixError(errno) }
            pages.append(Page(name: name, identity: identity))
            try handle.close()
            // Remote and coarse-timestamp filesystems can finalize metadata on close.
            var finished = stat()
            guard fstatat(fd, name, &finished, AT_SYMLINK_NOFOLLOW) == 0,
                sameFile(identity, finished), identity.st_size == finished.st_size
            else { throw CocoaError(.fileWriteUnknown) }
            pages[pages.count - 1] = Page(name: name, identity: finished)
        }

        /// Clean only our private stage. If someone has interfered, leave the entire stage alone.
        func rollback() {
            guard isIntact else { return }
            let directory = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard directory >= 0 else { return }
            let cleaned: Bool = {
                defer { _ = Darwin.close(directory) }
                var current = stat()
                guard fstat(directory, &current) == 0, sameFile(identity, current) else { return false }
                for page in pages {
                    guard matches(page, in: directory), unlinkat(directory, page.name, 0) == 0 else { return false }
                }
                return true
            }()
            if cleaned && stillAtURL { _ = rmdir(url.path) }
        }

        private func sameFile(_ lhs: stat, _ rhs: stat) -> Bool {
            lhs.st_dev == rhs.st_dev && lhs.st_ino == rhs.st_ino
        }
    }

    private static func posixError(_ code: Int32) -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }

    static func pageName(_ name: String, index: Int, count: Int) -> String {
        let digits = max(2, String(count).count)
        return name + "-" + String(format: "%0*d", digits, index + 1) + ".png"
    }
}
