import Foundation

enum CJKEmphasis {
    static func isBoundary(_ character: Character) -> Bool {
        if MarkdownConverter.isWide(character) { return !character.isWhitespace }
        guard let scalar = character.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x1100...0x11FF, 0x3130...0x318F, 0xA960...0xA97F, 0xAC00...0xD7FF, 0xFF66...0xFFDC, 0x1AFF0...0x1AFFF,
            0x1B000...0x1B16F:
            return true
        default: return false
        }
    }

    /// Only relax prose. Within a path or address even a full-width character belongs to the name.
    /// Work a word at a time so a long word containing many delimiters is examined only once.
    static func literalDelimiters(_ characters: [Character], markers: Set<Character>) -> Set<Int> {
        delimiters(characters, markers: markers, allowLeadingItalic: false).literal
    }

    struct Delimiters {
        /// These marks cannot use a relaxed CJK boundary.
        var literal = Set<Int>()
        /// These slashes cannot delimit italics even at an ordinary Org boundary.
        var literalSlashes = Set<Int>()
    }

    static func delimiters(_ characters: [Character], markers: Set<Character>, allowLeadingItalic: Bool) -> Delimiters {
        var result = Delimiters()
        var previousPath: Range<Int>?
        var start = 0
        var slashes = 0
        for i in 0...characters.count {
            if i < characters.count {
                let c = characters[i]
                if markers.contains(c), !slashes.isMultiple(of: 2) {
                    result.literal.insert(i)
                    if c == "/" { result.literalSlashes.insert(i) }
                }
                slashes = c == "\\" ? slashes + 1 : 0
                if !c.isWhitespace, !"[]()<>\"（）、。".contains(c) { continue }
            }
            let word = characters[start..<i]
            start = i + 1
            guard word.contains(where: markers.contains) else { continue }
            let address = isAddress(word)
            guard address || isPath(word, allowLeadingItalic: allowLeadingItalic) else { continue }
            for j in word.indices where markers.contains(word[j]) { result.literal.insert(j) }
            guard allowLeadingItalic else { continue }
            // Sentence punctuation can follow a closing slash. A dot inside a component is part of the path.
            let last = word.lastIndex { $0 == "/" || !$0.isPunctuation } ?? (i - 1)
            for j in word.indices where word[j] == "/" && (address || (j != word.startIndex && j != last)) {
                result.literalSlashes.insert(j)
            }
            // Only the edges of an isolated path-like word can be ordinary Org italic delimiters.
            // Across adjacent absolute paths, even their edges belong to the paths themselves.
            if !address, word.first == "/" {
                let path = word.startIndex..<(last + 1)
                if let previousPath, characters[previousPath.upperBound..<word.startIndex].allSatisfy(\.isWhitespace) {
                    for adjacent in [previousPath, path] {
                        result.literalSlashes.insert(adjacent.lowerBound)
                        if characters[adjacent.upperBound - 1] == "/" {
                            result.literalSlashes.insert(adjacent.upperBound - 1)
                        }
                    }
                }
                previousPath = path
            }
        }
        return result
    }

    static let voidElements: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr",
    ]

    /// Org prints raw HTML as source. Do not widen the boundaries of markup inside an HTML element.
    static func htmlDelimiters(_ text: String, offsets: [Int: Int], markers: Set<Character>) -> Set<Int> {
        var literal = Set<Int>()
        var open: [String] = []
        var offset = 0
        HTMLScanner.forEachToken(text) { token in
            let source: String
            let protect: Bool
            switch token {
            case .tag(let tag):
                source = tag.source
                protect = true
                if tag.isClosing {
                    if open.last == tag.name { open.removeLast() }
                } else if !tag.isSelfClosing && !voidElements.contains(tag.name) {
                    open.append(tag.name)
                }
            case .opaque(let value):
                source = value
                protect = true
            case .text(let value):
                source = value
                protect = !open.isEmpty
            }
            if protect {
                for character in source {
                    if markers.contains(character), let position = offsets[offset] { literal.insert(position) }
                    offset += String(character).utf16.count
                }
            } else {
                offset += source.utf16.count
            }
        }
        return literal
    }

    private static func isAddress(_ word: ArraySlice<Character>) -> Bool {
        let text = String(word)
        return text.contains("://") || text.hasPrefix("www.") || text.hasPrefix("\\\\") || text.contains(":\\")
    }

    private static func isPath(_ word: ArraySlice<Character>, allowLeadingItalic: Bool) -> Bool {
        if let dot = word.lastIndex(of: "."), dot > word.startIndex {
            let suffix = word[(dot + 1)...]
            if !suffix.isEmpty, suffix.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) { return true }
        }
        guard let slash = word.firstIndex(of: "/"), slash + 1 < word.endIndex else { return false }
        let rest = word[(slash + 1)...]
        if slash == word.startIndex {
            if !allowLeadingItalic { return rest.contains("/") && rest.last != "/" }
            guard let end = rest.firstIndex(of: "/"), end + 1 < rest.endIndex else { return false }
            // Org's /斜体/です and a two-component CJK path can have the same spelling.
            // Prefer italics only with a CJK first component and CJK continuation; keep deeper paths literal.
            return rest[(end + 1)...].contains("/") || !isBoundary(rest[end + 1])
                || !rest[..<end].contains(where: isBoundary)
        }
        let prefix = word[..<slash]
        return prefix.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-~".contains($0)) }
    }
}
