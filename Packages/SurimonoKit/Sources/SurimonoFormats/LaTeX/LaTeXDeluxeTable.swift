import Foundation

extension LaTeXReader {
    /// AASTeX's `deluxetable` as the table it prints: the caption above, a double rule, the `\tablehead` row, a
    /// rule, the rows between `\startdata` and `\enddata`, a closing rule, then the table notes. It is read as a
    /// `table` float holding a `tabular` of the same columns, so captions, labels and the column specification
    /// work as they do everywhere else. Layout requests (`\tablewidth`, `\tablenum`, `\rotate`) are dropped.
    func deluxeTable(_ body: String, wide: Bool) {
        let reader = LaTeXReader(body, document: document, isBlock: false)
        let spec = reader.argument() ?? "l"
        let characters = reader.characters
        var head = ""
        var size = ""
        // What precedes the rows, in order: a `\label` after `\tablecaption` must follow the caption it names.
        var prelude = ""
        var started = false
        while reader.index < characters.count, !started {
            if characters[reader.index] == "%",
                let end = LaTeXLexer.opaqueEnd(characters, at: reader.index)
            {
                // A commented-out request is not one.
                reader.index = max(end, reader.index + 1)
                continue
            }
            guard characters[reader.index] == "\\" else {
                prelude.append(characters[reader.index])
                reader.index += 1
                continue
            }
            let start = reader.index
            switch reader.controlToken() {
            case "\\tablecaption": prelude += "\\caption{\(reader.argument() ?? "")}"
            case "\\tablehead": head = reader.argument() ?? ""
            case "\\tabletypesize": size = reader.argument() ?? ""
            case "\\tablewidth", "\\tablenum", "\\tablecolumns", "\\tableheadfrac": _ = reader.argument()
            case "\\rotate": break
            case "\\startdata": started = true
            default: prelude += String(characters[start..<reader.index])
            }
        }
        let parts = LaTeXLexer.split(reader.rest, at: ["\\enddata"], keepingSeparators: false)
        let rows = Self.withoutClosingRowEnd(parts.first ?? "")
        let after = parts.dropFirst().joined()
        var source = prelude
        source += "{\(size)\\begin{tabular}{\(spec)}\\hline\\hline "
        // A line break before the added row end: the head or the last row may end with a comment, which would
        // otherwise run on over the row end and join the next row to it.
        if !head.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            source += Self.withoutClosingRowEnd(head) + "\n\\\\\\hline "
        }
        source += rows + "\n\\\\\\hline\\end{tabular}}"
        let notes = deluxeTableNotes(after)
        if !notes.isEmpty { source += "\\par{\\footnotesize " + notes + "}" }
        float("table", body: source, floats: true, wide: wide)
    }

    /// `\tablenotetext{a}{…}`, `\tablecomments{…}` and `\tablerefs{…}`, in the order written, one paragraph each.
    private func deluxeTableNotes(_ source: String) -> String {
        let reader = LaTeXReader(source, document: document, isBlock: false)
        let characters = reader.characters
        var notes: [String] = []
        var loose = ""
        while reader.index < characters.count {
            if characters[reader.index] == "%",
                let end = LaTeXLexer.opaqueEnd(characters, at: reader.index)
            {
                reader.index = max(end, reader.index + 1)
                continue
            }
            guard characters[reader.index] == "\\" else {
                loose.append(characters[reader.index])
                reader.index += 1
                continue
            }
            let start = reader.index
            switch reader.controlToken() {
            case "\\tablenotetext":
                let mark = reader.argument() ?? ""
                notes.append("\\textsuperscript{\\textit{\(mark)}}" + (reader.argument() ?? ""))
            case "\\tablecomments": notes.append("Note. --- " + (reader.argument() ?? ""))
            case "\\tablerefs": notes.append("References. --- " + (reader.argument() ?? ""))
            default: loose += String(characters[start..<reader.index])
            }
        }
        if !loose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { notes.append(loose) }
        return notes.joined(separator: "\\par ")
    }

    /// The rows without a final `\\`, which would otherwise open an empty row before the closing rule.
    private static func withoutClosingRowEnd(_ rows: String) -> String {
        var text = rows.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("\\\\") {
            text = String(text.dropLast(2)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }
}
