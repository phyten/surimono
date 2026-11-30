import Foundation

/// A `tabular` as an HTML table: column alignment and vertical rules from the column specification, rows split at
/// `\\`, cells at `&`, horizontal rules from `\hline` and booktabs, and `\multicolumn` and `\multirow`.
struct LaTeXTable {
    private struct Column {
        var alignment = "start"
        var noLeadingSpace = false
        var noTrailingSpace = false
        var ruleLeft = false
        var ruleRight = false
        var paragraph: Character?
        var width: String?
        var bold = false
        /// `@{…}` and `!{…}` material printed before the column, when it opens the specification.
        var before = ""
        /// Material between this column and the next, printed at the end of this column's cells.
        var after = ""
    }

    private struct Decoration {
        var alignment: String?
        var bold = false

        mutating func read(_ source: String) {
            // Execute no column preamble code. Only its alignment and bold declarations describe printed cells.
            for token in source.split(whereSeparator: { !$0.isLetter }) {
                switch token {
                case "centering", "Centering": alignment = "center"
                case "raggedleft", "RaggedLeft": alignment = "end"
                case "raggedright", "RaggedRight": alignment = "start"
                case "bfseries", "bf": bold = true
                default: break
                }
            }
        }

        func apply(to column: inout Column) {
            if let alignment { column.alignment = alignment }
            if bold { column.bold = true }
        }
    }

    private enum Rule {
        case thin
        case thick
        case mid
        case double

        var printedKind: String? {
            switch self {
            case .thin: nil
            case .thick: "heavy"
            case .mid: "light"
            case .double: "double"
            }
        }

        var isBooktabs: Bool { self == .thick || self == .mid }

        static let thinCSS = "0.5pt solid currentColor"
        static let measuredCSS = "var(--latex-arrayrulewidth, calc(.4 * var(--tex-pt, .996264pt))) solid currentColor"
    }

    private struct Row {
        var cells: [String] = []
        var ruleAbove: Rule?
        var ruleBelow: Rule?
        /// Columns (1-based, inclusive) of `\cline` and `\cmidrule` above the row.
        var partialRules: [(columns: ClosedRange<Int>, rule: Rule)] = []
        var hasBooktabsAbove: Bool { ruleAbove?.isBooktabs == true || partialRules.contains { $0.rule.isBooktabs } }
        var extraDepth: String?
        var ruleOnly = false
        var group = ""
        var isHeader = false
        var background: (spec: String, model: String?)?
    }

    let spec: String
    let body: String
    var basicBidi = false
    var isLongtable = false
    var usesMeasuredRules = false
    var targetWidth: String?
    var columnTypes: [Character: LaTeXColumnType] = [:]
    /// The document's own rule commands, without arguments, by name (`whline` → `\noalign{…}\hline…`). They are
    /// expanded only where TeX expands them for the table, before a row's cells.
    var ruleMacros: [String: String] = [:]

    static let spacingRegisters: Set<String> = ["arrayrulewidth", "tabcolsep", "ltleft", "ltright", "ltpre", "ltpost"]
    var spacing: [String: String] = [:]
    var arrayStretch: Double?
    var extraRowHeight: String?
    var japaneseSize: String?
    /// A size declared before the table in its group (`\footnotesize` in a float), as a CSS font size.
    var textSize: String?
    var japaneseMetrics: LaTeXLabelMetrics?

    private func trackWidth(_ css: String) -> String {
        guard japaneseMetrics != nil, css.hasSuffix("%"), let percent = Double(css.dropLast()) else { return css }
        // A TeX paragraph column resolves linewidth against the enclosing text, even in
        // a naturally sized longtable. CSS percentages alone refer to the table itself.
        return "calc(\(LaTeXPageSettings.number(percent / 100)) * var(--latex-table-measure, 100%))"
    }

    func html(
        japanesePunctuation: Bool = false,
        koreanJapaneseBreaks: Bool = false,
        color: (String, String?) -> String? = { LaTeXSymbols.cssColor($0, model: $1, defined: [:]) },
        reserve: (Int) -> Bool = { _ in true },
        inline: (String) -> String,
        restrictedCell: ((String) -> String)? = nil
    ) -> String {
        // Material between columns is written once and printed in every row. It is read once, and each printing
        // is charged with its source and the HTML it makes (a formula's SVG can be far longer than its source);
        // the rest of the table goes without it once the document's allowance is spent.
        var printsMaterial = true
        var convertedMaterial: [String: String] = [:]
        func materialHTML(_ source: String) -> String {
            guard printsMaterial, reserve(source.utf8.count) else {
                printsMaterial = false
                return ""
            }
            let html = convertedMaterial[source] ?? inline(source)
            convertedMaterial[source] = html
            guard reserve(html.utf8.count) else {
                printsMaterial = false
                return ""
            }
            return html
        }
        var budget = Self.maximumColumns
        var aliasBudget = 32_768
        let columns = Self.columns(Array(spec), budget: &budget, aliases: columnTypes, aliasBudget: &aliasBudget)
        let flexible = columns.filter { $0.paragraph == "X" }.count
        let tableWidth = flexible == 0 ? nil : targetWidth
        let verticalRule = usesMeasuredRules ? Rule.measuredCSS : Rule.thinCSS
        let (rows, repeatFirst, repeatLast) = tableRows(reserve: reserve)
        var pendingRowspans: [Int: Int] = [:]
        var head = ""
        var bodyHTML = ""
        var groups: [String: String] = [:]
        var captions = ""
        for (index, row) in rows.enumerated() {
            if index > 0 && rows[index - 1].group != row.group { pendingRowspans.removeAll() }
            if isLongtable, Self.isCaption(row) {
                let caption = inline(row.cells[0])
                if row.group.isEmpty {
                    captions += caption + "\n"
                } else {
                    let width = max(1, columns.count)
                    groups[row.group, default: ""] +=
                        "<tr><td colspan=\"\(width)\"><figure>\(caption)</figure></td></tr>\n"
                }
                continue
            }
            let rowBackground = row.background.flatMap { color($0.spec, $0.model) }
            var column = 0
            var cells = ""
            var needsRuleDepth = usesMeasuredRules && !isLongtable && !row.ruleOnly && row.ruleBelow == .thin
            for source in row.cells {
                if let remaining = pendingRowspans[column], remaining > 0 {
                    // The cell under a \multirow is left empty in the source and taken by the span.
                    pendingRowspans[column] = remaining - 1
                    column += 1
                    continue
                }
                var cell = Self.cell(
                    source.trimmingCharacters(in: .whitespacesAndNewlines), aliases: columnTypes,
                    aliasBudget: &aliasBudget)
                if row.ruleOnly { cell.columns = max(1, columns.count) }
                if cell.rows > 1 {
                    // A \multirow written for more rows than its group has would print over the next row's own
                    // text; that cell keeps its text and the span stops above it.
                    // The rows below are matched by column, as the spans are: a \multicolumn before the cell
                    // makes its source position differ from its column.
                    var offset = 1
                    // Reading a neighbour's span charges nothing to the cells still to print.
                    var lookupBudget = aliasBudget
                    while offset < cell.rows, index + offset < rows.count, rows[index + offset].group == row.group {
                        let below = Self.source(
                            atColumn: column, in: rows[index + offset].cells, aliases: columnTypes,
                            aliasBudget: &lookupBudget)
                        if let below, !below.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { break }
                        offset += 1
                    }
                    cell.rows = offset
                }
                let format = cell.columnFormat ?? (column < columns.count ? columns[column] : Column())
                var style = ["text-align: \(format.alignment)"]
                if row.ruleOnly { style.append("height: 0; line-height: 0; padding: 0") }
                if let vertical = cell.vertical {
                    style.append("vertical-align: \(vertical)")
                } else if let column = format.paragraph, column != "X" {
                    // General themes can use native cell alignment. The class sheet sets the baseline
                    // shared by the paragraph boxes and supplies their internal reference lines.
                    let fallback = column == "m" ? "middle" : column == "b" ? "bottom" : "top"
                    style.append("vertical-align: var(--latex-cell-align, \(fallback))")
                }
                if let width = format.width.map(trackWidth) {
                    style.append("width: \(width)")
                    if tableWidth != nil { style.append("min-width: \(width)") }
                }
                if format.noLeadingSpace { style.append("padding-inline-start: 0") }
                if format.bold { style.append("font-weight: bold") }
                if let value = cell.background.flatMap({ color($0.spec, $0.model) }) ?? rowBackground {
                    style.append("background-color: \(value)")
                }
                if format.ruleLeft && column == 0 { style.append("border-left: \(verticalRule)") }
                let last = column + cell.columns - 1
                let lastFormat = last < columns.count ? columns[last] : Column()
                if (cell.columns == 1 ? format : lastFormat).noTrailingSpace { style.append("padding-inline-end: 0") }
                if lastFormat.ruleRight || (last + 1 < columns.count && columns[last + 1].ruleLeft) {
                    style.append("border-right: \(verticalRule)")
                }
                let above =
                    row.ruleAbove ?? row.partialRules.first { $0.columns.overlaps((column + 1)...(last + 1)) }?.rule
                var ruleClasses: [String] = []
                // A closing rule also crosses columns occupied by a cell from an earlier row.
                let finalRow = index + min(cell.rows - 1, rows.count - 1 - index)
                for (edge, rule) in [("top", above), ("bottom", rows[finalRow].ruleBelow)] {
                    guard let rule else { continue }
                    if let kind = rule.printedKind {
                        ruleClasses.append("latex-\(edge)-\(kind)")
                    } else if isLongtable || usesMeasuredRules {
                        ruleClasses.append("latex-\(edge)-hline")
                        style.append("border-\(edge): \(Rule.measuredCSS)")
                    } else {
                        style.append("border-\(edge): \(Rule.thinCSS)")
                    }
                }
                let tag = row.isHeader ? "th" : "td"
                let direction = basicBidi ? " dir=\"rtl\"" : ""
                let columnType = format.paragraph.map { " data-latex-column=\"\($0)\"" } ?? ""
                var attributes = "\(direction)\(columnType) style=\"\(style.joined(separator: "; "))\""
                if !ruleClasses.isEmpty { attributes += " class=\"\(ruleClasses.joined(separator: " "))\"" }
                if cell.columns > 1 { attributes += " colspan=\"\(cell.columns)\"" }
                if cell.rows > 1 {
                    attributes += " rowspan=\"\(cell.rows)\""
                    pendingRowspans[column] = cell.rows - 1
                }
                // TeX sets an l, c or r cell in restricted horizontal mode, and a p, m, b or X cell as a paragraph,
                // where `$$` opens a display.
                var contents =
                    if cell.isPlainText {
                        HTML.escape(cell.content)
                    } else if format.paragraph == nil, let restrictedCell {
                        restrictedCell(cell.content)
                    } else {
                        inline(cell.content)
                    }
                // A spanning cell replaces the material of the columns it covers with its own specification's.
                let material = cell.columnFormat ?? (cell.columns == 1 ? format : nil)
                let opening = material?.before ?? (column < columns.count ? columns[column].before : "")
                let closing = material?.after ?? lastFormat.after
                if !opening.isEmpty { contents = materialHTML(opening) + contents }
                if !closing.isEmpty { contents += materialHTML(closing) }
                if koreanJapaneseBreaks, format.paragraph != nil {
                    contents = LaTeXJapaneseRuns.allowBreaks(in: contents)
                }
                if japanesePunctuation, let last = contents.last, "）」』】〉》".contains(last) {
                    // A closing bracket at the end of a TeX cell has no trailing half-em glue.
                    contents = String(contents.dropLast()) + "<span class=\"latex-jfm-close\">\(last)</span>"
                }
                // The row shares one baseline. A spanning cell belongs to an earlier or later row.
                if needsRuleDepth, cell.rows == 1 {
                    contents += "<span class=\"latex-rule-depth\" aria-hidden=\"true\"></span>"
                    needsRuleDepth = false
                }
                if format.paragraph == "m", cell.vertical == nil {
                    contents = "<span class=\"latex-middle-cell\"><span>\(contents)</span></span>"
                } else if format.paragraph == "b", cell.vertical == nil {
                    contents = "<span class=\"latex-bottom-cell\">\(contents)</span>"
                }
                cells += "<\(tag)\(attributes)>\(contents)</\(tag)>"
                column += cell.columns
            }
            // The white space on either side of a booktabs rule belongs to the adjacent text rows.
            // This also works when a longtable's midrule is the final token in its repeated heading.
            var spacing = ""
            if row.hasBooktabsAbove || (index > 0 && rows[index - 1].ruleBelow?.isBooktabs == true) {
                spacing += " latex-below-rule"
            }
            if row.ruleBelow?.isBooktabs == true || (index + 1 < rows.count && rows[index + 1].hasBooktabsAbove) {
                spacing += " latex-above-rule"
            }
            let attr = spacing.isEmpty ? "" : " class=\"\(spacing.dropFirst())\""
            let depth = row.extraDepth.map { " style=\"--latex-row-skip: \($0)\"" } ?? ""
            let rowHTML = "<tr\(attr)\(depth)>\(cells)</tr>\n"
            if !row.group.isEmpty {
                groups[row.group, default: ""] += rowHTML
            } else if isLongtable && row.isHeader {
                head += rowHTML
            } else {
                bodyHTML += rowHTML
            }
        }
        let thead = head.isEmpty ? "" : "<thead>\n\(head)</thead>"
        let cssClass = isLongtable ? "latex-tabular latex-longtable" : "latex-tabular"
        let spacingCSS = LaTeXPageSettings.cssVariables(spacing)
        var strut = spacingCSS.isEmpty ? [] : [spacingCSS]
        if japaneseSize == nil, let textSize { strut.append("font-size: \(textSize)") }
        if let japaneseSize, let pitch = japaneseMetrics?.baseline(for: japaneseSize) {
            strut += [
                "font-size: var(--latex-size-\(japaneseSize))",
                "--latex-array-baseline: \(LaTeXPageSettings.number(pitch))",
            ]
        }
        if let arrayStretch, arrayStretch.isFinite, arrayStretch > 0, arrayStretch <= 100 {
            strut.append("--latex-arraystretch: \(LaTeXPageSettings.number(arrayStretch))")
        }
        if let extraRowHeight { strut.append("--latex-extrarowheight: \(extraRowHeight)") }
        if let tableWidth {
            strut += ["width: \(tableWidth)", "--latex-x-share: \(LaTeXPageSettings.number(100 / Double(flexible)))%"]
        }
        // A grid of paragraph columns has no natural-width cells to measure. Give the fixed
        // tracks their entire outer widths and let the remaining X tracks share the difference.
        let paragraphGrid = tableWidth != nil && columns.allSatisfy { $0.paragraph == "X" || $0.width != nil }
        let tracks =
            paragraphGrid
            ? "<colgroup>"
                + columns.enumerated().map { index, column in
                    let pads = (column.noLeadingSpace ? 0 : 1) + (column.noTrailingSpace ? 0 : 1)
                    let rules =
                        (index == 0 && column.ruleLeft ? 1 : 0)
                        + (column.ruleRight || (index + 1 < columns.count && columns[index + 1].ruleLeft) ? 1 : 0)
                    guard let width = column.width.map(trackWidth) else { return "<col>" }
                    return
                        "<col style=\"width: calc(\(width) + \(pads) * var(--latex-tabcolsep, calc(6 * var(--tex-pt))) + \(rules) * .4 * var(--tex-pt))\">"
                }.joined() + "</colgroup>" : ""
        let sized = tableWidth == nil ? "" : " data-latex-tabularx"
        let style = strut.isEmpty ? "" : " style=\"\(strut.joined(separator: "; "))\""
        // babel's basic bidi mode leaves the TeX alignment grid LTR; each entry still reads RTL.
        let direction = basicBidi ? " dir=\"ltr\"" : ""
        var sections = ""
        for group in ["last-foot", "repeat-head", "repeat-foot"] {
            if let content = groups[group] {
                let hidden = group == "last-foot" ? "" : " hidden"
                sections += "<tbody data-latex-\(group)\(hidden)>\n\(content)</tbody>"
            }
        }
        let repeatAttributes =
            (repeatFirst ? " data-latex-repeat-first" : "") + (repeatLast ? " data-latex-repeat-last" : "")
        let paged = sections.isEmpty && repeatAttributes.isEmpty ? "" : " data-latex-paged-table" + repeatAttributes
        let html =
            "<table\(direction) class=\"\(cssClass)\"\(sized)\(style)\(paged)>\(tracks)\(thead)<tbody>\n\(bodyHTML)</tbody>\(sections)</table>\n"
        let wrapper = spacingCSS.isEmpty ? "" : " style=\"\(spacingCSS)\""
        return captions.isEmpty
            ? html : "<figure class=\"latex-table latex-longtable\"\(wrapper)>\n\(captions)\(html)</figure>\n"
    }

    /// More columns than any page holds; the specification stops growing there, so nested `*{100}{…}` stays small.
    private static let maximumColumns = 200

    /// Real specifications nest `*{…}{…}` once or twice; deeper groups are skipped rather than copied again.
    private static let maximumDepth = 8

    private static func columns(
        _ spec: [Character], budget: inout Int, aliases: [Character: LaTeXColumnType], aliasBudget: inout Int,
        depth: Int = 0
    ) -> [Column] {
        var columns: [Column] = []
        var ruleBefore = false
        var spec = spec
        var suppressLeadingSpace = false
        var pendingBefore = ""
        var decoration = Decoration()
        var index = 0
        func group() -> String {
            guard index < spec.count, spec[index] == "{" else { return "" }
            var depth = 0
            var text = ""
            while index < spec.count {
                let character = spec[index]
                index += 1
                if character == "{" {
                    depth += 1
                    if depth == 1 { continue }
                }
                if character == "}" {
                    depth -= 1
                    if depth == 0 { break }
                }
                text.append(character)
            }
            return text
        }
        while index < spec.count {
            let character = spec[index]
            index += 1
            if let type = aliases[character] {
                // `\newcolumntype{P}[1]{…#1…}` takes as many groups as it declares, used or not.
                let arguments = (0..<type.arguments).map { _ in Array(group()) }
                // As array.sty, the type is replaced by its specification in place, so rules and material it
                // holds join the columns around it. The budget is checked before anything is built, and counts
                // the rest of the specification copied after it, so deep, wide and self-referring types all end.
                let rest = spec.count - index
                guard budget > 0, let expanded = type.expansion(arguments, within: aliasBudget - rest - 1) else {
                    continue
                }
                aliasBudget -= expanded.bytes + rest + 1
                spec = expanded.characters + spec[index...]
                index = 0
                continue
            }
            switch character {
            case "|":
                if columns.isEmpty || ruleBefore {
                    ruleBefore = true
                } else {
                    columns[columns.count - 1].ruleRight = true
                }
            case "l", "c", "r", "p", "m", "b", "X", "S", "L", "C", "R", "J":
                var column = Column()
                column.alignment =
                    switch character {
                    case "c", "C", "S": "center"
                    case "r", "R": "end"
                    case "p", "m", "b", "X": "justify"
                    default: "start"
                    }
                if character == "S", index < spec.count, spec[index] == "[" {
                    // siunitx's options describe the numbers, not further columns.
                    var depth = 0
                    while index < spec.count {
                        let next = spec[index]
                        index += 1
                        if next == "{" { depth += 1 } else if next == "}" { depth -= 1 }
                        if next == "]", depth <= 0 { break }
                    }
                }
                if "pmbX".contains(character) { column.paragraph = character }
                if "pmb".contains(character) { column.width = LaTeXSymbols.printLength(group()) }
                decoration.apply(to: &column)
                decoration = Decoration()
                column.noLeadingSpace = suppressLeadingSpace
                suppressLeadingSpace = false
                if columns.isEmpty {
                    column.before = pendingBefore
                    pendingBefore = ""
                }
                column.ruleLeft = ruleBefore
                ruleBefore = false
                guard budget > 0 else { break }
                budget -= 1
                columns.append(column)
            case ">":
                decoration.read(group())
            case "<":
                var after = Decoration()
                after.read(group())
                if !columns.isEmpty { after.apply(to: &columns[columns.count - 1]) }
            case "@", "!":
                // `@` replaces the space between the columns with its material; `!` adds it in the middle.
                let source = group()
                if character == "!", source.range(of: #"^\s*\\vrule\b"#, options: .regularExpression) != nil {
                    // A drawn rule between the columns, as `|` draws it.
                    if columns.isEmpty || ruleBefore {
                        ruleBefore = true
                    } else {
                        columns[columns.count - 1].ruleRight = true
                    }
                    continue
                }
                let material = Self.printedMaterial(source)
                if character == "@" {
                    suppressLeadingSpace = true
                    if !columns.isEmpty { columns[columns.count - 1].noTrailingSpace = true }
                }
                if columns.isEmpty {
                    pendingBefore += material
                } else {
                    columns[columns.count - 1].after += material
                }
            case "*":
                let count = Int(group().trimmingCharacters(in: .whitespaces)) ?? 0
                let inner = group()
                guard depth < maximumDepth else { break }
                // Read once, then copied while the budget lasts.
                var repeated = Self.columns(
                    Array(inner), budget: &budget, aliases: aliases, aliasBudget: &aliasBudget, depth: depth + 1)
                let first = repeated.first
                if count > 0, !repeated.isEmpty, suppressLeadingSpace {
                    repeated[0].noLeadingSpace = true
                    suppressLeadingSpace = false
                }
                for _ in 1..<max(min(count, maximumColumns), 1) where budget >= repeated.count && !repeated.isEmpty {
                    budget -= repeated.count
                    columns += repeated
                    if let first { repeated[0] = first }
                }
                if count >= 1 { columns += repeated }
            default:
                break
            }
        }
        if ruleBefore, !columns.isEmpty { columns[columns.count - 1].ruleRight = true }
        return columns
    }

    /// The material that prints: `\extracolsep` only changes the stretch between later columns, and
    /// `\ignorespaces` nothing that can be seen.
    private static func printedMaterial(_ material: String) -> String {
        let kept = material.replacingOccurrences(
            of: #"\\extracolsep\s*\{(?:[^{}]|\{[^{}]*\})*\}|\\ignorespaces"#, with: "", options: .regularExpression)
        return kept.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : kept
    }

    private func tableRows(reserve: (Int) -> Bool) -> ([Row], Bool, Bool) {
        func rows(in body: String, detectHeader: Bool = true) -> (rows: [Row], trailingRule: Rule?) {
            self.rows(in: body, detectHeader: detectHeader, reserve: reserve)
        }
        guard isLongtable else { return (rows(in: body).rows, false, false) }
        let boundaries = ["\\endfirsthead", "\\endhead", "\\endfoot", "\\endlastfoot"]
        let parts = LaTeXLexer.split(body, at: boundaries, keepingSeparators: true, protectingEnvironments: true)
        var sections: [String: String] = [:]
        var content = ""
        for part in parts {
            if boundaries.contains(part) {
                sections[part] = content
                content = ""
            } else {
                content += part
            }
        }
        let first = sections["\\endfirsthead"]
        let continuing = sections["\\endhead"]
        let header = first ?? continuing
        var headRows = rows(in: header ?? "", detectHeader: false).rows
        for index in headRows.indices { headRows[index].isHeader = true }
        var bodyRows = rows(in: content, detectHeader: header == nil).rows
        var extra: [Row] = []
        func appendGroup(_ source: String, as group: String) {
            let parsed = rows(in: source, detectHeader: false)
            var groupRows = parsed.rows
            if groupRows.isEmpty, let rule = parsed.trailingRule {
                if group == "last-foot", !bodyRows.isEmpty {
                    bodyRows[bodyRows.count - 1].ruleBelow = rule
                } else {
                    groupRows = [Row(cells: [""], ruleBelow: rule, ruleOnly: true)]
                }
            }
            for var row in groupRows {
                row.group = group
                row.isHeader = group == "repeat-head"
                extra.append(row)
            }
        }
        if let firstFoot = sections["\\endlastfoot"] ?? sections["\\endfoot"] {
            appendGroup(firstFoot, as: "last-foot")
        }
        if first != nil, let continuing { appendGroup(continuing, as: "repeat-head") }
        if let foot = sections["\\endfoot"],
            sections["\\endlastfoot"] != nil || !extra.contains(where: { $0.group == "last-foot" })
        {
            appendGroup(foot, as: "repeat-foot")
        }
        return (
            headRows + bodyRows + extra, first == nil && continuing != nil,
            sections["\\endlastfoot"] == nil && sections["\\endfoot"] != nil
        )
    }

    private static func isCaption(_ row: Row) -> Bool {
        row.cells.count == 1
            && dropping("\\caption", from: row.cells[0].trimmingCharacters(in: .whitespacesAndNewlines)[...]) != nil
    }

    private func rows(
        in body: String, detectHeader: Bool, reserve: (Int) -> Bool
    ) -> (rows: [Row], trailingRule: Rule?) {
        var rows: [Row] = []
        var carriedRule: Rule?
        var sawMidrule = false
        let separators = ["\\\\", "\\tabularnewline"]
        var sources = LaTeXLexer.split(body, at: separators, protectingEnvironments: true)
        // Expansions of rule commands in the whole table, past which the commands are read as text.
        var tableExpansions = 0
        var i = 0
        while i < sources.count {
            defer { i += 1 }
            var text = Substring(sources[i])
            if i > 0 {
                if text.first == "*" { text = text.dropFirst() }
                let trimmed = text.drop(while: { $0.isWhitespace })
                if trimmed.first == "[", let end = trimmed.firstIndex(of: "]"),
                    let depth = LaTeXSymbols.printLength(
                        String(trimmed[trimmed.index(after: trimmed.startIndex)..<end]))
                {
                    if !rows.isEmpty { rows[rows.count - 1].extraDepth = depth }
                    text = trimmed[trimmed.index(after: end)...]
                }
            }
            var row = Row()
            // A rule command that expands to itself, directly or through another, stops here.
            var expansions = 0
            // Rules written before a row's cells belong above it; a source row of rules alone goes under the last.
            while true {
                text = text.drop(while: { $0.isWhitespace })
                if let (name, rest) = Self.controlWord(at: text), let expansion = ruleMacros[name], expansions < 32,
                    tableExpansions < 10_000, reserve(expansion.utf8.count)
                {
                    expansions += 1
                    tableExpansions += 1
                    // The expansion may end the row itself (`\hline A & B \\`): its rows are split as the table's
                    // own, and the row after it is read in turn.
                    let parts = LaTeXLexer.split(expansion + rest, at: separators, protectingEnvironments: true)
                    text = Substring(parts[0])
                    if parts.count > 1 { sources.insert(contentsOf: parts.dropFirst(), at: i + 1) }
                } else if let rest = Self.dropping("\\rowcolor", from: text) {
                    let background = Self.tableColor(rest)
                    row.background = background.color
                    text = background.rest
                } else if let rest = Self.dropping("\\hline", from: text) {
                    row.ruleAbove = row.ruleAbove == nil ? .thin : .double
                    text = rest
                } else if let rest = Self.dropping("\\toprule", from: text) {
                    row.ruleAbove = .thick
                    text = Self.droppingOptional(rest)
                } else if let rest = Self.dropping("\\midrule", from: text) {
                    row.ruleAbove = .mid
                    text = Self.droppingOptional(rest)
                    // booktabs puts the head above the first \midrule.
                    if detectHeader, !sawMidrule {
                        sawMidrule = true
                        for index in rows.indices { rows[index].isHeader = true }
                    }
                } else if let rest = Self.dropping("\\bottomrule", from: text) {
                    row.ruleAbove = .thick
                    text = Self.droppingOptional(rest)
                } else if let rest = Self.dropping("\\cline", from: text) ?? Self.dropping("\\cmidrule", from: text) {
                    var after = Self.droppingOptional(rest.drop(while: { $0 == " " }))
                    if after.first == "(", let close = after.firstIndex(of: ")") {
                        after = after[after.index(after: close)...]
                    }
                    if after.first == "{", let close = after.firstIndex(of: "}") {
                        let range = after[after.index(after: after.startIndex)..<close].split(separator: "-")
                        if range.count == 2, let first = Int(range[0]), let last = Int(range[1]), first <= last {
                            row.partialRules.append((first...last, text.hasPrefix("\\cmidrule") ? .mid : .thin))
                        }
                        after = after[after.index(after: close)...]
                    }
                    text = after
                } else if let rest = Self.dropping("\\addlinespace", from: text) {
                    text = Self.droppingOptional(rest)
                } else if let rest = Self.dropping("\\noalign", from: text) {
                    // Material between rows (a rule width set around \hline by a document's own rule command) is
                    // not a cell: TeX reads it before the row starts.
                    let group = rest.drop(while: { $0.isWhitespace })
                    guard group.first == "{", let end = Self.groupEnd(group) else { break }
                    text = group[end...]
                } else if text.first == "%" {
                    text = text.drop(while: { $0 != "\n" })
                } else {
                    break
                }
            }
            let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if content.isEmpty {
                if rows.isEmpty {
                    carriedRule = row.ruleAbove ?? carriedRule
                } else if let rule = row.ruleAbove {
                    rows[rows.count - 1].ruleBelow = rule
                }
                continue
            }
            if row.ruleAbove == nil { row.ruleAbove = carriedRule }
            carriedRule = nil
            row.cells = LaTeXLexer.split(content, at: ["&"], protectingEnvironments: true)
            rows.append(row)
        }
        return (rows, rows.last?.ruleBelow ?? carriedRule)
    }

    /// The source of the cell in `cells` that covers `column`, counting each cell's `\multicolumn` span; nil past the
    /// row's last cell.
    private static func source(
        atColumn column: Int, in cells: [String], aliases: [Character: LaTeXColumnType], aliasBudget: inout Int
    ) -> String? {
        var start = 0
        for source in cells {
            let span = cell(
                source.trimmingCharacters(in: .whitespacesAndNewlines), aliases: aliases, aliasBudget: &aliasBudget
            ).columns
            start += max(1, span)
            if column < start { return source }
        }
        return nil
    }

    /// The name of the control word that `text` starts with (letters and `@`), and what follows it.
    private static func controlWord(at text: Substring) -> (String, Substring)? {
        guard text.first == "\\" else { return nil }
        let name = text.dropFirst().prefix(while: { ($0.isASCII && $0.isLetter) || $0 == "@" })
        guard !name.isEmpty else { return nil }
        return (String(name), text[name.endIndex...])
    }

    private static func dropping(_ command: String, from text: Substring) -> Substring? {
        guard text.hasPrefix(command) else { return nil }
        let rest = text.dropFirst(command.count)
        if let next = rest.first, next.isASCII, next.isLetter { return nil }
        return rest
    }

    private static func droppingOptional(_ text: Substring) -> Substring {
        let trimmed = text.drop(while: { $0 == " " })
        guard trimmed.first == "[", let close = trimmed.firstIndex(of: "]") else { return text }
        return trimmed[trimmed.index(after: close)...]
    }

    private struct Cell {
        var vertical: String?
        var content: String
        var isPlainText = false
        var background: (spec: String, model: String?)?
        var columns = 1
        var rows = 1
        var columnFormat: Column?
    }

    /// Just past the brace group that `text` starts with, nil when it does not close.
    private static func groupEnd(_ text: Substring) -> Substring.Index? {
        var depth = 0
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character == "\\" {
                index = text.index(after: index)
                if index < text.endIndex { index = text.index(after: index) }
                continue
            }
            if character == "{" { depth += 1 }
            if character == "}" {
                depth -= 1
                if depth == 0 { return text.index(after: index) }
            }
            index = text.index(after: index)
        }
        return nil
    }

    /// `\multicolumn{n}{spec}{text}` and `\multirow{n}{width}{text}` around a cell's text.
    private static func cell(
        _ source: String, aliases: [Character: LaTeXColumnType], aliasBudget: inout Int, depth: Int = 0
    )
        -> Cell
    {
        // Preserve excessive nesting as text without sending it into another recursive parser.
        guard depth < 32 else { return Cell(content: source, isPlainText: true) }
        if source.contains("\\cellcolor") {
            // colortbl accepts the declaration after the cell text too. Keep verbatim examples and
            // nested groups opaque; multicolumn and multirow will inspect their own inner cells.
            let parts = LaTeXLexer.split(
                source, at: ["\\cellcolor"], keepingSeparators: true, protectingEnvironments: true)
            if parts.count > 1 {
                var content = parts[0]
                var color: (String, String?)?
                for index in stride(from: 2, to: parts.count, by: 2) {
                    let parsed = tableColor(parts[index][...])
                    color = parsed.color ?? color
                    content += parsed.rest
                }
                var inner = cell(
                    content.trimmingCharacters(in: .whitespacesAndNewlines), aliases: aliases,
                    aliasBudget: &aliasBudget, depth: depth + 1)
                inner.background = color ?? inner.background
                return inner
            }
        }
        let reader = Arguments(source)
        if reader.take("\\multicolumn") {
            let count = Int(reader.group().trimmingCharacters(in: .whitespaces)) ?? 1
            var budget = 1
            let spec = columns(Array(reader.group()), budget: &budget, aliases: aliases, aliasBudget: &aliasBudget)
            var inner = cell(reader.group(), aliases: aliases, aliasBudget: &aliasBudget, depth: depth + 1)
            inner.columns = min(max(count, 1), 100)
            inner.columnFormat = spec.first
            return inner
        }
        if reader.take("\\multirow") {
            let position = reader.optional()
            let count = Int(reader.group().trimmingCharacters(in: .whitespaces)) ?? 1
            reader.optional()
            _ = reader.group()
            reader.optional()
            var inner = cell(reader.group(), aliases: aliases, aliasBudget: &aliasBudget, depth: depth + 1)
            inner.rows = min(max(count, 1), 1000)
            inner.vertical = position == "t" ? "top" : position == "b" ? "bottom" : "middle"
            return inner
        }
        return Cell(content: source)
    }

    /// colortbl accepts an optional xcolor model and two optional overhang lengths. The latter
    /// need no HTML equivalent; preserving them as cell text would print TeX dimensions on the page.
    private static func tableColor(_ input: Substring) -> (color: (String, String?)?, rest: Substring) {
        var rest = input.drop(while: { $0.isWhitespace })
        func optional() -> String? {
            guard rest.first == "[", let end = rest.firstIndex(of: "]") else { return nil }
            let value = String(rest[rest.index(after: rest.startIndex)..<end])
            rest = rest[rest.index(after: end)...].drop(while: { $0.isWhitespace })
            return value
        }
        let model = optional()
        guard rest.first == "{", let end = rest.firstIndex(of: "}") else { return (nil, rest) }
        let spec = String(rest[rest.index(after: rest.startIndex)..<end])
        rest = rest[rest.index(after: end)...].drop(while: { $0.isWhitespace })
        _ = optional()
        _ = optional()
        return ((spec, model), rest)
    }

    /// Reads a command's groups from the start of a cell.
    private final class Arguments {
        private let characters: [Character]
        private var index = 0

        init(_ text: String) { characters = Array(text) }

        func take(_ command: String) -> Bool {
            let word = Array(command)
            guard characters.count >= word.count, Array(characters[0..<word.count]) == word else { return false }
            index = word.count
            return true
        }

        @discardableResult
        func optional() -> String? {
            skipSpaces()
            guard index < characters.count, characters[index] == "[" else { return nil }
            index += 1
            let start = index
            while index < characters.count, characters[index] != "]" { index += 1 }
            let option = String(characters[start..<index])
            guard index < characters.count else { return nil }
            index += 1
            return option
        }

        func group() -> String {
            skipSpaces()
            guard index < characters.count else { return "" }
            guard characters[index] == "{" else {
                index += 1
                return String(characters[index - 1])
            }
            var depth = 0
            var text = ""
            while index < characters.count {
                let character = characters[index]
                index += 1
                if character == "{" {
                    depth += 1
                    if depth == 1 { continue }
                }
                if character == "}" {
                    depth -= 1
                    if depth == 0 { break }
                }
                text.append(character)
            }
            return text
        }

        private func skipSpaces() {
            while index < characters.count, characters[index].isWhitespace { index += 1 }
        }
    }
}

/// A `\newcolumntype` definition: its specification and how many arguments it declares.
struct LaTeXColumnType: Equatable, Sendable {
    let specification: String
    let arguments: Int

    /// The specification with `#1`…`#9` replaced and its size in UTF-8 bytes, or nil when it would pass `limit`
    /// bytes. The size is found first, in one pass, so a refused type allocates nothing; it is counted in bytes
    /// because one character can carry any number of combining marks.
    func expansion(_ values: [[Character]], within limit: Int) -> (characters: [Character], bytes: Int)? {
        guard limit >= 0 else { return nil }
        let source = Array(specification)
        let valueBytes = values.map { value in value.reduce(0) { $0 + $1.utf8.count } }
        func argument(at index: Int) -> Int? {
            guard source[index] == "#", index + 1 < source.count, let digit = source[index + 1].wholeNumberValue,
                digit >= 1, digit <= values.count
            else { return nil }
            return digit - 1
        }
        var size = 0
        var index = 0
        while index < source.count {
            if let value = argument(at: index) {
                size += valueBytes[value]
                index += 2
            } else {
                size += source[index].utf8.count
                index += 1
            }
            if size > limit { return nil }
        }
        var result: [Character] = []
        index = 0
        while index < source.count {
            if let value = argument(at: index) {
                result += values[value]
                index += 2
            } else {
                result.append(source[index])
                index += 1
            }
        }
        return (result, size)
    }
}
