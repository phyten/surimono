import Darwin
import Foundation

/// Reads a file only if what actually opens lies under a root. Checking a path first and reading it afterwards leaves
/// a gap in which a file or any folder on the way can be replaced by a link; a checked descriptor cannot be replaced.
public enum ConfinedFile {
    public static let defaultMaximumSize = 1 << 31

    /// An explicitly opened document can live anywhere, but a pipe or device must never hold its window up.
    public static func read(_ url: URL) throws -> Data {
        let descriptor = try open(url)
        defer { Darwin.close(descriptor) }
        return try readRegular(descriptor, maximumSize: Int.max - 1, afterValidation: nil)
    }

    public static func read(
        _ url: URL, within root: String, maximumSize: Int = defaultMaximumSize,
        afterValidation: (() throws -> Void)? = nil
    ) throws -> Data {
        try readPermitted(
            url, within: root, maximumSize: maximumSize, permitsOpenedFile: { _ in true },
            afterValidation: afterValidation)
    }

    static func readPermitted(
        _ url: URL, within root: String, maximumSize: Int, permitsOpenedFile: (URL) -> Bool,
        afterValidation: (() throws -> Void)? = nil
    ) throws -> Data {
        let descriptor = try open(url)
        defer { Darwin.close(descriptor) }
        let opened = try openedPath(descriptor)
        guard opened.hasPrefix(root.hasSuffix("/") ? root : root + "/"),
            permitsOpenedFile(URL(fileURLWithPath: opened))
        else {
            throw CocoaError(.fileReadNoPermission)
        }
        return try readRegular(descriptor, maximumSize: maximumSize, afterValidation: afterValidation)
    }

    /// Whether a regular file is at `url` under one of the folders `roots`, without reading it. Nothing outside them
    /// is touched: the path is matched against each folder as written before any call reaches the file system, so a
    /// file elsewhere (a device, a FIFO) is never opened. Inside, the file is opened from the folder's own
    /// descriptor with `O_RESOLVE_BENEATH` (macOS 15 and later), so no link or `..` on the way can leave it, and
    /// only once `fstatat` has found no other kind of file there. The place and the kind are then read again from
    /// that one descriptor (`F_GETPATH`, `fstat`).
    public static func isRegularFile(_ url: URL, withinAny roots: [URL]) -> Bool {
        guard url.isFileURL else { return false }
        let candidate = url.standardizedFileURL.path
        for root in roots where root.isFileURL {
            let written = root.standardizedFileURL.path
            guard let canonical = try? canonicalPath(root) else { continue }
            let relative = [written, canonical].lazy.compactMap { folder -> String? in
                let prefix = folder.hasSuffix("/") ? folder : folder + "/"
                return candidate.hasPrefix(prefix) ? String(candidate.dropFirst(prefix.count)) : nil
            }.first
            guard let relative, !relative.isEmpty, !relative.split(separator: "/").contains("..") else { continue }
            return regularFile(relative, beneath: canonical)
        }
        return false
    }

    private static func regularFile(_ relative: String, beneath root: String) -> Bool {
        // The folder is opened once and checked to be the permitted one, so a folder swapped in after its path was
        // resolved cannot become the starting point.
        let folder = Darwin.open(root, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard folder >= 0 else { return false }
        defer { Darwin.close(folder) }
        guard (try? openedPath(folder)) == root else { return false }
        var info = stat()
        // A link is followed by the open below, which stays beneath the folder; anything else must be a file.
        guard Darwin.fstatat(folder, relative, &info, AT_SYMLINK_NOFOLLOW) == 0,
            [S_IFREG, S_IFLNK].contains(info.st_mode & S_IFMT)
        else { return false }
        let descriptor = Darwin.openat(folder, relative, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_RESOLVE_BENEATH)
        guard descriptor >= 0 else { return false }
        defer { Darwin.close(descriptor) }
        guard let opened = try? openedPath(descriptor), opened.hasPrefix(root.hasSuffix("/") ? root : root + "/"),
            Darwin.fstat(descriptor, &info) == 0
        else { return false }
        return (info.st_mode & S_IFMT) == S_IFREG
    }

    private static func readRegular(
        _ descriptor: Int32, maximumSize: Int, afterValidation: (() throws -> Void)?
    ) throws -> Data {
        var info = stat()
        guard Darwin.fstat(descriptor, &info) == 0 else { throw posixError() }
        guard (info.st_mode & S_IFMT) == S_IFREG, info.st_size >= 0, info.st_size <= maximumSize else {
            throw CocoaError(.fileReadNoPermission)
        }
        try afterValidation?()
        return try readBytes(descriptor, size: Int(info.st_size), maximumSize: maximumSize)
    }

    /// Nonblocking, so that fstat can reject a FIFO without waiting for a writer.
    public static func open(_ url: URL) throws -> Int32 {
        let descriptor = url.withUnsafeFileSystemRepresentation { path in
            path.map { Darwin.open($0, O_RDONLY | O_CLOEXEC | O_NONBLOCK) } ?? -1
        }
        guard descriptor >= 0 else { throw posixError() }
        return descriptor
    }

    /// Whether each part of `relative` below `root` is there and none is a symbolic link, asked part by part with
    /// `lstat`, which follows no link: so nothing outside `root` is looked at. `root` itself may be reached through a
    /// link, as the reader chose it.
    public static func hasNoLinks(_ relative: [String], below root: URL) -> Bool {
        var path = root.path
        for part in relative {
            guard !part.isEmpty, part != ".", part != "..", !part.contains("/") else { return false }
            path = (path as NSString).appendingPathComponent(part)
            var info = stat()
            guard Darwin.lstat(path, &info) == 0, info.st_mode & S_IFMT != S_IFLNK else { return false }
        }
        return true
    }

    public static func canonicalPath(_ url: URL) throws -> String {
        try url.withUnsafeFileSystemRepresentation { path in
            guard let path, let resolved = Darwin.realpath(path, nil) else { throw posixError() }
            defer { Darwin.free(resolved) }
            return String(cString: resolved)
        }
    }

    public static func openedPath(_ descriptor: Int32) throws -> String {
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard Darwin.fcntl(descriptor, F_GETPATH, &path) == 0 else { throw posixError() }
        return try path.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress, let path = String(validatingCString: base) else {
                throw CocoaError(.fileReadNoPermission)
            }
            return path
        }
    }

    public static func readBytes(_ descriptor: Int32, size: Int, maximumSize: Int) throws -> Data {
        var data = Data()
        data.reserveCapacity(size)
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            try PreviewConversion.check()
            // A file can grow after fstat, so enforce the limit while reading as well.
            let count = Darwin.read(descriptor, &buffer, min(buffer.count, maximumSize - data.count + 1))
            if count < 0 {
                if errno == EINTR { continue }
                throw posixError()
            }
            if count == 0 { return data }
            guard count <= maximumSize - data.count else { throw CocoaError(.fileReadTooLarge) }
            data.append(contentsOf: buffer.prefix(count))
        }
    }

    public static func posixError() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
