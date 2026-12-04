import Foundation

/// Source positions for an ordinary, two-sided unified diff. Metadata does not modify the source text.
struct UnifiedDiff {
    struct Row: Equatable {
        let old: Int?
        let new: Int?
    }

    struct Section: Equatable {
        /// One-based position in the patch, not in either version of the target file.
        let line: Int
        let level: Int
        let title: String
    }

    let rows: [Int: Row]
    let sections: [Section]

    private struct Side {
        var next: Int
        var remaining: Int

        init?(start: Substring, count: Substring?) {
            guard let start = Int(start), let count = Int(count ?? "1"),
                start >= 0, count >= 0, count == 0 || start > 0,
                count == 0 || !start.addingReportingOverflow(count - 1).overflow
            else { return nil }
            next = start
            remaining = count
        }

        mutating func take() -> Int? {
            guard remaining > 0 else { return nil }
            let result = next
            remaining -= 1
            if remaining > 0 { next += 1 }
            return result
        }
    }

    init(_ source: String, collectsRows: Bool = true) {
        guard source.utf8.count <= 8 << 20 else {
            rows = [:]
            sections = []
            return
        }
        var rows: [Int: Row] = [:]
        var sections: [Section] = []
        var sides: (old: Side, new: Side)?
        var original: (line: Int, path: String)?
        var gitHeader: Section?
        var keepsRows = collectsRows
        let text = TextDecoding.normalizeNewlines(source)
        var position = 0
        func finishGitHeader() {
            if let gitHeader, sections.count < 4096 { sections.append(gitHeader) }
            gitHeader = nil
        }
        Self.forEachPatchLine(text) { line, stop in
            position += 1
            if position.isMultiple(of: 1024), Task.isCancelled {
                stop = true
                return
            }
            if line.hasPrefix("diff --git ") {
                finishGitHeader()
                sides = nil
                original = nil
                let path = Self.gitDestination(in: line)
                gitHeader = Section(line: position, level: 1, title: path)
                return
            }
            if line.hasPrefix("@@") {
                sides = nil
                finishGitHeader()
                // The unbounded suffix is a display caption, not part of the range grammar.
                let range = line.prefix(192)
                guard let header = range.prefixMatch(of: /^@@ -([0-9]+)(?:,([0-9]+))? \+([0-9]+)(?:,([0-9]+))? @@/),
                    header.0.endIndex == line.endIndex || line[header.0.endIndex].isWhitespace,
                    let old = Side(start: header.1, count: header.2),
                    let new = Side(start: header.3, count: header.4)
                else { return }
                sides = (old, new)
                if sections.count < 4096 {
                    sections.append(.init(line: position, level: 2, title: String(line.prefix(256))))
                }
                return
            }
            if var current = sides, current.old.remaining > 0 || current.new.remaining > 0 {
                if line.hasPrefix("\\ ") { return }
                let row: Row
                switch line.utf8.first {
                case 32 where current.old.remaining > 0 && current.new.remaining > 0,
                    nil where current.old.remaining > 0 && current.new.remaining > 0:
                    row = .init(old: current.old.take(), new: current.new.take())
                case 45 where current.old.remaining > 0:
                    row = .init(old: current.old.take(), new: nil)
                case 43 where current.new.remaining > 0:
                    row = .init(old: nil, new: current.new.take())
                default:
                    sides = nil
                    return
                }
                if keepsRows {
                    if rows.count < 64_000 {
                        rows[position] = row
                    } else {
                        // A dense patch still reads in full with ordinary numbering and a bounded outline.
                        rows = [:]
                        keepsRows = false
                    }
                }
                sides = current
                return
            }
            if line.hasPrefix("rename to "), let header = gitHeader {
                gitHeader = Section(line: header.line, level: 1, title: String(line.dropFirst(10).prefix(512)))
            } else if line.hasPrefix("--- ") {
                original = (position, Self.displayPath(line.dropFirst(4)))
            } else if line.hasPrefix("+++ "), let oldHeader = original, oldHeader.line + 1 == position {
                let newPath = Self.displayPath(line.dropFirst(4))
                let path = newPath == "/dev/null" ? oldHeader.path : newPath
                if !path.isEmpty, sections.count < 4096 {
                    sections.append(.init(line: gitHeader?.line ?? oldHeader.line, level: 1, title: path))
                }
                original = nil
                gitHeader = nil
            }
        }
        finishGitHeader()
        self.rows = rows
        self.sections = sections
    }

    /// Match the line breaks of the source paper. Unicode paragraph separators inside
    /// a changed string are source characters, not separators in the patch protocol.
    private static func forEachPatchLine(_ text: String, visit: (String, inout Bool) -> Void) {
        let bytes = text.utf8
        var start = bytes.startIndex
        var stop = false
        while start < bytes.endIndex, !stop {
            let end = bytes[start...].firstIndex(of: 10) ?? bytes.endIndex
            visit(String(decoding: bytes[start..<end], as: UTF8.self), &stop)
            start = end == bytes.endIndex ? end : bytes.index(after: end)
        }
    }

    private static func gitDestination(in line: String) -> String {
        let payload = line.dropFirst("diff --git ".count)
        let bytes = payload.utf8
        // Metadata-only changes ordinarily show the same path on both sides. Match the two complete
        // halves; a space plus "b/" can itself be part of the path, so it is not a safe delimiter.
        if bytes.count % 2 == 1 {
            let middle = bytes.index(bytes.startIndex, offsetBy: bytes.count / 2)
            if bytes[middle] == 32 {
                let left = bytes[..<middle]
                let right = bytes[bytes.index(after: middle)...]
                if left.starts(with: [97, 47]), right.starts(with: [98, 47]),
                    left.dropFirst(2).elementsEqual(right.dropFirst(2))
                {
                    return String(String(decoding: right.dropFirst(2), as: UTF8.self).prefix(512))
                }
                if left.starts(with: [34, 97, 47]), right.starts(with: [34, 98, 47]),
                    left.last == 34, right.last == 34,
                    left.dropFirst(3).elementsEqual(right.dropFirst(3))
                {
                    return String(String(decoding: right.dropFirst(3).dropLast(), as: UTF8.self).prefix(512))
                }
            }
        }
        // Without an unambiguous destination, keep the written header instead of guessing a path.
        return String(payload.prefix(512))
    }

    private static func displayPath(_ field: Substring) -> String {
        let name = field.prefix { $0 != "\t" }.trimmingCharacters(in: .whitespaces)
        let relative = name.hasPrefix("a/") || name.hasPrefix("b/") ? String(name.dropFirst(2)) : name
        return String(relative.prefix(512))
    }
}

/// Outline rows include file parents that are not stops when stepping through changes.
public enum DiffChangeNavigation {
    public static func next(in entries: [OutlineEntry], from index: Int?, forward: Bool) -> Int? {
        func isStop(_ candidate: Int) -> Bool {
            let entry = entries[candidate]
            return entry.level == 2 && entry.pageIndex != nil && entry.topFraction != nil
        }
        if forward {
            return entries.indices.first { $0 > (index ?? -1) && isStop($0) }
        }
        guard let index else { return nil }
        return entries.indices.reversed().first { $0 < index && isStop($0) }
    }
}
