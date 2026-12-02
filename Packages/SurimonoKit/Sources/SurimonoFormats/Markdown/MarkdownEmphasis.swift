import Foundation
import Markdown

enum MarkdownEmphasis {
    /// swift-markdown discards a Text node's range when its string is replaced. The paragraph and child index
    /// survive; keep the source start for readers that distinguish a literal colon from an escaped one.
    typealias TextStarts = [SourceLocation: [Int: SourceLocation]]

    /// Parse normally first: only the positions of prose beside a delimiter may change its flanking. cmark still
    /// decides nesting, the rule of three, and the distinction between emphasis and strong emphasis.
    static func document(lines: inout [String], relaxed: Bool, textStarts: inout TextStarts) -> Document {
        let source = lines.joined(separator: "\n")
        let original = MarkdownNesting.document(parsing: source, options: [.disableSmartOpts])
        guard relaxed else { return original }
        var candidates = Set<Int>()
        for (index, line) in lines.enumerated() {
            if (line.utf8.contains(42) || line.utf8.contains(95)) && line.contains(where: CJKEmphasis.isBoundary) {
                candidates.insert(index)
            }
        }
        guard !candidates.isEmpty else { return original }

        let positions = Positions(original, lines: lines, candidates: candidates)
        guard positions.hasLiteralMarkers else { return original }
        let bytes = Array(source.utf8)
        func edits(for allowed: Set<Int>?) -> Edits {
            var edits = Edits()
            for (line, ranges) in positions.prose {
                edits.read(
                    lines[line], at: positions.starts[line], prose: ranges, positions: positions, allowed: allowed)
            }
            for link in positions.links {
                edits.keepReference(bytes[link.range], destination: link.destination, title: link.title)
            }
            return edits
        }
        func parse(_ edits: Edits) -> (Document, [String])? {
            guard !edits.replacements.isEmpty else { return nil }
            let rewritten = edits.applying(to: bytes)
            guard MarkdownNesting.isShallow(rewritten), !PreviewConversion.expired else { return nil }
            return (Document(parsing: rewritten, options: [.disableSmartOpts]), rewritten.components(separatedBy: "\n"))
        }
        var chosen = edits(for: nil)
        guard var (parsed, rewritten) = parse(chosen) else { return original }
        let proposed = Positions(parsed, lines: rewritten, candidates: [])
        let allowed = Pair.additions(from: positions.pairs, to: proposed.pairs)
        guard !allowed.isEmpty else { return original }
        // A character may flank two runs. Check the actual parse when combining the accepted edits:
        // an edit for one run must not undo a separate, already valid pair on its other side.
        let retained = positions.pairs.filter { !allowed.contains($0.opener) }
        let expected = Pair.counts(retained + proposed.pairs.filter { allowed.contains($0.opener) })
        if !chosen.editedRuns.isSubset(of: allowed) || Pair.counts(proposed.pairs) != expected {
            chosen = edits(for: allowed)
            guard let final = parse(chosen) else { return original }
            (parsed, rewritten) = final
            let combined = Positions(parsed, lines: rewritten, candidates: [])
            guard Pair.counts(combined.pairs) == expected else { return original }
        }
        lines = rewritten
        guard !chosen.guards.isEmpty || !chosen.targets.isEmpty else { return parsed }
        return chosen.restored(parsed, textStarts: &textStarts) as? Document ?? parsed
    }

    /// cmark reports inline columns relative to the first line of a paragraph. After a line break the
    /// quote prefix or list indent can change, including on lazy continuations. Align the first inline
    /// on that line with the manuscript before using any of its columns.
    private struct Positions {
        var starts = [0]
        var runs: [Int: Int] = [:]
        var prose: [Int: [Range<Int>]] = [:]
        var links: [(range: Range<Int>, destination: String, title: String?)] = []
        var pairs: [Pair] = []
        var crossingHTML = Set<Int>()
        var hasLiteralMarkers = false

        init(_ document: Document, lines: [String], candidates: Set<Int>) {
            for line in lines { starts.append(starts[starts.count - 1] + line.utf8.count + 1) }
            var marks: [(start: Int, end: Int, width: Int, crossesHTML: Bool)] = []
            var shifts: [Int: Int] = [:]
            var continuation = false
            var blockIndent = 0
            var html: [(name: String, id: Int)] = []
            var element = 0
            func offset(_ location: SourceLocation) -> Int? {
                let line = location.line - 1
                guard lines.indices.contains(line) else { return nil }
                let byte = starts[line] + location.column - 1 + (shifts[line] ?? 0)
                return (starts[line]..<starts[line + 1]).contains(byte) ? byte : nil
            }
            func visit(_ node: any Markup, quotes: Int) {
                if node is BlockMarkup {
                    continuation = false
                    html.removeAll(keepingCapacity: true)
                }
                if node is Paragraph || node is Heading { blockIndent = (node.range?.lowerBound.column ?? 1) - 1 }
                if node is SoftBreak || node is LineBreak {
                    continuation = true
                    return
                }
                if continuation, let start = node.range?.lowerBound, lines.indices.contains(start.line - 1) {
                    let bytes = lines[start.line - 1].utf8
                    var prefix = bytes.drop(while: { $0 == 32 || $0 == 9 })
                    for _ in 0..<quotes where prefix.first == 62 {
                        prefix = prefix.dropFirst().drop(while: { $0 == 32 || $0 == 9 })
                    }
                    shifts[start.line - 1] =
                        bytes.distance(from: bytes.startIndex, to: prefix.startIndex) + 1 - start.column
                    continuation = false
                }
                // A code span can consume the newline itself. cmark reports its end without the
                // block indent, then adds that indent again for following text.
                if node is InlineCode, let range = node.range, range.lowerBound.line < range.upperBound.line,
                    let start = offset(range.lowerBound), lines.indices.contains(range.upperBound.line - 1)
                {
                    let first = range.lowerBound.line - 1
                    let last = range.upperBound.line - 1
                    let ticks = lines[first].utf8.dropFirst(start - starts[first]).prefix(while: { $0 == 96 }).count
                    if ticks > 0, let end = Self.closingBackticks(in: lines[last], count: ticks) {
                        shifts[last] = end - (range.upperBound.column - 1 + blockIndent)
                    }
                }
                if let inline = node as? InlineHTML {
                    for case .tag(let tag) in HTMLScanner.tokens(inline.rawHTML) {
                        if tag.isClosing {
                            if tag.name == html.last?.name { html.removeLast() }
                        } else if !tag.isSelfClosing && !CJKEmphasis.voidElements.contains(tag.name) {
                            element += 1
                            html.append((tag.name, element))
                        }
                    }
                    return
                }
                let scope = html.last?.id
                for child in node.children { visit(child, quotes: quotes + (node is BlockQuote ? 1 : 0)) }
                guard let range = node.range, let start = offset(range.lowerBound), let end = offset(range.upperBound),
                    start < end
                else { return }
                if node is Emphasis || node is Strong {
                    marks.append((start, end - 1, node is Strong ? 2 : 1, scope != html.last?.id))
                }
                guard scope == nil else { return }
                let line = range.lowerBound.line - 1
                if let text = node as? Text, range.lowerBound.line == range.upperBound.line, candidates.contains(line) {
                    if !hasLiteralMarkers {
                        hasLiteralMarkers = text.string.utf8.contains(42) || text.string.utf8.contains(95)
                    }
                    prose[line, default: []].append(start..<end)
                } else if let link = node as? Link {
                    links.append((start..<end, link.destination ?? "", link.title))
                } else if let image = node as? Image {
                    links.append((start..<end, image.source ?? "", image.title))
                }
            }
            visit(document, quotes: 0)

            // Edits preserve the order of delimiter runs. Index only the endpoints cmark used and
            // candidate run starts; a million literal stars in code must not allocate a million keys.
            let endpoints = Set(marks.map(\.start)).union(marks.map(\.end))
            var number = 0
            for (line, text) in lines.enumerated() {
                var previous: UInt8 = 0
                let candidate = candidates.contains(line)
                for (offset, byte) in text.utf8.enumerated() {
                    if byte == 42 || byte == 95 {
                        if byte != previous { number += 1 }
                        let position = starts[line] + offset
                        if (candidate && byte != previous) || endpoints.contains(position) { runs[position] = number }
                    }
                    previous = byte
                }
            }
            for mark in marks {
                guard let opener = runs[mark.start], let closer = runs[mark.end] else { continue }
                if mark.crossesHTML {
                    crossingHTML.insert(opener)
                    crossingHTML.insert(closer)
                } else {
                    pairs.append(Pair(opener: opener, closer: closer, width: mark.width))
                }
            }
        }

        private static func closingBackticks(in line: String, count: Int) -> Int? {
            var length = 0
            for (i, byte) in line.utf8.enumerated() {
                if byte == 96 {
                    length += 1
                } else {
                    if length == count { return i }
                    length = 0
                }
            }
            return length == count ? line.utf8.count : nil
        }
    }

    private struct Pair: Hashable {
        var opener: Int
        var closer: Int
        var width: Int

        static func counts(_ pairs: [Self]) -> [Self: Int] {
            pairs.reduce(into: [:]) { $0[$1, default: 0] += 1 }
        }

        /// A sequence of adjacent quoted phrases can make cmark pair the closing run of one with the
        /// opening run of the next. Compare both trees by delimiter run (their order never changes).
        /// Change a connected set of pairs only when it consumes additional literal markers and every
        /// marker already in use is still accounted for. Independent, valid pairs keep their spelling.
        static func additions(from original: [Self], to proposed: [Self]) -> Set<Int> {
            var neighbors: [Int: [Int]] = [:]
            var delta: [Int: Int] = [:]
            for (pairs, sign) in [(original, -1), (proposed, 1)] {
                for pair in pairs {
                    neighbors[pair.opener, default: []].append(pair.closer)
                    neighbors[pair.closer, default: []].append(pair.opener)
                    delta[pair.opener, default: 0] += sign * pair.width
                    delta[pair.closer, default: 0] += sign * pair.width
                }
            }
            var seen = Set<Int>()
            var changed = Set<Int>()
            for (start, gain) in delta where gain > 0 && seen.insert(start).inserted {
                var group = [start]
                var index = 0
                var preservesAll = true
                while index < group.count {
                    let run = group[index]
                    if delta[run, default: 0] < 0 { preservesAll = false }
                    for other in neighbors[run, default: []] where seen.insert(other).inserted { group.append(other) }
                    index += 1
                }
                if preservesAll { changed.formUnion(group) }
            }
            return changed
        }
    }

    private struct Edits {
        // A letter on the inside gives a punctuation mark a direction. A delimiter between two punctuation
        // marks could otherwise close an earlier opener, even one inside an HTML element.
        let guardWord = "q" + UUID().uuidString.replacingOccurrences(of: "-", with: "") + "z"
        var targets: [String: (destination: String, title: String?)] = [:]
        var guards = Set<Int>()
        var editedRuns = Set<Int>()
        var replacements: [Int: (end: Int, text: String)] = [:]

        mutating func read(_ line: String, at base: Int, prose: [Range<Int>], positions: Positions, allowed: Set<Int>?)
        {
            let chars = Array(line)
            let literal = CJKEmphasis.literalDelimiters(chars, markers: ["*", "_"])
            let addresses = MarkdownConverter.autolinkMatches(line).map(\.range)
            var offsets = [base]
            for c in chars { offsets.append(offsets[offsets.count - 1] + String(c).utf8.count) }
            var utf16 = 0
            var i = 0
            var span = 0
            var address = 0
            func isProse(_ position: Int) -> Bool {
                while span < prose.count, prose[span].upperBound <= offsets[position] { span += 1 }
                return span < prose.count && prose[span].contains(offsets[position])
            }
            // A numeric reference decodes to exactly the same scalar. Its leading ampersand or trailing
            // semicolon supplies the outside punctuation boundary, without adding a character to the text.
            func reference(at position: Int) -> String {
                var start = position
                while start > 0, chars[start - 1] == "\\" { start -= 1 }
                // The original backslash is literal before CJK, but would escape a reference's ampersand.
                let escape = (position - start).isMultiple(of: 2) ? "" : "\\"
                return escape + chars[position].unicodeScalars.map { "&#\($0.value);" }.joined()
            }
            while i < chars.count {
                let marker = chars[i]
                guard marker == "*" || marker == "_" else {
                    utf16 += String(marker).utf16.count
                    i += 1
                    continue
                }
                let start = i
                while i < chars.count, chars[i] == marker { i += 1 }
                let markerOffset = utf16
                utf16 += i - start
                while address < addresses.count, NSMaxRange(addresses[address]) <= markerOffset { address += 1 }
                guard start > 0, i < chars.count, !literal.contains(start),
                    let run = positions.runs[offsets[start]], allowed?.contains(run) != false,
                    address == addresses.count || !NSLocationInRange(markerOffset, addresses[address])
                else { continue }
                let before = chars[start - 1]
                let after = chars[i]
                let punctBefore = before.isPunctuation || before.isSymbol
                let punctAfter = after.isPunctuation || after.isSymbol
                if isProse(start - 1), CJKEmphasis.isBoundary(before), punctAfter {
                    editedRuns.insert(run)
                    replacements[offsets[start - 1]] = (offsets[start], reference(at: start - 1))
                    if positions.crossingHTML.contains(run), !punctBefore && punctAfter { guards.insert(offsets[i]) }
                }
                if isProse(i), CJKEmphasis.isBoundary(after), punctBefore {
                    editedRuns.insert(run)
                    replacements[offsets[i]] = (offsets[i + 1], reference(at: i))
                    if positions.crossingHTML.contains(run), !punctAfter && punctBefore {
                        guards.insert(offsets[start])
                    }
                }
            }
        }

        /// In a shortcut or collapsed reference the visible prose also names the definition. Keep cmark's
        /// resolved target when its label changes, including when the label crosses lines or quote markers.
        mutating func keepReference(_ bytes: ArraySlice<UInt8>, destination: String, title: String?) {
            let raw = bytes.drop(while: { $0 == 33 })
            guard raw.first == 91, raw.last == 93 else { return }
            var escaped = false
            var changed = false
            for j in raw.indices.dropFirst() {
                if replacements[j] != nil { changed = true }
                if escaped {
                    escaped = false
                    continue
                }
                if raw[j] == 92 {
                    escaped = true
                    continue
                }
                guard raw[j] == 93 else { continue }
                let rest = raw[(j + 1)...]
                guard changed, rest.isEmpty || rest.elementsEqual([91, 93]) else { return }
                // A short key also bounds the temporary text when many references share one long destination.
                let key = guardWord + String(targets.count)
                targets[key] = (destination, title)
                replacements[j] = (raw.endIndex, "](\(key))")
                return
            }
        }

        func applying(to bytes: [UInt8]) -> String {
            var output: [UInt8] = []
            var i = 0
            while i < bytes.count {
                if guards.contains(i) { output.append(contentsOf: guardWord.utf8) }
                if let edit = replacements[i] {
                    output.append(contentsOf: edit.text.utf8)
                    i = edit.end
                } else {
                    output.append(bytes[i])
                    i += 1
                }
            }
            return String(decoding: output, as: UTF8.self)
        }

        /// Remove the parser-only letters before titles, anchors, alt text or rendering see the tree. Rebuild
        /// a changed parent once, detached: replacing each leaf through its parent would repeatedly copy its siblings.
        func restored(_ node: any Markup, textStarts: inout TextStarts) -> (any Markup)? {
            if let text = node as? Text, text.string.contains(guardWord) {
                if text.string.hasPrefix(":"), let parent = text.parent?.range?.lowerBound,
                    let start = text.range?.lowerBound
                {
                    textStarts[parent, default: [:]][text.indexInParent] = start
                }
                return Text(text.string.replacingOccurrences(of: guardWord, with: ""))
            }
            var children: [any Markup] = []
            var changed = false
            for child in node.children {
                if let replacement = restored(child, textStarts: &textStarts) {
                    children.append(replacement)
                    changed = true
                } else {
                    children.append(child)
                }
            }
            let updated = changed ? node.detachedFromParent.withUncheckedChildren(children) : node.detachedFromParent
            if var link = updated as? Link, let key = link.destination, let target = targets[key] {
                link.destination = target.destination
                link.title = target.title
                return link
            }
            if var image = updated as? Image, let key = image.source, let target = targets[key] {
                image.source = target.destination
                image.title = target.title
                return image
            }
            return changed ? updated : nil
        }
    }
}
