import Darwin
import Foundation

enum SourceLocationPath {
    nonisolated static func absolute(_ url: URL) -> String? {
        let path = url.path
        guard url.isFileURL, path.hasPrefix("/"),
            path.unicodeScalars.allSatisfy({
                !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0)
            })
        else { return nil }
        return path
    }

    /// Find the nearest worktree by its on-disk marker, without launching Git or following the marker's contents.
    /// With restricted folder access the relative action may be unavailable; absolute and name-only copies still work.
    nonisolated static func gitRelative(_ url: URL) -> String? {
        guard absolute(url) != nil, !url.hasDirectoryPath else { return nil }
        var directory = url.standardizedFileURL.deletingLastPathComponent()
        var components = [url.lastPathComponent]
        for _ in 0..<64 {
            if hasGitMarker(at: directory) { return components.reversed().joined(separator: "/") }
            guard directory.path != "/" else { return nil }
            let parent = directory.deletingLastPathComponent()
            guard parent.path != directory.path, !directory.lastPathComponent.isEmpty else { return nil }
            components.append(directory.lastPathComponent)
            directory = parent
        }
        return nil
    }

    nonisolated private static func hasGitMarker(at directory: URL) -> Bool {
        let marker = directory.appendingPathComponent(".git")
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let info = try? marker.resourceValues(forKeys: keys), info.isSymbolicLink == false else { return false }
        if info.isDirectory == true {
            let head = marker.appendingPathComponent("HEAD")
            return (try? head.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
        guard info.isRegularFile == true, let size = info.fileSize, (8...4096).contains(size) else { return false }
        // Do not follow a substituted symlink or wait for a pipe if the marker changes after the metadata check.
        let descriptor = marker.withUnsafeFileSystemRepresentation { path in
            path.map { open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) } ?? -1
        }
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        var status = stat()
        guard fstat(descriptor, &status) == 0, status.st_mode & S_IFMT == S_IFREG,
            (8...4096).contains(status.st_size)
        else { return false }
        var bytes = [UInt8](repeating: 0, count: Int(status.st_size))
        let count = bytes.withUnsafeMutableBytes { read(descriptor, $0.baseAddress, $0.count) }
        guard count == bytes.count, let header = String(bytes: bytes, encoding: .utf8),
            let line = header.split(whereSeparator: \.isNewline).first, line.hasPrefix("gitdir: ")
        else { return false }
        return !line.dropFirst(8).trimmingCharacters(in: .whitespaces).isEmpty
    }
}
