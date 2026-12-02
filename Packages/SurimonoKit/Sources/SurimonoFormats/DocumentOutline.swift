import Foundation

public struct DocumentHeading: Equatable, Sendable {
    public var level: Int
    /// The title shown in contents, bookmarks and the band: what the heading says, without the marks the paper sets
    /// beside it, with a link's words and a formula spelled as plain text (`MathPlainText`), or its source where it
    /// cannot be spelled without changing what it says. `printed` keeps the source for finding the heading's page.
    public var text: String
    /// The heading's anchor, when the converter gave it one.
    public var id: String?
    /// The heading as the page prints it, when that differs from `text`: with a footnote's number or a task's keyword,
    /// and a formula's source between `formulaStart` and `formulaEnd`, since the page's text spells a formula's glyphs
    /// in an order of its own.
    public var printed: String?

    /// Open and close a formula's source in `printed`.
    public static let formulaStart: Character = "\u{FFF9}"
    public static let formulaEnd: Character = "\u{FFFB}"

    public init(level: Int, text: String, id: String? = nil, printed: String? = nil) {
        self.level = level
        self.text = text
        self.id = id
        self.printed = printed == text ? nil : printed
    }

    /// What to look for on the page.
    public var printedText: String { printed ?? text }
}

/// Reads the structure of a document's HTML: the headings for tables of contents and the amount of text.
public enum DocumentOutline {
    private static let hiddenElements: Set<String> = ["rt", "rp", "svg", "math"]

    public static func headings(inHTML html: String) -> [DocumentHeading] {
        scan(html).map(\.heading)
    }

    /// For each of `headings(inHTML:)`, whether it stands right under another heading.
    public static func headingsUnderHeadings(inHTML html: String) -> [Bool] {
        scan(html).map(\.followsHeading)
    }

    /// For each of `headings(inHTML:)`, its HTML as a table of contents shows it (`contentsHTML(ofHeading:)`).
    package static func headingsContentsHTML(inHTML html: String) -> [String] {
        scan(html).map { contentsHTML(ofHeading: $0.html) }
    }

    /// What a heading or a contents entry holds besides its title and the page prints with it: a footnote's mark and a
    /// task's keyword and priority. Contents, bookmarks and the band leave them out: Surimono's choice for a title to
    /// read at a glance, which LaTeX itself makes only when the author writes a short title or uses footmisc's
    /// `stable`.
    private static let printedExtras: Set<String> = [
        "footnote-ref", "org-todo", "org-done", "org-priority", "org-plain-heading-mark",
    ]
    /// What a heading holds that the paper sets apart from its line: Org's tags, at the end of the line.
    private static let setApartExtras: Set<String> = ["org-tags"]
    /// Elements without a closing tag, which hold no text to leave out.
    private static let voidElements: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr",
    ]
    /// A section number the paper sets apart from its title by a margin, not by a space.
    private static let sectionNumber = "secnum"

    /// The text of a heading or of a contents entry, read token by token: one rule for every format, so the title a
    /// table of contents shows and the text looked for on the page come from the same reading.
    struct HeadingTextReader {
        private var title = ""
        private var printed = ""
        private var collecting = false
        private var hidden: (name: String, depth: Int)?
        var isHiding: Bool { hidden != nil }
        // An extra being left out, and whether the page prints it on the heading's line. It belongs to the heading:
        // the heading's end ends it too, so an element that is not closed does not take later headings with it.
        private var extra: (name: String, depth: Int, printed: Bool)?
        // The spans still open in a section number, and whether the title after it needs a space.
        private var number: Int?
        private var spaceAfterNumber = false
        // Where the open section number starts in the title.
        private var numberStart = 0
        // A superscript being read: its depth and its text, which goes into the title unless it turns out to be a
        // note's mark written by hand, such as `<sup>※1</sup>` or `<sup>*2</sup>`.
        private var superscript: (depth: Int, text: String)?
        // The spans still open in a formula Surimono drew (`span.math`), whose picture's label is TeX source.
        private var formula: Int?

        mutating func begin() {
            self = Self()
            collecting = true
        }

        /// The title and the printed text, with their character references decoded and the white space around them
        /// trimmed.
        mutating func end() -> (title: String, printed: String) {
            func finished(_ text: String) -> String {
                HTMLScanner.decodingEntities(text).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let open = superscript { closeSuperscript(open.text) }
            // A title reads at a glance: the space left where a task's keyword or priority stood is one space.
            // Only ASCII spaces, tabs and line breaks (CRLF too) are joined: a no-break space or
            // an ideographic space is the writer's choice and stays.
            let title = finished(title).split(whereSeparator: { $0.isASCII && $0.isWhitespace })
                .joined(separator: " ")
            let result = (title, finished(printed))
            self = Self()
            return result
        }

        mutating func text(_ text: String) {
            guard collecting, hidden == nil, extra?.printed != false else { return }
            if spaceAfterNumber, let first = HTMLScanner.decodingEntities(text).first, !first.isWhitespace {
                append(" ")
            }
            if !text.isEmpty { spaceAfterNumber = false }
            append(text)
        }

        private mutating func append(_ text: String) {
            if extra == nil, let open = superscript {
                superscript = (open.depth, open.text + text)
                return
            }
            printed += text
            if extra == nil { title += text }
        }

        /// A number set with its letters spaced out (a vertical "付 録"): the space is the paper's, not a word's.
        private mutating func joinSpacedLetters() {
            let start = String.Index(utf16Offset: min(numberStart, title.utf16.count), in: title)
            let joined = title[start...].replacingOccurrences(
                of: #"(?<=[\p{Han}\p{Hiragana}\p{Katakana}]) +(?=[\p{Han}\p{Hiragana}\p{Katakana}])"#, with: "",
                options: .regularExpression)
            title.replaceSubrange(start..., with: joined)
        }

        private mutating func closeSuperscript(_ text: String) {
            superscript = nil
            printed += text
            let decoded = HTMLScanner.decodingEntities(text)
            if Self.isNoteMark(decoded.trimmingCharacters(in: .whitespaces)) { return }
            // A bookmark is plain text: "x2" would read as another word than the heading's x². A superscript that
            // Unicode spells in full keeps its place; another (an ordinal's "th") stays as it was written.
            title += Self.superscriptCharacters(decoded).map(HTML.escape) ?? text
        }

        private static let superscripts: [Character: Character] = [
            "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
            "+": "⁺", "-": "⁻", "−": "⁻", "=": "⁼", "(": "⁽", ")": "⁾", "n": "ⁿ", "i": "ⁱ",
        ]

        /// The text in Unicode's superscript characters, when every character has one.
        static func superscriptCharacters(_ text: String) -> String? {
            guard !text.isEmpty else { return nil }
            var result = ""
            for character in text {
                guard let raised = superscripts[character] else { return nil }
                result.append(raised)
            }
            return result
        }

        /// A note's mark written by hand: ※ alone or with a number, or an asterisk with a number. A lone `*` or `†`
        /// is kept: in `A*` or `A†` it is part of what the heading names.
        static func isNoteMark(_ text: String) -> Bool {
            guard let first = text.first else { return false }
            let number = text.dropFirst().drop(while: \.isWhitespace)
            let isNumber = !number.isEmpty && number.allSatisfy { $0.isNumber }
            switch first {
            case "※": return number.isEmpty || isNumber
            case "*", "＊": return isNumber
            default: return false
            }
        }

        /// Whether the tag belongs to what is not read as the heading's text. A closing tag named `boundary`, which
        /// ends the heading or the entry, also ends an extra left open.
        mutating func tag(_ tag: HTMLScanner.Tag, boundary: String?) -> Bool {
            if let current = hidden {
                if tag.name == current.name, !tag.isSelfClosing {
                    let depth = current.depth + (tag.isClosing ? -1 : 1)
                    hidden = depth == 0 ? nil : (current.name, depth)
                }
                return true
            }
            let isComment = classes(of: tag).contains(where: { $0 == "critic-comment" })
            if hiddenElements.contains(tag.name) || isComment, !tag.isClosing, !tag.isSelfClosing {
                if collecting, extra?.printed != false, !isComment,
                    let label = tag.attribute(tag.name == "math" ? "alttext" : "aria-label"), !label.isEmpty
                {
                    if spaceAfterNumber { append(" ") }
                    spaceAfterNumber = false
                    let source = HTMLScanner.decodingEntities(label).filter {
                        $0 != DocumentHeading.formulaStart && $0 != DocumentHeading.formulaEnd
                    }
                    // The source is kept escaped, as the rest of the text is until `end()` decodes it.
                    printed +=
                        String(DocumentHeading.formulaStart) + HTML.escape(source)
                        + String(DocumentHeading.formulaEnd)
                    // Only a formula's source is spelled as text; another picture's label is the author's words.
                    let readable = tag.name == "math" || formula != nil ? MathPlainText.text(ofSource: source) : nil
                    if extra == nil { title += HTML.escape(readable ?? source) }
                }
                hidden = (tag.name, 1)
                return true
            }
            guard collecting else { return false }
            if let skipping = extra {
                if tag.isClosing, tag.name == boundary {
                    extra = nil
                    return false
                }
                if tag.name == skipping.name, !tag.isSelfClosing {
                    let depth = skipping.depth + (tag.isClosing ? -1 : 1)
                    extra = depth == 0 ? nil : (skipping.name, depth, skipping.printed)
                }
                return true
            }
            if !tag.isClosing, !tag.isSelfClosing, !voidElements.contains(tag.name) {
                let names = classes(of: tag)
                if names.contains(where: { setApartExtras.contains(String($0)) }) {
                    extra = (tag.name, 1, false)
                    return true
                }
                if names.contains(where: { printedExtras.contains(String($0)) }) {
                    extra = (tag.name, 1, true)
                    return true
                }
            }
            if tag.name == "sup", !tag.isSelfClosing, extra == nil {
                if let open = superscript {
                    let depth = open.depth + (tag.isClosing ? -1 : 1)
                    if depth == 0 { closeSuperscript(open.text) } else { superscript = (depth, open.text) }
                } else if !tag.isClosing {
                    superscript = (1, "")
                }
            }
            if tag.name == "span", !tag.isSelfClosing {
                if let depth = formula {
                    formula = depth + (tag.isClosing ? -1 : 1)
                    if formula == 0 { formula = nil }
                } else if !tag.isClosing, classes(of: tag).contains(where: { $0 == "math" }) {
                    formula = 1
                }
                if let depth = number {
                    number = depth + (tag.isClosing ? -1 : 1)
                    if number == 0 {
                        number = nil
                        spaceAfterNumber = true
                        joinSpacedLetters()
                    }
                } else if !tag.isClosing, classes(of: tag).contains(where: { $0 == sectionNumber }) {
                    number = 1
                    numberStart = title.utf16.count
                }
            }
            return false
        }
    }

    private static func scan(_ html: String) -> [(heading: DocumentHeading, followsHeading: Bool, html: String)] {
        var headings: [(heading: DocumentHeading, followsHeading: Bool, html: String)] = []
        var open: (tag: HTMLScanner.Tag, level: Int, follows: Bool)?
        // The heading's own HTML, between its tags.
        var inner = ""
        var reader = HeadingTextReader()
        var afterHeading = false
        for token in HTMLScanner.tokens(html) {
            switch token {
            case .text(let text):
                reader.text(text)
                if open != nil { inner += text }
                if open == nil, !text.allSatisfy(\.isWhitespace) { afterHeading = false }
            case .opaque(let text): if open != nil { inner += text }
            case .tag(let tag):
                let skipped = reader.tag(tag, boundary: open?.tag.name)
                if let current = open, skipped || !(tag.isClosing && tag.name == current.tag.name) {
                    inner += tag.source
                }
                if skipped { continue }
                if let current = open {
                    guard tag.isClosing, tag.name == current.tag.name else { continue }
                    let (title, printed) = reader.end()
                    // A LaTeX heading past tocdepth is neither in the contents nor among the bookmarks.
                    if !title.isEmpty, current.tag.attribute("data-latex-unlisted") == nil {
                        let heading = DocumentHeading(
                            level: current.level, text: title, id: current.tag.attribute("id"), printed: printed)
                        headings.append((heading, current.follows, inner))
                        afterHeading = true
                    }
                    open = nil
                } else if !tag.isClosing, let level = headingLevel(tag.name) {
                    open = (tag, level, afterHeading)
                    inner = ""
                    reader.begin()
                } else if !tag.isClosing {
                    afterHeading = false
                }
            }
        }
        return headings
    }

    /// A heading's HTML as a table of contents shows it: without the marks the page sets beside the title, such as a
    /// footnote's number, and without links, whose words stay. An entry is a link of its own; a link inside it would
    /// break it in two. Ids stay with the heading.
    package static func contentsHTML(ofHeading html: String) -> String {
        guard html.contains("<") else { return html }
        var output = ""
        var skipping: (name: String, depth: Int)?
        HTMLScanner.forEachToken(html) { token in
            switch token {
            case .text(let text), .opaque(let text): if skipping == nil { output += text }
            case .tag(let tag):
                if let current = skipping {
                    if tag.name == current.name, !tag.isSelfClosing {
                        let depth = current.depth + (tag.isClosing ? -1 : 1)
                        skipping = depth == 0 ? nil : (current.name, depth)
                    }
                    return
                }
                if !tag.isClosing, !tag.isSelfClosing, !voidElements.contains(tag.name),
                    classes(of: tag).contains(where: {
                        printedExtras.contains(String($0)) || setApartExtras.contains(String($0))
                    })
                {
                    skipping = (tag.name, 1)
                    return
                }
                if tag.name == "a" { return }
                output += tag.isClosing || tag.attribute("id") == nil ? tag.source : withoutID(tag.source)
            }
        }
        return output
    }

    /// The plain title of a heading's HTML, as `headings(inHTML:)` reads it, for a running head or a bookmark.
    package static func title(ofHeading html: String) -> String {
        var reader = HeadingTextReader()
        reader.begin()
        HTMLScanner.forEachToken(html) { token in
            switch token {
            case .text(let text): reader.text(text)
            case .opaque: break
            case .tag(let tag): _ = reader.tag(tag, boundary: nil)
            }
        }
        return reader.end().title
    }

    private static let idAttribute = try? NSRegularExpression(
        pattern: #"\s+id\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'>]+)"#, options: [.caseInsensitive])

    private static func withoutID(_ source: String) -> String {
        guard let idAttribute else { return source }
        return idAttribute.stringByReplacingMatches(
            in: source, range: NSRange(source.startIndex..., in: source), withTemplate: "")
    }

    /// Link labels in print order, with an empty string between separate tables of contents.
    /// `readsHandWrittenLists` adds a Word document's own contents written as a plain list (`headingLists`).
    public static func sourceContentsEntries(inHTML html: String, readsHandWrittenLists: Bool = false) -> [String] {
        var entries: [String] = []
        visitContentsLinks(in: html, navIndex: nil) { entry, startsTable in
            if startsTable && !entries.isEmpty { entries.append("") }
            entries.append(entry.printedText)
        }
        guard readsHandWrittenLists else { return entries }
        for list in headingLists(in: html) {
            if !entries.isEmpty { entries.append("") }
            entries += list
        }
        return entries
    }

    /// The fewest items of a plain list that make it a table of contents written by hand.
    private static let leastListedHeadings = 3

    /// Plain lists that a document writes as its own table of contents, such as a Word document's "contents of this
    /// book": every item says what a later heading says, in the headings' order, with no link to it. Their lines
    /// stand on the page before the headings, so the search for the headings' pages must not take them.
    package static func headingLists(in html: String) -> [[String]] {
        guard html.contains("<li") else { return [] }
        func key(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let scanned = scan(html)
        guard scanned.count >= leastListedHeadings else { return [] }
        // Each heading's place among the headings, by what it says as printed.
        var places: [String: [Int]] = [:]
        for (index, item) in scanned.enumerated() { places[key(item.heading.printedText), default: []].append(index) }
        var lists: [[String]] = []
        var items: [String] = []
        var depth = 0
        var navDepth = 0
        // The elements still open that hide what they hold (`hidden`, `display: none`), by name and depth: a list
        // the page does not print is no contents the reader sees.
        var hiddenElement: (name: String, depth: Int)?
        var listHidden = false
        /// The first of the sorted places after `last`.
        func place(after last: Int, in sorted: [Int]) -> Int? {
            var low = 0
            var high = sorted.count
            while low < high {
                let middle = (low + high) / 2
                if sorted[middle] > last { high = middle } else { low = middle + 1 }
            }
            return low < sorted.count ? sorted[low] : nil
        }
        var reader: HeadingTextReader?
        var headingsSeen = 0
        var listStart = 0
        func finishItem() {
            guard var current = reader else { return }
            reader = nil
            let text = current.end().printed
            if !text.isEmpty { items.append(text) }
        }
        func finishList() {
            finishItem()
            defer { items = [] }
            guard items.count >= leastListedHeadings, !listHidden else { return }
            var last = listStart - 1
            for item in items {
                guard let sorted = places[key(item)], let next = place(after: last, in: sorted) else { return }
                last = next
            }
            lists.append(items)
        }
        for token in HTMLScanner.tokens(html) {
            switch token {
            case .text(let text): reader?.text(text)
            case .opaque: break
            case .tag(let tag):
                if let hidden = hiddenElement, tag.name == hidden.name, !tag.isSelfClosing {
                    let next = hidden.depth + (tag.isClosing ? -1 : 1)
                    hiddenElement = next == 0 ? nil : (hidden.name, next)
                } else if hiddenElement == nil, !tag.isClosing, !tag.isSelfClosing, !voidElements.contains(tag.name),
                    tag.attribute("hidden") != nil
                        || tag.attribute("style")?.replacingOccurrences(of: " ", with: "").lowercased()
                            .contains("display:none") == true
                {
                    hiddenElement = (tag.name, 1)
                }
                if reader?.tag(tag, boundary: nil) == true { continue }
                if tag.name == "nav", !tag.isSelfClosing { navDepth = max(0, navDepth + (tag.isClosing ? -1 : 1)) }
                if headingLevel(tag.name) != nil, tag.isClosing { headingsSeen += 1 }
                guard navDepth == 0 else { continue }
                switch tag.name {
                case "ul", "ol":
                    if tag.isClosing {
                        depth = max(0, depth - 1)
                        if depth == 0 { finishList() } else { finishItem() }
                    } else {
                        finishItem()
                        if depth == 0 {
                            listStart = headingsSeen
                            listHidden = hiddenElement != nil
                        }
                        depth += 1
                    }
                case "li" where depth > 0:
                    finishItem()
                    if !tag.isClosing {
                        reader = HeadingTextReader()
                        reader?.begin()
                    }
                default: break
                }
            }
        }
        return lists
    }

    /// A native list controls its own selection, order, labels and nesting. Its links identify the
    /// corresponding headings even when several headings have the same printed title.
    package static func contentsHeadings(in html: String, navIndex: Int) -> [DocumentHeading] {
        var entries: [DocumentHeading] = []
        visitContentsLinks(in: html, navIndex: navIndex) { entry, _ in entries.append(entry) }
        return entries
    }

    private static func visitContentsLinks(
        in html: String, navIndex: Int?, visit: (DocumentHeading, Bool) -> Void
    ) {
        var nextNav = 0
        var nesting = 0
        var listLevel = 0
        var startsTable = false
        var reader: HeadingTextReader?
        var id: String?
        HTMLScanner.forEachToken(html) { token in
            switch token {
            case .text(let text): reader?.text(text)
            case .opaque: break
            case .tag(let tag):
                if reader?.tag(tag, boundary: "a") == true { return }
                if tag.name == "nav" {
                    if tag.isClosing {
                        if nesting > 0 { nesting -= 1 }
                    } else {
                        let selected =
                            navIndex.map { $0 == nextNav }
                            ?? (tag.attribute("class")?.split(separator: " ").contains("toc") == true)
                        nextNav += 1
                        if nesting > 0 || selected {
                            if nesting == 0 {
                                startsTable = true
                                listLevel = 0
                            }
                            nesting += 1
                        }
                    }
                } else if nesting > 0 {
                    switch tag.name {
                    case "ul", "ol": listLevel = max(0, listLevel + (tag.isClosing ? -1 : 1))
                    case "a":
                        if !tag.isClosing {
                            reader = HeadingTextReader()
                            reader?.begin()
                            id = tag.attribute("href").flatMap { $0.first == "#" ? String($0.dropFirst()) : nil }
                        } else if var current = reader {
                            reader = nil
                            let (title, printed) = current.end()
                            if !title.isEmpty {
                                visit(
                                    .init(level: max(1, listLevel), text: title, id: id, printed: printed),
                                    startsTable)
                                startsTable = false
                            }
                        }
                    default: break
                    }
                }
            }
        }
    }

    /// The text of the first `<title>` element that has a closing tag: the first match of the expression
    /// `<title(?:\s[^>]*)?>(.*?)</title>` (case-insensitive, `.` matching line breaks), found with plain byte searches.
    /// The expression retried its lazy match from every `<title`, which took quadratic time on a page of openers that
    /// never close; Foundation's case-insensitive string search took a second and a half on 27 MB.
    public static func title(ofHTML html: String) -> String? {
        let bytes = Array(html.utf8)
        func lowered(_ byte: UInt8) -> UInt8 { (65...90).contains(byte) ? byte | 0x20 : byte }
        /// The offset of `needle` (`<` and then lowercase ASCII) at or after `from`, ignoring ASCII case.
        func find(_ needle: [UInt8], from: Int) -> Int? {
            bytes.withUnsafeBufferPointer { buffer in
                var index = from
                while index <= buffer.count - needle.count {
                    if buffer[index] == UInt8(ascii: "<") {
                        var matched = 1
                        while matched < needle.count, lowered(buffer[index + matched]) == needle[matched] {
                            matched += 1
                        }
                        if matched == needle.count { return index }
                    }
                    index += 1
                }
                return nil
            }
        }
        /// Whether the character at `offset` is `\s` of the expression: ICU's White_Space characters.
        func isSpace(at offset: Int) -> Bool {
            let rest = String(decoding: bytes[offset..<min(bytes.count, offset + 4)], as: UTF8.self)
            return rest.unicodeScalars.first?.properties.isWhitespace == true
        }
        let opener = Array("<title".utf8)
        let closer = Array("</title>".utf8)
        var cursor = 0
        while let start = find(opener, from: cursor) {
            let after = start + opener.count
            cursor = start + 1
            guard after < bytes.count, bytes[after] == UInt8(ascii: ">") || isSpace(at: after) else { continue }
            // Without a `>` or a closing tag after this opener, no later opener has one either.
            guard let end = bytes[after...].firstIndex(of: UInt8(ascii: ">")),
                let close = find(closer, from: end + 1)
            else { return nil }
            return plainText(ofHTML: String(decoding: bytes[(end + 1)..<close], as: UTF8.self))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    private static func headingLevel(_ name: String) -> Int? {
        guard name.count == 2, name.first == "h", let level = name.last?.wholeNumberValue, (1...6).contains(level)
        else { return nil }
        return level
    }

    /// The classes of an element, split at ASCII white space as HTML does.
    private static func classes(of tag: HTMLScanner.Tag) -> [Substring] {
        tag.attribute("class")?.split(whereSeparator: { " \t\n\r\u{0C}".contains($0) }) ?? []
    }

    package static func plainText(ofHTML html: String) -> String {
        var text = ""
        // Only the hidden elements are left out: the reader is not collecting.
        var reader = HeadingTextReader()
        for token in HTMLScanner.tokens(html) {
            switch token {
            case .text(let value):
                if !reader.isHiding { text += value }
            case .opaque: break
            case .tag(let tag): _ = reader.tag(tag, boundary: nil)
            }
        }
        return HTMLScanner.decodingEntities(text)
    }
}
