import Foundation

/// A point of the reading: a page, and how far down it the reader's eye is, as a fraction of its height. `x` is how
/// far across, as a fraction of the page's width, where the view says (a zoomed scroll); nil reads as the first of
/// the blocks that stand at that height.
public struct ReadingSpot: Equatable, Sendable {
    public var page: Int
    public var fraction: Double
    public var x: Double?

    public init(page: Int, fraction: Double, x: Double? = nil) {
        self.page = page
        self.fraction = fraction
        self.x = x
    }
}

/// A block the compositor put on a page, such as a column or a run across the full width, in fractions of the page
/// from its top left. A page's blocks are listed in reading order: a first column before the next, then the text below.
public struct ReadingRegion: Equatable, Sendable {
    public var top: Double
    public var bottom: Double
    public var left: Double
    public var right: Double
    /// The run the block belongs to: the columns of one multicolumn stretch share it, the full width below has
    /// another.
    public var section: Int

    public init(top: Double, bottom: Double, left: Double, right: Double, section: Int = 0) {
        self.top = top
        self.bottom = bottom
        self.left = left
        self.right = right
        self.section = section
    }

    /// Where on a page laid out in blocks something starts: its block, and how far down the page.
    public struct Place: Equatable, Sendable {
        public var region: Int
        public var top: Double

        public init(region: Int, top: Double) {
            self.region = region
            self.top = top
        }
    }

    /// The block a spot reads in: the one under it, or of those at its height the nearest across (the first one
    /// when the spot does not say how far across). Below the end of short columns, the spot stays in the run started
    /// above it, in the column it is across from (the first one without an `x`), after that column's text. Above
    /// every block, it reads before the first one.
    static func index(of spot: ReadingSpot, in regions: [Self]) -> Int {
        func distance(_ region: Self, _ x: Double) -> Double { max(region.left - x, x - region.right, 0) }
        let level = regions.indices.filter { regions[$0].top <= spot.fraction && spot.fraction <= regions[$0].bottom }
        if let x = spot.x, let nearest = level.min(by: { distance(regions[$0], x) < distance(regions[$1], x) }),
            distance(regions[nearest], x) == 0
        {
            return nearest
        }
        // Across from no block at this height (a shorter column ends above): the run's column below.
        if spot.x == nil, let first = level.first { return first }
        guard let above = regions.indices.last(where: { regions[$0].top <= spot.fraction }) else {
            return level.first ?? 0
        }
        let run = regions.indices.filter { regions[$0].section == regions[above].section }
        let chosen =
            spot.x.flatMap { x in run.min { distance(regions[$0], x) < distance(regions[$1], x) } } ?? run[0]
        // The last block of that column: the same lane, in reading order.
        let lane = regions[chosen]
        return run.last { abs(regions[$0].left - lane.left) < 0.001 && regions[$0].top <= spot.fraction } ?? chosen
    }
}

/// One line of a table of contents; a heading that was not found on any page has no page to go to.
public struct OutlineEntry: Equatable, Sendable {
    public var level: Int
    public var title: String
    public var pageIndex: Int?
    /// How far down its page the entry starts, as a fraction of the page's height, where its source says so (a PDF's
    /// bookmark that points at a spot); nil where only the page is known.
    public var topFraction: Double?
    /// The block of its page the entry starts in, where the compositor laid the page out in blocks such as columns
    /// (`DocumentFacts.pageRegions`); not inferred from the order of the page's text.
    public var region: Int?

    public init(level: Int, title: String, pageIndex: Int?, topFraction: Double? = nil) {
        self.level = level
        self.title = title
        self.pageIndex = pageIndex
        self.topFraction = topFraction
    }
}

extension DocumentOutline {
    /// The zero-based page each heading stands on, in order. A heading stands on lines of its own, wrapped or with a
    /// number in front of it, so the same words in a sentence do not count. The search only moves forward, past each
    /// heading it found. The lines are indexed by their text, so a heading that cannot be found costs one lookup. The
    /// lines of `contentsEntries`, where the text lists its headings itself, are not taken for them.
    ///
    /// A style can set a heading in capitals or small capitals, and the page's text then holds "I. INTRODUCTION" for
    /// the heading "Introduction". Only a heading the spelling as written does not find is looked for without case,
    /// and only between the headings found before and after it, so a line that differs from a heading only in case
    /// does not take the place of the heading found as written.
    ///
    /// Last, a heading still not found is looked for line by line between the headings found around it: one whose
    /// number the page sets on a line of its own, too short for the index to start a wrap from, and one with a
    /// formula, whose glyphs the page's text spells in an order of its own, so a formula only takes letters its source
    /// could print. The spelling as written is looked for both ways before the spelling without case is.
    ///
    /// The searches beyond the index share one amount of work for the whole text (`Work`), counted in spellings,
    /// letters and places compared.
    public static func pages(
        of headings: [DocumentHeading], inPageTexts pages: [String], contentsEntries: [String] = []
    ) -> [Int?] {
        guard !headings.isEmpty else { return [] }
        var work = Work(limit: Work.documentLimit)
        let written = Matching(
            headings: headings, pages: pages, contentsEntries: contentsEntries, foldsCase: false, work: &work)
        var found = written.forward()
        if found.contains(nil) { written.fillLineByLine(&found, work: &work) }
        if found.contains(nil) {
            let folded = Matching(
                headings: headings, pages: pages, contentsEntries: contentsEntries, foldsCase: true, work: &work)
            // Both spellings read the same lines; the check only guards the line numbers they share.
            if folded.index.lines.count == written.index.lines.count {
                folded.fill(&found)
                if found.contains(nil) { folded.fillLineByLine(&found, work: &work) }
            }
        }
        return found.map { $0.map { written.index.lines[$0.lowerBound].page } }
    }

    /// The work a search beyond the index may do: spellings, letters and a formula's places compared.
    fileprivate struct Work {
        /// For all the searches of one text.
        static let documentLimit = 600_000
        /// Of that, for the tables of contents with formulas, so the headings keep work of their own.
        static let contentsLimit = 300_000
        /// For telling whether one heading opens a page.
        static let openingLimit = 20_000

        private(set) var done = 0
        let limit: Int
        /// Where the search under way stops: the text's limit, or less for one heading's share or the tables of
        /// contents. Every count checks it, inside a formula's match too.
        private var stop: Int

        init(limit: Int) {
            self.limit = limit
            stop = limit
        }

        /// The search under way has done all it may.
        var isSpent: Bool { done >= stop }
        /// The whole text has done all it may.
        var isExhausted: Bool { done >= limit }

        /// Counts `amount` and tells whether the search may go on. An amount past the search's stop counts only up
        /// to it, so one long comparison cannot use up the work of the searches after it.
        mutating func take(_ amount: Int = 1) -> Bool {
            guard amount < stop - done else {
                done = max(done, stop)
                return false
            }
            done += amount
            return true
        }

        /// Lets the search that follows do at most up to `end` in all, and returns what to give `widen(to:)` after it.
        mutating func narrow(to end: Int) -> Int {
            let saved = stop
            stop = min(stop, end)
            return saved
        }

        mutating func widen(to saved: Int) { stop = saved }
    }

    /// A heading or a contents entry as the page prints it: its letters and digits, in the pieces between its
    /// formulas.
    fileprivate struct Printed {
        /// The letters a formula's glyphs can come back as in the page's text: those of its source, commands' names
        /// included (`\sin`), and for each command one letter of another script (`\alpha` prints α).
        struct Formula {
            let letters: [Character: Int]
            let commands: Int
            let mostLetters: Int
            /// Whether the formula prints letters for certain: its source writes letters or digits outside its
            /// commands. A formula of commands alone may print only symbols (`\infty`, `\times`), which leave no
            /// letters in the page's text, or a letter (`\alpha`).
            let printsLetters: Bool

            init(_ source: String, foldsCase: Bool) {
                var letters: [Character: Int] = [:]
                for letter in normalized(source, foldsCase: foldsCase) { letters[letter, default: 0] += 1 }
                self.letters = letters
                var commands = 0
                var plain = ""
                var inCommand = false
                var afterBackslash = false
                for character in source {
                    if afterBackslash, character.isLetter {
                        commands += 1
                        inCommand = true
                    } else if inCommand, character.isLetter {
                        // Still the command's name.
                    } else {
                        inCommand = false
                        plain.append(character)
                    }
                    afterBackslash = character == "\\"
                }
                self.commands = commands
                mostLetters = letters.values.reduce(0, +) + commands
                printsLetters = !normalized(plain, foldsCase: foldsCase).isEmpty
            }

            /// Calls `visit` with each place in `text` the formula can end at when it starts at `start`, nearest
            /// first, until `visit` returns false. A longer run holds a shorter one, so the first letter the formula
            /// cannot take ends the search.
            func forEachEnd(in text: [Character], from start: Int, _ visit: (Int) -> Bool) {
                if !printsLetters, !visit(start) { return }
                var letters = letters
                var others = commands
                var end = start
                while end < text.count, end - start < mostLetters {
                    let character = text[end]
                    if let count = letters[character], count > 0 {
                        letters[character] = count - 1
                    } else if others > 0, Self.isSymbolLetter(character) {
                        others -= 1
                    } else {
                        return
                    }
                    end += 1
                    if !visit(end) { return }
                }
            }

            /// A letter a command prints, of a script a formula's source does not spell: Greek and Hebrew.
            private static func isSymbolLetter(_ character: Character) -> Bool {
                guard let scalar = character.unicodeScalars.first?.value else { return false }
                return (0x0370...0x03FF).contains(scalar) || (0x1F00...0x1FFF).contains(scalar)
                    || (0x05D0...0x05EA).contains(scalar)
            }
        }

        /// The text as given, which names an entry for the work its search keeps.
        let source: String
        let pieces: [[Character]]
        let formulas: [Formula]
        let key: String
        var hasFormula: Bool { !formulas.isEmpty }
        /// Enough of its own words to be told from other lines: a formula may take a short line's letters, so a
        /// heading with one needs letters besides the formula and its number.
        let isSearchable: Bool
        /// Something the page prints: a formula alone is an entry of a table of contents.
        var isEmpty: Bool { key.isEmpty && formulas.isEmpty }

        init(_ text: String, foldsCase: Bool) {
            source = text
            var pieces = [""]
            var formulas: [Formula] = []
            var formula: String?
            for character in text {
                if character == DocumentHeading.formulaStart {
                    formula = ""
                } else if character == DocumentHeading.formulaEnd, let source = formula {
                    formulas.append(Formula(source, foldsCase: foldsCase))
                    pieces.append("")
                    formula = nil
                } else if formula != nil {
                    formula?.append(character)
                } else {
                    pieces[pieces.count - 1].append(character)
                }
            }
            let normalizedPieces = pieces.map { normalized($0, foldsCase: foldsCase) }
            self.pieces = normalizedPieces.map(Array.init)
            self.formulas = formulas
            key = normalizedPieces.joined()
            isSearchable = formulas.isEmpty ? !key.isEmpty : key.filter(\.isLetter).count >= 2
        }

        /// May print nothing that stays in the page's text: an entry of a table of contents that is only a symbol.
        var mayPrintNothing: Bool { key.isEmpty && formulas.allSatisfy { !$0.printsLetters } }

        /// Whether `text` is this text as the page prints it. Each formula is tried at every place it can end, and
        /// the places reached after each piece are kept as a set, so no place is read twice for one formula. Returns
        /// false when `work` runs out; the caller tells that apart by `work.isSpent`.
        func matches(_ text: String, work: inout Work) -> Bool {
            guard hasFormula else { return work.take() && text == key }
            let characters = Array(text)
            guard work.take(max(1, pieces[0].count)), characters.starts(with: pieces[0]) else { return false }
            var places: Set<Int> = [pieces[0].count]
            for (index, formula) in formulas.enumerated() {
                let piece = pieces[index + 1]
                var next: Set<Int> = []
                for place in places {
                    formula.forEachEnd(in: characters, from: place) { end in
                        // The letters a piece compares are counted, so a long piece costs what it reads.
                        guard work.take(max(1, piece.count)) else { return false }
                        if characters[end...].starts(with: piece) { next.insert(end + piece.count) }
                        return true
                    }
                    if work.isSpent { return false }
                }
                guard !next.isEmpty else { return false }
                places = next
            }
            return places.contains(characters.count)
        }

        /// Whether a line added to `text` could still make the heading.
        func mayGrow(_ text: String) -> Bool {
            guard hasFormula else { return text.count < key.count && key.hasPrefix(text) }
            let first = String(pieces[0])
            return text.count < key.count + formulas.reduce(0) { $0 + $1.mostLetters }
                && (text.hasPrefix(first) || first.hasPrefix(text))
        }
    }

    /// The headings' spellings looked for in the lines of the pages, with or without case.
    private struct Matching {
        let titles: [Int]
        let printed: [Printed]
        let index: LineIndex
        let matches: [Int: [Range<Int>]]
        /// The lines of the text's own tables of contents.
        let excluded: Set<Int>

        init(
            headings: [DocumentHeading], pages: [String], contentsEntries: [String], foldsCase: Bool,
            work: inout Work
        ) {
            var labels = Labels()
            printed = headings.map { Printed($0.printedText, foldsCase: foldsCase) }
            // A heading with a formula is only looked for line by line: its spelling without the formula is not
            // the line the page prints.
            titles = printed.map { labels.insert($0.hasFormula ? "" : $0.key) }
            let tables = contentsEntries.split(separator: "").map {
                $0.map { Printed($0, foldsCase: foldsCase) }.filter { !$0.isEmpty }
            }
            for table in tables {
                for entry in table where !entry.hasFormula { _ = labels.insert(entry.key) }
            }
            index = LineIndex(pages: pages, labels: labels, foldsCase: foldsCase)
            var excluded: Set<Int> = []
            if !tables.isEmpty {
                let contents = ContentsIndex(lines: index.lines, labels: labels)
                let starts = index.lineStarts()
                var cursor = 0
                tables: for table in tables where !table.isEmpty {
                    // A table not found stops the search for the later ones, as before tables with formulas were read:
                    // a policy kept for compatibility and bounded work, not because a later table cannot be there. A
                    // search that ran out of work is not taken for a table not found.
                    let run: Range<Int>
                    if table.contains(where: \.hasFormula) {
                        switch index.firstRun(of: table, from: cursor, starts: starts, work: &work) {
                        case .found(let found): run = found
                        case .gaveUp: continue tables
                        case .notFound: break tables
                        }
                    } else {
                        guard let found = contents.firstRun(of: table.map(\.key), from: cursor) else { break }
                        run = found
                    }
                    excluded.formUnion(run)
                    cursor = run.upperBound
                }
            }
            self.excluded = excluded
            matches = index.headingMatches(excluding: excluded)
        }

        /// The lines of each heading, each found after the one before it.
        func forward() -> [Range<Int>?] {
            var matches = matches
            var cursor = 0
            return titles.map { id in
                while let first = matches[id]?.last, first.lowerBound < cursor { matches[id]?.removeLast() }
                guard let match = matches[id]?.popLast() else { return nil }
                cursor = match.upperBound
                return match
            }
        }

        /// For each heading, the end of the lines it may be looked for in: the first line of the next heading found
        /// after it, or the end of the text.
        private func bounds(of found: [Range<Int>?]) -> [Int] {
            var upper = Array(repeating: index.lines.count, count: found.count)
            for i in found.indices.dropLast().reversed() { upper[i] = found[i + 1]?.lowerBound ?? upper[i + 1] }
            return upper
        }

        /// Fills the headings not found with lines between the headings found around them.
        func fill(_ found: inout [Range<Int>?]) {
            let upper = bounds(of: found)
            var lower = 0
            for i in found.indices {
                if let match = found[i] {
                    lower = match.upperBound
                    continue
                }
                // The matches run from the last line to the first, so this is the first one at or after `lower`.
                guard let match = matches[titles[i]]?.last(where: { $0.lowerBound >= lower }),
                    match.upperBound <= upper[i]
                else { continue }
                found[i] = match
                lower = match.upperBound
            }
        }

        /// The least work each heading gets while the text's work lasts, so headings that are not on any page cannot
        /// use up the search of those after them.
        static let leastWorkPerHeading = 16

        /// Fills the headings not found by reading the lines between the headings found around them, a few lines
        /// joined at a time. Only lines whose letters begin as the heading's do are read, and each heading may only do
        /// its share of the work left.
        func fillLineByLine(_ found: inout [Range<Int>?], work: inout Work) {
            let upper = bounds(of: found)
            let starts = index.lineStarts()
            var waiting = found.indices.filter { found[$0] == nil && printed[$0].isSearchable }.count
            var lower = 0
            for i in found.indices {
                if let match = found[i] {
                    lower = match.upperBound
                    continue
                }
                let heading = printed[i]
                guard heading.isSearchable else { continue }
                let left = work.limit - work.done
                guard left > 0 else { return }
                let share = min(left, max(Self.leastWorkPerHeading, left / max(1, waiting)))
                waiting -= 1
                // The share holds inside the heading's matches too; when it runs out the next heading is looked for.
                let saved = work.narrow(to: work.done + share)
                defer { work.widen(to: saved) }
                guard lower < upper[i] else { continue }
                var match: Range<Int>?
                index.forEachCandidate(for: heading, in: lower..<upper[i], starts: starts) { start in
                    guard work.take() else { return false }
                    guard let end = index.ends(of: heading, from: start, excluding: excluded, work: &work).first,
                        end <= upper[i]
                    else { return true }
                    match = start..<end
                    return false
                }
                if let match {
                    found[i] = match
                    lower = match.upperBound
                }
            }
        }
    }

    /// Each complete spelling has one integer ID, including labels shared by several tables. A prefix also
    /// tells whether another printed line could complete a wrapped label.
    private struct Labels {
        struct Prefix {
            var next: [Character: Int] = [:]
            var complete = false
        }
        var prefixes = [Prefix()]

        mutating func insert(_ text: String) -> Int {
            var node = 0
            for character in text {
                if let next = prefixes[node].next[character] {
                    node = next
                } else {
                    let next = prefixes.count
                    prefixes[node].next[character] = next
                    prefixes.append(Prefix())
                    node = next
                }
            }
            prefixes[node].complete = node != 0
            return node
        }

        func advance(_ node: Int, by text: String) -> Int? {
            var node = node
            for character in text {
                guard let next = prefixes[node].next[character] else { return nil }
                node = next
            }
            return node
        }
    }

    private struct LineIndex {
        struct Line {
            let page: Int
            var ends: [Int: Int] = [:]
            let forms: [String]
        }
        var lines: [Line] = []

        init(pages: [String], labels: Labels, foldsCase: Bool) {
            for (page, text) in pages.enumerated() {
                var previous: [Int] = []
                var continued: [Int] = []
                var start = 0
                for raw in text.components(separatedBy: .newlines) {
                    let forms = Self.forms(of: raw, foldsCase: foldsCase)
                    guard !forms[0].isEmpty else { continue }
                    let line = lines.count
                    lines.append(Line(page: page, forms: forms))
                    // Check the adjacent pair even while a longer spelling is open. A failed wrap can end
                    // on the first line of the next real heading.
                    continued = extend(continued, from: start, by: forms[0], labels: labels)
                    let pair = extend(previous, from: line - 1, by: forms[0], labels: labels)
                    if continued.isEmpty {
                        start = line - 1
                        continued = pair
                    }
                    previous.removeAll(keepingCapacity: true)
                    for form in forms where !form.isEmpty {
                        guard let node = labels.advance(0, by: form) else { continue }
                        let prefix = labels.prefixes[node]
                        if prefix.complete { lines[line].ends[node] = line + 1 }
                        if !prefix.next.isEmpty && form.count >= 4 { previous.append(node) }
                    }
                }
            }
        }

        private mutating func extend(_ spellings: [Int], from start: Int, by text: String, labels: Labels)
            -> [Int]
        {
            var longer: [Int] = []
            for spelling in spellings {
                guard let node = labels.advance(spelling, by: text) else { continue }
                let prefix = labels.prefixes[node]
                if prefix.complete { lines[start].ends[node] = lines.count }
                if !prefix.next.isEmpty { longer.append(node) }
            }
            return longer
        }

        /// The most lines one heading is read from: a number set on a line of its own and a title wrapped over a few.
        static let joinedLines = 5

        /// Where the lines begin: for each first letter of a line's spellings, the lines in order.
        func lineStarts() -> [Character: [Int]] {
            var starts: [Character: [Int]] = [:]
            for (position, line) in lines.enumerated() {
                for first in Set(line.forms.compactMap(\.first)) { starts[first, default: []].append(position) }
            }
            return starts
        }

        /// Visits the lines in `range` the text can start at, in order, until `visit` returns false: those beginning
        /// with its first letter, or every line when it begins with a formula.
        fileprivate func forEachCandidate(
            for text: Printed, in range: Range<Int>, starts: [Character: [Int]], _ visit: (Int) -> Bool
        ) {
            guard let first = text.pieces[0].first else {
                for line in range where !visit(line) { return }
                return
            }
            guard let all = starts[first] else { return }
            var low = 0
            var high = all.count
            while low < high {
                let middle = (low + high) / 2
                if all[middle] < range.lowerBound { low = middle + 1 } else { high = middle }
            }
            var position = low
            while position < all.count, all[position] < range.upperBound, visit(all[position]) { position += 1 }
        }

        /// The lines after the last one `text` takes when it starts at `start`, on one page, fewest first: a formula
        /// can take a line's letters or a line of its own, so the text can end in more than one place. `work` counts
        /// the spellings compared.
        fileprivate func ends(of text: Printed, from start: Int, excluding excluded: Set<Int> = [], work: inout Work)
            -> [Int]
        {
            guard !excluded.contains(start) else { return [] }
            var found: [Int] = []
            for form in lines[start].forms where !form.isEmpty {
                var joined = form
                var next = start + 1
                while !work.isSpent {
                    if text.matches(joined, work: &work), !found.contains(next) { found.append(next) }
                    guard next - start < Self.joinedLines, text.mayGrow(joined), next < lines.count,
                        lines[next].page == lines[start].page, !excluded.contains(next)
                    else { break }
                    joined += lines[next].forms[0]
                    next += 1
                }
            }
            return found.sorted()
        }

        enum RunSearch {
            case found(Range<Int>)
            case notFound
            /// The search did the most work it may for the tables of one text.
            case gaveUp
        }

        /// The first run of lines at or after `cursor` that prints the entries of a table of contents in order, for a
        /// table with a formula in an entry. Every run is followed at once, entry by entry, keeping for each line it
        /// can reach the earliest start, so an entry that can end on more than one line is tried at each, and the
        /// lines an entry can end on are found once for each spelling and line. An entry that may print nothing that
        /// stays in the page's text (a symbol alone) may also take no line.
        fileprivate func firstRun(
            of entries: [Printed], from cursor: Int, starts: [Character: [Int]], work: inout Work
        ) -> RunSearch {
            let entries = Array(entries.drop(while: \.mayPrintNothing))
            // A table of symbols alone may take no line, so it is found where the search stands.
            guard let first = entries.first else { return .found(cursor..<cursor) }
            guard cursor < lines.count else { return .notFound }
            // The tables' limit holds inside the entries' matches too.
            let saved = work.narrow(to: Work.contentsLimit)
            defer { work.widen(to: saved) }
            func spent(_ work: Work) -> Bool { work.isSpent }
            var known: [String: [Int: [Int]]] = [:]
            func ends(of entry: Printed, from line: Int, work: inout Work) -> [Int] {
                if let ends = known[entry.source]?[line] { return ends }
                let ends = self.ends(of: entry, from: line, work: &work)
                if !work.isSpent { known[entry.source, default: [:]][line] = ends }
                return ends
            }
            var reach: [Int: Int] = [:]
            forEachCandidate(for: first, in: cursor..<lines.count, starts: starts) { start in
                guard work.take(), !spent(work) else { return false }
                for end in ends(of: first, from: start, work: &work) { reach[end] = min(reach[end] ?? start, start) }
                return true
            }
            if spent(work) { return .gaveUp }
            for entry in entries.dropFirst() {
                var next: [Int: Int] = [:]
                for (line, start) in reach {
                    guard work.take(), !spent(work) else { return .gaveUp }
                    if entry.mayPrintNothing { next[line] = min(next[line] ?? start, start) }
                    guard line < lines.count else { continue }
                    for end in ends(of: entry, from: line, work: &work) { next[end] = min(next[end] ?? start, start) }
                    if spent(work) { return .gaveUp }
                }
                guard !next.isEmpty else { return .notFound }
                reach = next
            }
            guard let run = reach.min(by: { ($0.value, $0.key) < ($1.value, $1.key) }) else { return .notFound }
            return .found(run.value..<run.key)
        }

        /// Index body matches only. A wrapped heading cannot continue through the start of a table.
        func headingMatches(excluding excluded: Set<Int>) -> [Int: [Range<Int>]] {
            var matches: [Int: [Range<Int>]] = [:]
            var nextExcluded = lines.count
            for line in lines.indices.reversed() {
                if excluded.contains(line) {
                    nextExcluded = line
                } else {
                    for (id, end) in lines[line].ends where end <= nextExcluded {
                        matches[id, default: []].append(line..<end)
                    }
                }
            }
            return matches
        }

        /// The line as it stands, and without a number when it has one: a theme can number a heading with a counter,
        /// which puts text in front of it on the page only.
        private static func forms(of line: String, foldsCase: Bool) -> [String] {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let number = trimmed.prefix { $0.isNumber || ".．、:：-)）(（".contains($0) }
            let rest = trimmed.dropFirst(number.count)
            let endsNumber = rest.first?.isWhitespace == true || number.last.map { !$0.isNumber } == true
            guard !number.isEmpty, !rest.isEmpty, endsNumber else { return [normalized(line, foldsCase: foldsCase)] }
            return [normalized(line, foldsCase: foldsCase), normalized(String(rest), foldsCase: foldsCase)]
        }
    }

    private struct ContentsIndex {
        let lines: [LineIndex.Line]
        let labels: Labels
        private var whole: [String: IndexSet] = [:]
        private var wrapped: [String: IndexSet] = [:]
        private var prefixStarts: [Int: IndexSet] = [:]

        init(lines: [LineIndex.Line], labels: Labels) {
            self.lines = lines
            self.labels = labels
            for (position, line) in lines.enumerated() {
                for form in line.forms {
                    whole[form, default: IndexSet()].insert(position)
                    if form.count >= 4 { wrapped[String(form.prefix(4)), default: IndexSet()].insert(position) }
                }
            }
            for (form, starts) in whole {
                if let node = labels.advance(0, by: form) { prefixStarts[node] = starts }
            }
        }

        /// Try master's first whole line or four-character wrap prefix after the previous table.
        func firstRun(of entries: [String], from cursor: Int) -> Range<Int>? {
            guard let first = entries.first else { return nil }
            let exact = whole[first] ?? IndexSet()
            let prefix = first.count > 4 ? wrapped[String(first.prefix(4))] ?? IndexSet() : IndexSet()
            func nextStart(from position: Int) -> Int? {
                [exact, prefix].compactMap { $0.integerGreaterThanOrEqualTo(position) }.min()
            }
            var candidate = nextStart(from: cursor)
            while let start = candidate, lines.count - start >= entries.count {
                let run = orderedRun(entries, from: start)
                if run.matched == entries.count { return start..<run.end }
                candidate = nextStart(from: start + 1)
                if let next = candidate, next < run.end {
                    return overlappingRun(entries, from: next, failedAt: run.matched, exact: exact, prefix: prefix)
                }
            }
            return nil
        }

        /// A numbered line can continue one run and start another. Keep all starts that can reach the
        /// next entry boundary, including both spellings. IndexSet shifts whole ranges of equal-width matches.
        private func overlappingRun(
            _ entries: [String], from lower: Int, failedAt pivot: Int,
            exact: IndexSet, prefix: IndexSet
        ) -> Range<Int>? {
            var upper = min(lines.count, lower + entries.count)
            while upper - lower >= entries.count {
                let window = lower..<upper
                var cache: [String: [Int: IndexSet]] = [:]
                func spans(of entry: String) -> [Int: IndexSet] {
                    if let known = cache[entry] { return known }
                    let spans = lineSpans(of: entry, in: window)
                    cache[entry] = spans
                    return spans
                }

                // The item that broke the first run must actually occur. Use its possible ends before
                // testing a long common suffix; e.g. ABABX followed by several hundred AB pairs.
                // Each preceding and following entry needs at least one physical line of its own.
                let lastPivot = upper - (entries.count - pivot)
                var suffix = IndexSet(integersIn: (lower + pivot)...lastPivot)
                for entry in entries[pivot...] {
                    var ends = IndexSet()
                    for (width, positions) in spans(of: entry) {
                        var next = suffix.intersection(positions)
                        next.shift(startingAt: 0, by: width)
                        ends.formUnion(next)
                    }
                    suffix = ends
                    if suffix.isEmpty { break }
                }
                for entry in entries.reversed() {
                    if suffix.isEmpty { break }
                    var starts = IndexSet()
                    for (width, positions) in spans(of: entry) {
                        var earlier = suffix
                        earlier.remove(integersIn: 0..<width)
                        earlier.shift(startingAt: width, by: -width)
                        starts.formUnion(earlier.intersection(positions))
                    }
                    suffix = starts
                }
                let start = [exact, prefix].compactMap { suffix.intersection($0).first }.min()
                if let start {
                    // The sets establish which start is first; replay it once to get its final line.
                    let run = orderedRun(entries, from: start)
                    if run.matched == entries.count { return start..<run.end }
                }
                // Earlier starts of the same entry finish no later: even its number-stripped spelling
                // starts before the next physical line. Thus the first window with a whole run is sufficient.
                if upper == lines.count { break }
                upper += min(upper - lower, lines.count - upper)
            }
            return nil
        }

        /// Master's comparisons in order. Only the final boundary is needed to exclude a complete run.
        private func orderedRun(_ entries: [String], from start: Int) -> (end: Int, matched: Int) {
            var line = start
            var matched = 0
            for entry in entries {
                guard line < lines.count else { break }
                if lines[line].forms.contains(entry) {
                    line += 1
                } else if let end = endOfWrappedHeading(entry, from: line) {
                    line = end
                } else {
                    break
                }
                matched += 1
            }
            return (line, matched)
        }

        /// A printed prefix can wrap across several lines. Record the same end that the ordered check
        /// would take at that start, including its preference for a whole-line spelling.
        private func lineSpans(of entry: String, in window: Range<Int>) -> [Int: IndexSet] {
            let exact = whole[entry] ?? IndexSet()
            var spans = [1: exact.intersection(IndexSet(integersIn: window))]
            var node = 0
            for character in entry {
                if let positions = prefixStarts[node] {
                    for start in positions[positions.indexRange(in: window)] where !exact.contains(start) {
                        if let end = endOfWrappedHeading(entry, from: start), end <= window.upperBound {
                            spans[end - start, default: IndexSet()].insert(start)
                        }
                    }
                }
                guard let next = labels.prefixes[node].next[character] else { break }
                node = next
            }
            return spans
        }

        /// The index after the last line of a heading that wraps from `start`. It stays on one page.
        private func endOfWrappedHeading(_ target: String, from start: Int) -> Int? {
            for form in lines[start].forms where target.hasPrefix(form) {
                var joined = form
                var index = start + 1
                while index < lines.count, lines[index].page == lines[start].page {
                    joined += lines[index].forms[0]
                    index += 1
                    if joined == target { return index }
                    guard target.hasPrefix(joined) else { break }
                }
            }
            return nil
        }
    }

    /// The level of the chapters: the largest headings, unless the largest is a single title over everything else.
    public static func chapterLevel(of levels: [Int]) -> Int? {
        guard let top = levels.min() else { return nil }
        guard levels.filter({ $0 == top }).count == 1, let next = levels.filter({ $0 > top }).min() else { return top }
        return next
    }

    /// The pages that end a chapter. A chapter that opens a page leaves the page before it as the end of the one
    /// before; one that starts halfway down a page shares that page with it.
    public static func chapterEnds(of headings: [DocumentHeading], pages: [Int?], inPageTexts texts: [String]) -> Set<
        Int
    > {
        var opening: [Int: Bool] = [:]
        let levels = headings.enumerated().map { index, heading -> (level: Int, page: Int?) in
            if pages.indices.contains(index), let page = pages[index], texts.indices.contains(page) {
                opening[index] = opens(texts[page], with: heading)
            }
            return (heading.level, pages.indices.contains(index) ? pages[index] : nil)
        }
        return chapterEnds(of: levels) { opening[$0] ?? true }
    }

    /// The pages that end a chapter of a PDF, from its bookmarks, which point at the page a chapter opens.
    public static func chapterEnds(of entries: [OutlineEntry]) -> Set<Int> {
        chapterEnds(of: entries.map { ($0.level, $0.pageIndex) }) { _ in true }
    }

    private static func chapterEnds(of headings: [(level: Int, page: Int?)], opensPage: (Int) -> Bool) -> Set<Int> {
        guard let level = chapterLevel(of: headings.map(\.level)) else { return [] }
        let chapters = headings.indices.filter { headings[$0].level == level }
        var ends: Set<Int> = []
        for index in chapters.dropFirst() {
            guard let page = headings[index].page else { continue }
            let end = opensPage(index) ? page - 1 : page
            if end >= 0 { ends.insert(end) }
        }
        return ends
    }

    /// Whether a heading stands first on a page. A theme can put a number in front of it, so the line only has to
    /// hold the heading; a long heading wraps, so it may also go on past the line. A heading with a formula has to be
    /// read from the page's first lines as a whole, the formula's place holding only letters it can print.
    private static func opens(_ text: String, with heading: DocumentHeading) -> Bool {
        let printed = Printed(heading.printedText, foldsCase: true)
        let lines = text.components(separatedBy: .newlines).lazy.map { normalized($0, foldsCase: true) }
        guard let first = lines.first(where: { !$0.isEmpty }) else { return false }
        guard printed.hasFormula else {
            return !printed.key.isEmpty && (first.contains(printed.key) || printed.key.hasPrefix(first))
        }
        let opening = text.components(separatedBy: .newlines).lazy.filter {
            !normalized($0, foldsCase: true).isEmpty
        }.prefix(LineIndex.joinedLines)
        let index = LineIndex(pages: [opening.joined(separator: "\n")], labels: Labels(), foldsCase: true)
        var work = Work(limit: Work.openingLimit)
        return !index.lines.isEmpty && !index.ends(of: printed, from: 0, work: &work).isEmpty
    }

    public static func entries(
        of headings: [DocumentHeading], inPageTexts pages: [String], contentsEntries: [String] = []
    ) -> [OutlineEntry] {
        zip(headings, self.pages(of: headings, inPageTexts: pages, contentsEntries: contentsEntries)).map {
            heading, page in
            OutlineEntry(level: heading.level, title: heading.text, pageIndex: page)
        }
    }

    /// The entry the reader is in on `page`: the last one that started by then.
    public static func currentEntry(in entries: [OutlineEntry], page: Int) -> Int? {
        entries.lastIndex { entry in entry.pageIndex.map { $0 <= page } ?? false }
    }

    /// The entry the reader is in at `spot`: the last one that started above it. An entry on the spot's page starts
    /// at its `tops` fraction of the page, or at the page's top where its place on the page is not known. Where the
    /// page is laid out in `regions` (columns), an entry in an earlier block started however low it stands.
    public static func currentEntry(
        in entries: [OutlineEntry], at spot: ReadingSpot, tops: [Int: Double], regions: [ReadingRegion] = []
    ) -> Int? {
        let block = regions.isEmpty ? nil : ReadingRegion.index(of: spot, in: regions)
        return entries.indices.last { started(entries, $0, at: spot, tops: tops, block: block) }
    }

    public static func currentChapter(
        in entries: [OutlineEntry], at spot: ReadingSpot, tops: [Int: Double], regions: [ReadingRegion] = []
    ) -> Int? {
        guard let level = chapterLevel(of: entries.map(\.level)) else { return nil }
        let block = regions.isEmpty ? nil : ReadingRegion.index(of: spot, in: regions)
        return entries.indices.last {
            entries[$0].level == level && started(entries, $0, at: spot, tops: tops, block: block)
        }
    }

    private static func started(
        _ entries: [OutlineEntry], _ index: Int, at spot: ReadingSpot, tops: [Int: Double], block: Int?
    ) -> Bool {
        guard let page = entries[index].pageIndex else { return false }
        if page != spot.page { return page < spot.page }
        let top = tops[index] ?? entries[index].topFraction ?? 0
        if let block, let region = entries[index].region, region != block { return region < block }
        return top <= spot.fraction
    }

    /// The lines of a page's text where `titles` stand as headings, in order, each after the one before: a line that
    /// is the title, with only a number in front of it, or the first of the lines a long title wraps over. A sentence
    /// that mentions a title or starts with it ("結論は後述します" for "結論") is not a heading line.
    /// Spaces do not count. A title no heading line holds gets nil. The page's text is split once, whatever the count.
    public static func headingLines(of titles: [String], inPageText text: String) -> [NSRange?] {
        let string = text as NSString
        var lines: [(range: NSRange, units: [UInt16])] = []
        string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: .byLines) {
            line, range, _, _ in
            let units = Array((line ?? "").utf16.filter { !isSpace($0) })
            if !units.isEmpty { lines.append((range, units)) }
        }
        var cursor = 0
        return titles.map { title in
            let wanted = Array(title.utf16.filter { !isSpace($0) })
            guard !wanted.isEmpty, cursor < lines.count else { return nil }
            for index in cursor..<lines.count {
                guard let used = headingLineCount(lines[index...].map(\.units), of: wanted) else { continue }
                cursor = index + used
                return lines[index].range
            }
            return nil
        }
    }

    /// The marks a heading's number or bullet is made of ("1.2", "第3章", "IV.", "§").
    private static func isNumbering(_ unit: UInt16) -> Bool {
        guard let scalar = Unicode.Scalar(unit) else { return false }
        return scalar.properties.numericType != nil || ".-–—:)(（）．・§#*".unicodeScalars.contains(scalar)
            || "第章節部条IVXivx".unicodeScalars.contains(scalar)
    }

    /// How many lines, from the first of `lines`, set `title` as a heading: the title alone on the line, after a
    /// number at most, or a long title wrapped over the next lines and whole once they are joined. Nil when the first
    /// line is not a heading of it: a sentence that starts with the title ("結論です。") or with its first words
    /// ("重要事項" before "は以下のとおりです。" for "重要事項のまとめ") is body text.
    private static func headingLineCount(_ lines: [[UInt16]], of title: [UInt16]) -> Int? {
        guard let line = lines.first else { return nil }
        for start in 0..<min(line.count, 8) {
            if start > 0, !isNumbering(line[start - 1]) { break }
            var joined = Array(line[start...])
            var used = 1
            while joined.count < title.count, title.starts(with: joined), used < min(lines.count, 4) {
                joined += lines[used]
                used += 1
            }
            if joined == title { return used }
        }
        return nil
    }

    private static func isSpace(_ unit: UInt16) -> Bool {
        unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0D || unit == 0xA0 || unit == 0x3000
    }

    public static func currentChapter(in entries: [OutlineEntry], page: Int) -> Int? {
        guard let level = chapterLevel(of: entries.map(\.level)) else { return nil }
        return entries.lastIndex { entry in
            entry.level == level && (entry.pageIndex.map { $0 <= page } ?? false)
        }
    }

    /// Only letters and digits take part: a PDF's text can come back with its own ligatures and widths, and WebKit's
    /// PDF returns an em dash as a combining stroke, which `CharacterSet.alphanumerics` would keep. With `foldsCase`,
    /// case does not take part either; folding can leave a letter as its base and a combining mark (ǰ, ΐ), so the
    /// marks are composed again before the filter drops them.
    fileprivate static func normalized(_ text: String, foldsCase: Bool = false) -> String {
        var text = text.precomposedStringWithCompatibilityMapping
        if foldsCase {
            text = text.folding(options: .caseInsensitive, locale: nil).precomposedStringWithCanonicalMapping
        }
        return String(
            text.unicodeScalars
                .filter { $0.properties.isAlphabetic || $0.properties.numericType != nil }
                .map(Character.init))
    }
}

/// What the tray tells about a text: its headings, its amount of text, and its own page breaks.
public struct DocumentFacts: Equatable, Sendable {
    public var title: String?
    public var headings: [DocumentHeading]
    public var statistics: DocumentStatistics
    /// How often each page break syntax stands in the text.
    public var pageBreakCounts: [PageBreakSyntax: Int]
    public var thematicBreakCount: Int
    public var offersLaTeXComposition = false
    public var latexRecognition: LaTeXRecognition?
    /// The language a source file was told to be from its decoded text, by the conversion that drew it.
    public var sourceLanguage: SourceLanguage?
    public var orgInstructions: OrgFileInstructions?
    public var beamerPageSize: CGSize?
    public var unsupportedBeamerTheme: String?
    public var unreadableBeamerFrames = 0
    public var continuedBeamerFrames = 0
    /// Source frame numbers survive both overlay expansion and measured page continuation.
    public var beamerPageFrames: [Int] = []
    /// The logical page of each heading, by id, where the layout measured it. Vertical pages cannot be read back
    /// in reading order, so their headings are placed by where they were laid out rather than found in the text.
    public var headingPages: [String: Int] = [:]
    /// Where the compositor put each heading on a page it laid out in blocks (`pageRegions`): the block and how far
    /// down the page, by heading id.
    public var headingRegions: [String: ReadingRegion.Place] = [:]
    /// The blocks of each page the LaTeX column compositor laid out in columns, in reading order.
    public var pageRegions: [Int: [ReadingRegion]] = [:]
    /// Whether the headings without a measured page are still found in the pages' text. Columns composed by the
    /// LaTeX flow are measured, but a title without an id is not, and its page reads in order.
    public var searchesUnmeasuredHeadings = false

    /// The headings' entries, placed by their measured pages and otherwise found in the pages' text.
    public func outlineEntries(inPageTexts pages: [String], contentsEntries: [String] = []) -> [OutlineEntry] {
        var entries = DocumentOutline.entries(
            of: headings, inPageTexts: headingPages.isEmpty || searchesUnmeasuredHeadings ? pages : [],
            contentsEntries: contentsEntries)
        for index in entries.indices {
            guard let id = headings[index].id, let page = headingPages[id] else { continue }
            entries[index].pageIndex = page
            if let place = headingRegions[id] {
                entries[index].region = place.region
                entries[index].topFraction = place.top
            }
        }
        return entries
    }
    private var beamerSectionFrames: [Int] = []
    public var beamerOutline: [OutlineEntry]? {
        guard beamerPageSize != nil else { return nil }
        var page = 0
        return zip(headings, beamerSectionFrames).map { heading, frame in
            // A mode can omit the first frame of a section. Its anchor moves to the next printed frame.
            while page < beamerPageFrames.count, beamerPageFrames[page] < frame { page += 1 }
            return OutlineEntry(
                level: heading.level, title: heading.text, pageIndex: page < beamerPageFrames.count ? page : nil)
        }
    }
    public var coalescesContentsInLegacy: Bool
    public var inTextNumberMarker: String?
    public var inTextContentsMarker: String?
    public var numberInstructions: ReadingFileInstructions
    public var contentsInstructions: ReadingFileInstructions
    var proposedLeadDepth: Int?
    /// The lead list in print order, independent of the full outline used for bookmarks and page lookup.
    public var leadEntries: [DocumentHeading]?
    public var contentsKinds: Set<ReaderContentsKind>
    public var visibleContentsEntries: [String] = []
    public var hasSourceContents: Bool

    public init(fragment: HTMLFragment) {
        offersLaTeXComposition = fragment.latexClass?.offersCompositionChoice == true
        latexRecognition = fragment.latexClass?.recognition
        coalescesContentsInLegacy = fragment.coalescesContentsInLegacy
        inTextNumberMarker = fragment.inTextNumberMarker
        inTextContentsMarker = fragment.inTextContentsMarker
        numberInstructions = fragment.numberInstructions
        contentsInstructions = fragment.contentsInstructions
        proposedLeadDepth = fragment.proposedLeadContents?.depth
        leadEntries = fragment.leadEntries
        contentsKinds = fragment.sourceContentsKinds
        orgInstructions = fragment.orgInstructions
        sourceLanguage = fragment.sourceLanguage
        title = fragment.title
        beamerPageSize = fragment.latexClass?.beamerPageSize
        unsupportedBeamerTheme = fragment.latexClass?.unsupportedBeamerTheme
        unreadableBeamerFrames = fragment.latexClass?.unreadableBeamerFrames ?? 0
        if let info = fragment.latexClass, info.beamerPageSize != nil {
            headings = info.beamerSections.map { DocumentHeading(level: $0.level, text: $0.title, id: $0.id) }
            beamerSectionFrames = info.beamerSections.map(\.firstFrame)
        } else if fragment.sourceLanguage?.id == "diff", let source = fragment.sourceText {
            headings = UnifiedDiff(source, collectsRows: false).sections.map {
                DocumentHeading(level: $0.level, text: $0.title, id: "surimono-diff-\($0.line)")
            }
        } else {
            headings = DocumentOutline.headings(inHTML: fragment.body)
        }
        statistics = DocumentStatistics(html: fragment.body)
        var counts: [PageBreakSyntax: Int] = [:]
        for syntax in PageBreakSyntax.allCases {
            let count = fragment.body.components(separatedBy: "data-syntax=\"\(syntax.rawValue)\"").count - 1
            if count > 0 { counts[syntax] = count }
        }
        pageBreakCounts = counts
        thematicBreakCount = fragment.body.components(separatedBy: "<hr").count - 1
        hasSourceContents = fragment.body.contains("<nav class=\"toc\"")
    }
}

/// What the reader may want to know before printing: an amount of text that also makes sense for Japanese.
public struct DocumentStatistics: Equatable, Sendable {
    /// Characters of text, without white space.
    public var characters: Int

    /// Silent reading of Japanese is commonly put at around 500 characters a minute.
    public var readingMinutes: Int { characters == 0 ? 0 : max(1, Int((Double(characters) / 500).rounded())) }

    public init(characters: Int) { self.characters = characters }

    /// Two pages to a sheet.
    public static func duplexSheets(pageCount: Int) -> Int { (pageCount + 1) / 2 }

    public init(html: String) {
        characters = DocumentOutline.plainText(ofHTML: html).unicodeScalars.reduce(into: 0) { count, scalar in
            if !CharacterSet.whitespacesAndNewlines.contains(scalar) { count += 1 }
        }
    }
}
