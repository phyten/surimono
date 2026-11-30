import Foundation

/// External records are collected during reading and selected only after the last citation.
final class LaTeXBibliography {
    struct Record {
        let type: String
        let fields: [String: String]
    }
    var records: [String: Record] = [:]
    var fileOrder: [String] = []
    // BibTeX's built-in month strings remain overridable by a database's own @string entries.
    private static let months = [
        "jan": "January", "feb": "February", "mar": "March", "apr": "April", "may": "May", "jun": "June",
        "jul": "July", "aug": "August", "sep": "September", "oct": "October", "nov": "November", "dec": "December",
    ]
    private static let shortMonths = [
        "jan": "Jan.", "feb": "Feb.", "mar": "Mar.", "apr": "Apr.", "aug": "Aug.",
        "sep": "Sept.", "oct": "Oct.", "nov": "Nov.", "dec": "Dec.",
    ]
    var strings: [String: String] = [:]

    func expansion(of key: String) -> String? {
        strings[key] ?? (style == "abbrv" ? Self.shortMonths[key] : nil) ?? Self.months[key]
    }
    var printCount = 0
    var usesBibTeXBlocks = false
    var printedHeadings: [(html: String, lineParameters: String)] = []
    var wantsAll = false
    var citationOrder: [String] = []
    private var seen: Set<String> = []
    var style = ""
    var authorYearOption: Bool?
    var parentheticalCite = false
    var linksTextualAuthors = false
    var natbib = false
    var sortsAndCompresses = false
    var hasManualBibliography = false
    var startsBlocksAsParagraphs = false
    /// Set for a Japanese Markdown document: names all written in kanji or kana are listed with a nakaguro, as
    /// Japanese reference lists do, rather than with BibTeX's English "and".
    var joinsWideNames = false
    private var manualSquareBrackets: Bool?
    struct ManualLabel {
        let author: String
        let year: String
        let fullAuthor: String

        init?(_ source: String) {
            // mnras.bst and other author-year styles write `\protect\citeauthoryear{full}{short}{year}`
            // (or `{short}{year}`) where natbib's own styles write `Short(Year)Full`.
            if let range = source.range(of: "\\citeauthoryear") {
                let groups = Self.groups(source[range.upperBound...])
                guard groups.count >= 2, let year = groups.last, !year.isEmpty else { return nil }
                let short = groups[groups.count - 2]
                guard !short.isEmpty else { return nil }
                self.author = short
                self.year = year
                let full = groups.count >= 3 ? groups[0].trimmingCharacters(in: CharacterSet(charactersIn: ", ")) : ""
                fullAuthor = full.isEmpty ? short : full
                return
            }
            guard let open = source.firstIndex(of: "("),
                let close = source[open...].firstIndex(of: ")")
            else { return nil }
            author = source[..<open].trimmingCharacters(in: .whitespacesAndNewlines)
            year = source[source.index(after: open)..<close].trimmingCharacters(in: .whitespacesAndNewlines)
            let long = source[source.index(after: close)...].trimmingCharacters(in: .whitespacesAndNewlines)
            fullAuthor = long.isEmpty ? author : long
            guard !author.isEmpty, !year.isEmpty else { return nil }
        }

        /// Up to three consecutive brace groups, each without its outer braces.
        private static func groups(_ text: Substring) -> [String] {
            var result: [String] = []
            var depth = 0
            var current = ""
            for character in text {
                if depth == 0 {
                    if character == "{" {
                        depth = 1
                        current = ""
                    } else if !character.isWhitespace {
                        break
                    }
                    continue
                }
                if character == "{" { depth += 1 }
                if character == "}" {
                    depth -= 1
                    if depth == 0 {
                        result.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                        if result.count == 3 { break }
                        continue
                    }
                }
                current.append(character)
            }
            return result
        }
    }
    var fullAuthors: [String: String] = [:]
    private var squareBrackets: Bool?
    private var nameYearSeparator: String?
    var citationOrderOverride: Bool?
    var citationLabels: [String: (author: String, year: String)] = [:]

    var authorYear: Bool {
        authorYearOption
            ?? (style.hasPrefix("authoryear")
                || ["apalike", "chicago", "harvard", "agsm", "dcu", "kluwer", "aa"].contains(style)
                || style.hasSuffix("nat") || natbib && style.isEmpty)
    }

    private var natbibStyle: Bool { natbib && ["plainnat", "unsrtnat", "abbrvnat"].contains(style) }
    var usesSquareBrackets: Bool {
        if natbib && hasManualBibliography {
            return manualSquareBrackets ?? natbibStyle
        }
        return squareBrackets ?? (!authorYear || natbibStyle)
    }
    var multipleCitationSeparator: String { natbibStyle || ["agsm", "kluwer"].contains(style) ? ", " : "; " }

    var authorYearSeparator: String {
        if let nameYearSeparator { return nameYearSeparator }
        // natbib.sty's named punctuation and biblatex's nameyeardelim differ even for the same authors.
        if ["agsm", "kluwer", "aa"].contains(style) || style.hasPrefix("authoryear") && !natbib { return " " }
        return style == "dcu" ? "; " : ", "
    }

    func applyConferenceDefaults(authorYear: Bool, compress: Bool = false, separator: String? = nil) {
        if authorYearOption == nil { authorYearOption = authorYear }
        if squareBrackets == nil { squareBrackets = manualSquareBrackets ?? (authorYearOption == false) }
        if manualSquareBrackets == nil { manualSquareBrackets = squareBrackets }
        if nameYearSeparator == nil { nameYearSeparator = separator }
        if compress { sortsAndCompresses = true }
    }

    func applyNatbibOptions(_ options: [String], packageDefaults: Bool = true) {
        for option in options {
            if packageDefaults && ["numbers", "authoryear"].contains(option) {
                manualSquareBrackets = option == "numbers"
            }
            if option == "square" || option == "round" { manualSquareBrackets = option == "square" }
            if packageDefaults && option == "openbib" { startsBlocksAsParagraphs = true }
            if option == "sort&compress" { sortsAndCompresses = true }
            if option == "authoryear" { authorYearOption = true }
            if option == "numbers" || option == "super" { authorYearOption = false }
            if option == "square" || option == "round" { squareBrackets = option == "square" }
            if option.hasPrefix("aysep=") {
                nameYearSeparator =
                    HTML.escape(String(option.dropFirst(6)).trimmingCharacters(in: CharacterSet(charactersIn: "{}")))
                    + " "
            }
        }
    }

    func remember(_ keys: [String]) {
        for key in keys where seen.insert(key).inserted { citationOrder.append(key) }
    }

    func render(in document: LaTeXDocument, heading customHeading: String? = nil) -> String {
        guard !records.isEmpty else { return "" }
        // Unsorted styles follow the first citation, then append uncited records in file order for \nocite{*}.
        // Sort only the selected records, preserving the citation order when two authors have the same name.
        let keys = citationOrder + (wantsAll ? fileOrder.filter { !seen.contains($0) } : [])
        let marksBlocks = usesBibTeXBlocks && document.composesEnglishParagraphs
        let openBlocks = marksBlocks && document.opensBibliographyBlocks
        let blockAttribute = openBlocks ? " data-latex-openbib" : ""
        var selected: [(key: String, entry: Entry)] = []
        for key in keys {
            guard let record = records[key] else { continue }
            var fields = record.fields
            if let parent = fields["crossref"].flatMap({ records[$0]?.fields }) {
                // One inheritance step handles proceedings and avoids following crossref cycles.
                for (field, value) in parent where fields[field] == nil {
                    guard document.reserveExpansion(characters: value.utf8.count) else { break }
                    fields[field] = value
                }
                if fields["booktitle"] == nil, let title = parent["title"],
                    document.reserveExpansion(characters: title.utf8.count)
                {
                    fields["booktitle"] = title
                }
            }
            guard document.reserveExpansion() else { break }
            selected.append(
                (
                    key,
                    Entry(fields, key: key, type: record.type, alpha: style == "alpha", joinsWideNames: joinsWideNames)
                ))
        }
        let citationOrdered =
            citationOrderOverride ?? (style.hasPrefix("unsrt") || style == "none" || style.isEmpty && !authorYear)
        if !citationOrdered {
            selected = selected.sorted { $0.entry.sortKey < $1.entry.sortKey }
        }
        guard !selected.isEmpty else { return "" }
        // Markdown supplies its title here. LaTeX captures each title at the print command,
        // before a later language switch or macro redefinition can change it.
        var html = customHeading.map { "<h2 class=\"latex-bibliography-heading\">\(HTML.escape($0))</h2>\n" } ?? ""
        var labels: [String]
        if authorYear {
            let separator = authorYearSeparator
            labels = selected.map {
                [$0.entry.shortAuthor, $0.entry.year].filter { !$0.isEmpty }.joined(separator: separator)
            }
            html += "<ol class=\"latex-bibliography latex-author-year\">\n"
        } else {
            if style == "alpha" {
                let bases = selected.map(\.entry.alphaLabel)
                let totals = bases.reduce(into: [:]) { counts, label in counts[label, default: 0] += 1 }
                var used: [String: Int] = [:]
                labels = bases.map { base in
                    guard totals[base, default: 0] > 1 else { return base }
                    let index = used[base, default: 0]
                    used[base] = index + 1
                    return base + Self.letterSuffix(index)
                }
            } else {
                labels = selected.indices.map { String($0 + 1) }
            }
            if style == "alpha" {
                html += "<ol class=\"latex-bibliography latex-alpha\">\n"
            } else {
                let width = labels.map(\.count).max() ?? 1
                let sample = marksBlocks ? " data-latex-bib-sample=\"[\(labels.count)]\"" : ""
                html +=
                    "<ol class=\"latex-bibliography latex-numbered\" style=\"--latex-label-digits: \(width)ch\"\(sample)>\n"
            }
        }
        for (position, item) in selected.enumerated() {
            let id = "bib-db-\(position + 1)"
            let entry = item.entry
            let label = authorYear ? labels[position] : HTML.escape(labels[position])
            let printed = document.classInfo.journalStyle?.bibliographyLabel(label) ?? "[\(label)]"
            let marker = authorYear ? "" : "<span class=\"bib-label\">\(printed)</span> "
            let separator = marksBlocks ? "<span data-latex-newblock=\"space\"> </span>" : " "
            let text: String
            let usesLabelColumn = style == "alpha" && !authorYear
            if openBlocks {
                // Alpha's grid owns the label column, even when a citation has multiple blocks.
                let paragraphs = entry.blocks.enumerated().map { index, block in
                    let inlineLabel = index == 0 && !usesLabelColumn ? marker : ""
                    return "<p>\(inlineLabel)\(block)</p>"
                }.joined()
                text = usesLabelColumn ? marker + paragraphs : paragraphs
            } else {
                let blocks = entry.blocks.joined(separator: separator)
                text = marker + (usesLabelColumn ? "<span>\(blocks)</span>" : blocks)
            }
            let row = "<li id=\"\(id)\"\(blockAttribute)>\(text)</li>\n"
            guard document.reserveExpansion(characters: row.utf8.count) else { break }
            document.bibliography[item.key] = (label, printCount > 0 ? id : "")
            citationLabels[item.key] = (entry.shortAuthor, entry.year)
            html += row
        }
        return html + "</ol>\n"
    }

    private static func letterSuffix(_ index: Int) -> String {
        var n = index
        var suffix = ""
        repeat {
            suffix = String(UnicodeScalar(UInt8(97 + n % 26))) + suffix
            n = n / 26 - 1
        } while n >= 0
        return suffix
    }

    private struct Entry {
        let blocks: [String]
        let shortAuthor: String
        let year: String
        let sortKey: String
        let alphaLabel: String

        init(_ fields: [String: String], key: String, type: String, alpha: Bool, joinsWideNames: Bool = false) {
            let authors = LaTeXBibText.names(fields["author"] ?? "")
            let editors = LaTeXBibText.names(fields["editor"] ?? "")
            let citedNames = authors.isEmpty ? editors : authors
            let organization =
                ["manual", "proceedings"].contains(type) ? LaTeXBibText.decode(fields["organization"] ?? "") : ""
            let first = citedNames.first?.family ?? (organization.isEmpty ? key : organization)
            func wide(_ names: [(family: String, printedHTML: String)]) -> Bool {
                joinsWideNames && !names.isEmpty
                    && names.allSatisfy { !$0.family.isEmpty && $0.family.allSatisfy(MarkdownConverter.isWide) }
            }
            let short =
                citedNames.count >= 3 || citedNames.last?.family == "et al."
                ? first + " et al." : citedNames.map(\.family).joined(separator: wide(citedNames) ? "・" : " and ")
            shortAuthor = HTML.escape(short.isEmpty ? first : short)
            func field(_ name: String, sentenceCase: Bool = false) -> String {
                LaTeXBibText.decode(fields[name] ?? "", html: true, sentenceCase: sentenceCase)
            }
            func nameList(_ names: [(family: String, printedHTML: String)]) -> String {
                let words = names.map(\.printedHTML)
                guard let last = words.last else { return "" }
                if words.count == 1 { return last }
                if wide(names) { return words.joined(separator: "・") }
                if last == "et al." { return words.dropLast().joined(separator: ", ") + " " + last }
                return words.dropLast().joined(separator: ", ") + (words.count > 2 ? ", and " : " and ") + last
            }

            year = field("year").isEmpty ? String(field("date").prefix(4)) : field("year")
            var order = first
            if alpha {
                // alpha.bst uses at most three authors plus a plus sign when there are more than four.
                let labelNames =
                    type == "proceedings"
                    ? editors
                    : authors.isEmpty && ["book", "inbook"].contains(type) ? editors : authors
                let families = labelNames.map(\.family)
                let prefix: String
                if families.count <= 1 {
                    let organizationKey =
                        organization.hasPrefix("The ") ? String(organization.dropFirst(4)) : organization
                    let fallback =
                        fields["key"].map { LaTeXBibText.decode($0) }
                        ?? (organizationKey.isEmpty ? key : organizationKey)
                    prefix = String((families.first ?? fallback).prefix(3))
                } else {
                    let included = families.prefix(families.count > 4 ? 3 : families.count)
                    prefix =
                        included.map { $0 == "et al." ? "+" : String($0.prefix(1)) }.joined()
                        + (families.count > 4 ? "+" : "")
                }
                let rawYear = LaTeXBibText.decode(fields["year"] ?? "")
                alphaLabel = prefix + rawYear.suffix(2)
                var sortTitle = LaTeXBibText.decode(fields["title"] ?? "")
                if let article = ["The ", "An ", "A "].first(where: { sortTitle.hasPrefix($0) }) {
                    sortTitle.removeFirst(article.count)
                }
                let authorOrder = labelNames.map { $0.family + " " + $0.printedHTML }.joined(separator: " ")
                order = [prefix, rawYear, authorOrder, sortTitle].joined(separator: "\u{1F}")
            } else {
                alphaLabel = ""
            }
            sortKey = order.folding(
                options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            let publication = LaTeXBibPublication(type: type, fields: fields)
            let editorCredit =
                editors.isEmpty ? "" : nameList(editors) + (editors.count == 1 ? ", editor" : ", editors")
            var pieces = publication.blocks(authors: nameList(authors), editors: editorCredit, year: year)
            for key in ["doi", "url"] {
                guard let value = fields[key], !value.isEmpty else { continue }
                let raw = value.replacingOccurrences(of: "\\_", with: "_").replacingOccurrences(of: "\\%", with: "%")
                    .replacingOccurrences(of: "\\&", with: "&")
                let url = key == "doi" && !raw.hasPrefix("https://") ? "https://doi.org/" + raw : raw
                let label = HTML.escape(raw)
                if let scheme = URL(string: url)?.scheme?.lowercased(), ["http", "https"].contains(scheme) {
                    pieces.append("<a href=\"\(HTML.escape(url))\">\(label)</a>")
                } else {
                    pieces.append(label)
                }
            }
            // A title's italic closing tag can follow its final punctuation. Inspect its visible
            // ending when adding the period between plain.bst blocks.
            blocks = pieces.filter { !$0.isEmpty }.map { piece in
                let punctuated = piece.range(of: #"[.?!](?:</[a-z]+>)*$"#, options: .regularExpression) != nil
                return punctuated ? piece : piece + "."
            }
        }
    }
}

/// The standard style joins fields inside a sentence with commas and starts a new block with
/// a period. Keeping the blocks as separate strings makes optional fields disappear with their
/// punctuation, e.g. the organization precedes the date only when a conference has no address.
private struct LaTeXBibPublication {
    let type: String
    let fields: [String: String]

    private func field(_ name: String, sentenceCase: Bool = false) -> String {
        LaTeXBibText.decode(fields[name] ?? "", html: true, sentenceCase: sentenceCase)
    }

    private func joined(_ parts: String..., separator: String = ", ") -> String {
        parts.filter { !$0.isEmpty }.joined(separator: separator)
    }

    private func italic(_ text: String) -> String { text.isEmpty ? "" : "<em>\(text)</em>" }

    private func labelled(_ label: String, _ value: String) -> String {
        value.isEmpty ? "" : "\(label) \(value)"
    }

    private var volumeAndSeries: String {
        let volume = field("volume")
        guard !volume.isEmpty else { return "" }
        return joined("volume " + volume, italic(field("series")), separator: " of ")
    }

    private func numberAndSeries(atStart: Bool) -> String {
        guard field("volume").isEmpty else { return "" }
        let number = field("number")
        return joined(labelled(atStart ? "Number" : "number", number), field("series"), separator: " in ")
    }

    private var rawPages: String {
        field("pages").replacingOccurrences(of: #"-+"#, with: "–", options: .regularExpression)
    }

    private var pages: String {
        let value = rawPages
        let multiple = value.contains { "–—,+".contains($0) }
        return labelled(multiple ? "pages" : "page", value)
    }

    private var chapterPages: String {
        let chapterType = field("type")
        let chapter = labelled(chapterType.isEmpty ? "chapter" : chapterType.lowercased(), field("chapter"))
        return joined(chapter, pages)
    }

    private func edition(afterPreviousField: Bool) -> String {
        var text = field("edition", sentenceCase: true)
        guard !text.isEmpty else { return "" }
        if afterPreviousField { text = text.prefix(1).lowercased() + text.dropFirst() }
        return text + " edition"
    }

    private func container(editors: String) -> String {
        let book = italic(field("booktitle"))
        return book.isEmpty ? "" : "In " + joined(editors, book)
    }

    /// Both proceedings forms place the address and date together. When an address is present
    /// the society and publisher follow the date in their own sentence, as in plain.bst.
    private func proceedings(_ title: String, organization: String, date: String) -> [String] {
        let publisher = field("publisher")
        let address = field("address")
        let producers = joined(organization, publisher)
        if !address.isEmpty { return [joined(title, address, date), producers] }
        return producers.isEmpty ? [joined(title, date)] : [title, joined(producers, date)]
    }

    func blocks(authors: String, editors: String, year: String) -> [String] {
        let date = joined(field("month"), year, separator: " ")
        let standalone = ["book", "inbook", "manual", "phdthesis", "proceedings"].contains(type)
        let title = standalone ? italic(field("title")) : field("title", sentenceCase: true)
        let publisher = field("publisher")
        let address = field("address")
        let organization = field("organization")
        let note = field("note")
        let blocks: [String]
        switch type {
        case "article":
            let number = field("number")
            let issue = field("volume") + (number.isEmpty ? "" : "(\(number))")
            let locator = issue.isEmpty ? pages : joined(issue, rawPages, separator: ":")
            blocks = [authors, title, joined(italic(field("journal")), locator, date)]
        case "book", "inbook":
            let imprint = joined(publisher, address)
            blocks = [
                authors.isEmpty ? editors : authors,
                joined(title, volumeAndSeries, type == "inbook" ? chapterPages : ""),
                numberAndSeries(atStart: true), joined(imprint, edition(afterPreviousField: !imprint.isEmpty), date),
            ]
        case "booklet":
            let imprint = joined(field("howpublished"), address)
            blocks = imprint.isEmpty ? [authors, joined(title, date)] : [authors, title, joined(imprint, date)]
        case "phdthesis", "mastersthesis":
            let degree = field("type", sentenceCase: true)
            let fallback = type == "phdthesis" ? "PhD thesis" : "Master’s thesis"
            blocks = [authors, title, joined(degree.isEmpty ? fallback : degree, field("school"), address, date)]
        case "techreport":
            let number = field("number")
            let report = field("type", sentenceCase: number.isEmpty)
            let fallback = number.isEmpty ? "Technical report" : "Technical Report"
            let designation = joined(report.isEmpty ? fallback : report, number, separator: " ")
            blocks = [authors, title, joined(designation, field("institution"), address, date)]
        case "incollection":
            let imprint = joined(publisher, address)
            let location = joined(
                container(editors: editors), volumeAndSeries, numberAndSeries(atStart: false), chapterPages)
            let publication = joined(imprint, edition(afterPreviousField: !imprint.isEmpty), date)
            // plain.bst calls new.sentence before the publisher, within the same block.
            let stop = location.range(of: #"[.?!](?:</[a-z]+>)*$"#, options: .regularExpression) == nil ? ". " : " "
            blocks = [authors, title, joined(location, publication, separator: stop)]
        case "inproceedings", "conference":
            let location = joined(container(editors: editors), volumeAndSeries, numberAndSeries(atStart: false), pages)
            blocks = [authors, title] + proceedings(location, organization: organization, date: date)
        case "proceedings":
            let collection = joined(title, volumeAndSeries, numberAndSeries(atStart: false))
            blocks =
                [editors.isEmpty ? organization : editors]
                + proceedings(collection, organization: editors.isEmpty ? "" : organization, date: date)
        case "manual":
            let corporateAuthor = authors.isEmpty && !organization.isEmpty
            let credit = corporateAuthor ? joined(organization, address) : authors
            let imprint = corporateAuthor ? "" : joined(organization, address)
            let tail = joined(edition(afterPreviousField: !imprint.isEmpty || !title.isEmpty), date)
            blocks = imprint.isEmpty ? [credit, joined(title, tail)] : [credit, title, joined(imprint, tail)]
        case "unpublished":
            return [authors, title, joined(note, date)]
        default:
            let medium = field("howpublished")
            blocks = medium.isEmpty ? [authors, joined(title, date)] : [authors, title, joined(medium, date)]
        }
        return blocks + [note]
    }
}

extension LaTeXReader {
    /// Each database is read and parsed before the next, so one that passes the document's allowance leaves
    /// the entries of those before it.
    func loadBibliography(_ paths: String) {
        for path in Self.bibliographyPaths(paths) {
            if let source = readLocalText(path, kind: .bibliography) {
                var parser = LaTeXBibTeX(source, document: document)
                parser.parse()
            } else {
                let named = (path as NSString).pathExtension.isEmpty ? path + ".bib" : path
                keepFileNote(fileNote(LaTeXFileLookup.names(path, kind: .bibliography)?.first ?? named))
            }
        }
    }

    private static func bibliographyPaths(_ paths: String) -> [String] {
        paths.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// Whether a database is present at all, without charging its text: a file too large to read is still
    /// the source the manuscript names, and does not hand the list to an older `.bbl`.
    private func bibliographyExists(_ path: String) -> Bool {
        guard let names = LaTeXFileLookup.names(path, kind: .bibliography) else { return false }
        return document.lookupCandidates(names).contains { document.readFile($0) != nil }
    }

    /// BibTeX writes `<jobname>.bbl` from the `.bib` files, and arXiv sources often keep only that. A database
    /// that can be found wins: the `.bbl` may be older than it, and the two are never merged into one list.
    /// Only the entries of its `thebibliography` environment are read, by the same reader as a list written in
    /// the manuscript. The boundaries are found by the lexer, so comments, groups and verbatim text cannot
    /// supply them, and nothing outside the environment, nor the style's definitions before its first entry,
    /// is read. biblatex's data format has no such environment.
    private func generatedBibliography() -> String? {
        guard let job = document.mainURL?.deletingPathExtension().lastPathComponent, !job.isEmpty,
            let text = readLocalText(job + ".bbl", kind: .listing)
        else {
            document.lastFileAttempt = nil
            return nil
        }
        let scanner = LaTeXReader(text, document: document, isBlock: false)
        while let next = scanner.peek() {
            if let end = LaTeXLexer.opaqueEnd(scanner.characters, at: scanner.index) {
                scanner.index = end
            } else if next == "{" {
                _ = scanner.argument()
            } else if next == "\\" {
                if scanner.controlToken() == "\\begin", scanner.argument() == "thebibliography" {
                    return scanner.environmentBody("thebibliography")
                }
            } else {
                scanner.index += 1
            }
        }
        return nil
    }

    /// natbib's reading of harvard.sty's entries: `\harvarditem[short]{full}{year}{key}` is
    /// `\bibitem[short(year)full]{key}`, and `\bibitem[full(year)]{key}` without the short name. An entry whose names
    /// hold a bracket, which an optional argument cannot carry, is left as written. The entries are found at the
    /// list's own level only; inside the names just the plain commands are replaced, so a name cannot start the
    /// conversion again.
    func harvardItems(_ body: String) -> String {
        harvardConversion(body, items: true)
    }

    /// natbib's `\harvardand` is `and`, and `\&` for the agsm and kluwer styles; the year parentheses are `(` and
    /// `)`. A document that defines one keeps its own.
    private func harvardConversion(_ body: String, items: Bool) -> String {
        guard body.contains("\\harvard") else { return body }
        let scanner = LaTeXReader(body, document: document, isBlock: false)
        let characters = scanner.characters
        let and = ["agsm", "kluwer"].contains(document.bibDatabase.style) ? "\\&" : "and"
        let replacements = ["\\harvardand": and, "\\harvardyearleft": "(", "\\harvardyearright": ")"]
        var result = ""
        var copied = 0
        while scanner.index < characters.count {
            if let end = LaTeXLexer.opaqueEnd(characters, at: scanner.index) {
                scanner.index = max(end, scanner.index + 1)
                continue
            }
            guard characters[scanner.index] == "\\" else {
                scanner.index += 1
                continue
            }
            let start = scanner.index
            let token = scanner.controlToken()
            var replacement: String?
            if items, token == "\\harvarditem" {
                let short = scanner.optional()
                if let full = scanner.argument(), let year = scanner.argument(), let key = scanner.argument() {
                    let names = short.map { "\($0)(\(year))\(full)" } ?? "\(full)(\(year))"
                    let label = harvardConversion(names, items: false)
                    if !label.contains("]") { replacement = "\\bibitem[\(label)]{\(key)}" }
                }
            } else if let plain = replacements[token], document.macros[String(token.dropFirst())] == nil {
                replacement = plain
                // As TeX, the spaces after a control word are not printed.
                while scanner.index < characters.count, characters[scanner.index] == " " { scanner.index += 1 }
            }
            guard let replacement else { continue }
            result += String(characters[copied..<start]) + replacement
            copied = scanner.index
        }
        return result + String(characters[min(copied, characters.count)...])
    }

    static func packageOptions(_ raw: String) -> [String] {
        LaTeXLexer.split(raw, at: [","]).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter {
            !$0.isEmpty
        }
    }

    func readPackage(command: String) {
        let start = index
        let packageOptions = optional() ?? ""
        let options = Self.packageOptions(packageOptions)
        let packages = (argument() ?? "").split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if packages.contains(where: LaTeXStylePackageRegistry.usesLegacyColumns) {
            document.hasAuthoredColumns = true
            document.classInfo.columns = 2
        }
        readLanguagePackages(packages, options: options)
        if packages.contains(where: { ["amsthm", "ntheorem", "thmtools"].contains($0) }) {
            document.usesAMSTheorem = true
        }
        for package in packages {
            let passed = document.passedPackageOptions[package] ?? []
            if LaTeXStylePackageRegistry.breaksURLsAfterHyphens(package, options: passed + options) {
                document.breaksURLsAfterHyphens = true
            }
            if package == "times" { document.loadsTimesPackage = true }
            if package == "units" { document.loadsUnitsPackage = true }
            if LaTeXPseudocodeSettings.packageNames.contains(package) {
                document.pseudocode.load(package, options: passed + options)
            }
            if let request = LaTeXStylePackageRegistry.match(package, options: passed + options) {
                document.stylePackage = request
                document.styleDeclaration = declaration(command, argumentsFrom: start)
                document.styleMainFontRevision = document.pageSettings.fonts.mainFontRevision
                document.applyPackageDefaults(request)
                if request.loadsNatbib {
                    document.bibDatabase.applyNatbibOptions(document.passedPackageOptions["natbib"] ?? [])
                }
            }
            document.pageSettings.readPackage(
                package, options: packageOptions, passed: passed, info: document.classInfo)
            readLocalPackage(package, options: passed + options)
        }
        if packages.contains("authblk") { document.usesAuthblk = true }
        if packages.contains("amsrefs") { document.usesAmsrefs = true }
        if packages.contains("aas_macros") { document.usesJournalMacros = true }
        // The physics package's delimiters and operators, as definitions a later \renewcommand can replace.
        if packages.contains("physics") { insertExpansion(LaTeXCompatibility.physicsDefinitions) }
        if packages.contains("bbding") { insertExpansion(LaTeXCompatibility.bbdingDefinitions) }
        if packages.contains("hyperref") {
            document.classInfo.linksReferences = true
            readHyperrefOptions(((document.passedPackageOptions["hyperref"] ?? []) + options).joined(separator: ","))
        }
        if packages.contains("natbib") {
            document.bibDatabase.natbib = true
            document.bibDatabase.applyNatbibOptions((document.passedPackageOptions["natbib"] ?? []) + options)
        }
        if packages.contains("biblatex") {
            for option in options {
                let pair = option.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                guard pair.count == 2 else { continue }
                if pair[0] == "style" { document.bibDatabase.style = pair[1].lowercased() }
                if pair[0] == "sorting" { document.bibDatabase.citationOrderOverride = pair[1] == "none" }
            }
        }
    }

    func bibliographyHeading(_ heading: String, id: String? = nil) -> String {
        let mark =
            document.classInfo.profile.structure.bookOpening == nil
            ? "" : " data-latex-book-mark=\"\(HTML.escape(DocumentOutline.plainText(ofHTML: heading)))\""
        let anchor = mark + (id.map { " id=\"\($0)\"" } ?? "")
        switch document.classInfo.profile.headings.bibliography {
        case .none: return ""
        case .rule: return "<hr class=\"latex-bibliography-rule\"\(anchor)>\n"
        case .chapter:
            return
                "<h2 class=\"latex-bibliography-heading\" data-latex-heading=\"chapter\" data-latex-chapter-opening\(anchor)>"
                + "<span class=\"latex-chapter-title\">\(heading)</span></h2>\n"
        case .section:
            return "<h2 class=\"latex-bibliography-heading\" data-latex-heading=\"section\"\(anchor)>\(heading)</h2>\n"
        case .inherited:
            let book = bookHeadingAttributes(document.classInfo.hasChapters ? "chapter" : "section")
            let opening = document.classInfo.hasChapters ? " data-latex-chapter-opening" : ""
            let title =
                document.classInfo.profile.headings.smallCapsSections
                    || document.classInfo.resolvedStyle?.displayFace == .smallCaps
                ? LaTeXJournalStyle.smallCaps(heading, in: document) : shortHeadingBox(heading)
            return "<h2 class=\"latex-bibliography-heading\"\(book)\(opening)\(anchor)>\(title)</h2>\n"
        }
    }

    func externalBibliography(_ name: String) {
        switch name {
        case "setcitestyle":
            document.bibDatabase.applyNatbibOptions(Self.packageOptions(argument() ?? ""), packageDefaults: false)
        case "bibliographystyle":
            document.bibDatabase.style = (argument() ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        case "nocite":
            let keys = (argument() ?? "").split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if keys.contains("*") { document.bibDatabase.wantsAll = true }
            document.bibDatabase.remember(keys.filter { $0 != "*" })
        case "addbibresource":
            _ = optional()
            loadBibliography(argument() ?? "")
        default:
            if name == "bibliography" {
                let paths = argument() ?? ""
                if !Self.bibliographyPaths(paths).allSatisfy(bibliographyExists), let entries = generatedBibliography()
                {
                    bibliographyList(entries)
                    return
                }
                document.bibDatabase.usesBibTeXBlocks = true
                loadBibliography(paths)
            } else {
                _ = optional()
            }
            let heading = captionName(document.hasChapters ? "bibname" : "refname")
            // An id lets the outline place the heading where it was laid out (two columns do not read in order).
            document.bibliographyCount += 1
            document.bibDatabase.printedHeadings.append(
                (
                    bibliographyHeading(heading, id: "bibliography-\(document.bibliographyCount)"),
                    document.contextLineParameterAttribute
                ))
            appendBlock(styledLinks(document.placeholder("B", document.bibDatabase.printCount), block: true))
            document.bibDatabase.printCount += 1
        }
    }
}
