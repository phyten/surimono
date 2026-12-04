import Foundation
import Markdown

struct ComputationalAttributes {
    var classes: [String] = []
    var id = ""
    var options: [String: String] = [:]

    init(_ source: String) {
        for token in source.matches(of: /(?:[^\s"']+|"[^"]*"|'[^']*')+/) {
            let word = token.output
            if word.first == "." {
                classes.append(String(word.dropFirst()))
            } else if word.first == "#" {
                id = String(word.dropFirst())
            } else if let split = word.firstIndex(of: "=") {
                options[String(word[..<split])] = ComputationalMetadata.scalar(
                    String(word[word.index(after: split)...]))
            }
        }
    }

    var html: String {
        (id.isEmpty ? "" : " id=\"\(HTML.escape(id))\"")
            + (classes.isEmpty ? "" : " class=\"\(HTML.escape(classes.joined(separator: " ")))\"")
    }

    var hidden: Bool {
        if classes.contains("notes") || classes.contains("hidden") { return true }
        func printFormat(_ key: String) -> Bool? {
            options[key].map { value in
                value.split(whereSeparator: { $0 == "," || $0.isWhitespace }).contains {
                    ["pdf", "print", "latex"].contains($0)
                }
            }
        }
        let matches = (printFormat("when-format") ?? true) && !(printFormat("unless-format") ?? false)
        return classes.contains("content-visible") && !matches || classes.contains("content-hidden") && matches
    }
}

struct ComputationalDivision {
    let width: Int
    let hidden: Bool
    let contentStart: Int
    let target: ComputationalLabel?
}

extension ComputationalBody {
    mutating func division(_ line: String, lines: [String], index: inout Int) -> Bool {
        guard line.utf8.first(where: { $0 != 32 }) == 58, let match = line.wholeMatch(of: /^ {0,3}(:{3,})\s*(.*?)\s*$/)
        else { return false }
        let width = match.1.count
        if match.2.isEmpty {
            guard let current = divisions.last, current.width <= width else { return false }
            closeDivision()
            return true
        }
        let spec = String(match.2)
        let attributes: ComputationalAttributes
        if spec.hasPrefix("{"), spec.hasSuffix("}") {
            attributes = ComputationalAttributes(String(spec.dropFirst().dropLast()))
        } else if spec.hasPrefix(".") || spec.hasPrefix("callout-") || spec == "panel-tabset" {
            attributes = ComputationalAttributes(spec.first == "." ? spec : "." + spec)
        } else {
            return false
        }
        let hidden = divisions.last?.hidden == true || attributes.hidden
        var target: ComputationalLabel?
        if !hidden {
            if let kind = ComputationalLabel.kind(attributes.id) {
                target = register(attributes.id, kind: kind)
            }
            if let name = attributes.classes.first(where: { $0.hasPrefix("callout-") }) {
                let kind = MarkdownCallouts.Kind(name: String(name.dropFirst(8)))
                var first = index
                while first < lines.count && lines[first].trimmingCharacters(in: .whitespaces).isEmpty { first += 1 }
                var heading: String?
                if first < lines.count, let match = lines[first].wholeMatch(of: /^#{1,6}\s+(.+)$/) {
                    heading = String(match.1)
                    index = first + 1
                }
                let title =
                    (attributes.options["title"] ?? heading).map { HTML.escape($0) } ?? kind.defaultTitleHTML
                let tag =
                    attributes.options["icon"] == "false"
                    ? "<p class=\"callout-title\">\(title)</p>" : kind.title(title)
                let id = attributes.id.isEmpty ? "" : " id=\"\(HTML.escape(attributes.id))\""
                let appearance = attributes.options["appearance"]
                let style = ["simple", "minimal"].contains(appearance) ? "callout-" + (appearance ?? "") : ""
                block(kind.opening(extraClasses: style, attributes: id) + tag)
            } else if let target, ["fig", "tbl"].contains(target.kind) {
                block("<figure\(attributes.html)>")
            } else {
                block("<div\(attributes.html)>" + (target.map { "<strong>\($0.text)</strong>" } ?? ""))
            }
        }
        divisions.append(.init(width: width, hidden: hidden, contentStart: output.count, target: target))
        return true
    }

    mutating func closeDivision() {
        guard let current = divisions.popLast(), !current.hidden else { return }
        if let target = current.target, ["fig", "tbl"].contains(target.kind) {
            var end = output.count
            while end > current.contentStart && output[end - 1].isEmpty { end -= 1 }
            var start = end
            while start > current.contentStart && !output[start - 1].isEmpty { start -= 1 }
            var caption = ""
            if start < end && !output[start].hasPrefix("<") && !output[start].hasPrefix("!")
                && !output[start].hasPrefix("|")
            {
                caption = output[start..<end].joined(separator: " ")
                output.removeSubrange(start...)
            }
            block("<figcaption>")
            output.append(target.text + (caption.isEmpty ? "" : " " + caption))
            block("</figcaption></figure>")
        } else {
            block("</div>")
        }
    }

    /// Pandoc writes generated standalone figures with an attribute list after the image link.
    private mutating func frozenFigure(_ line: String) -> Bool {
        guard line.utf8.count <= 8192, line.contains("]("), line.contains("{"),
            let match = line.wholeMatch(of: /^\s*(!\[.*\]\(.+\))\s*\{([^{}]+)\}\s*$/)
        else { return false }
        let attributes = ComputationalAttributes(String(match.2))
        guard attributes.options["width"] != nil || attributes.options["height"] != nil,
            let paragraph = Document(parsing: String(match.1)).child(at: 0) as? Paragraph,
            paragraph.childCount == 1, let image = paragraph.child(at: 0) as? Image, let source = image.source
        else { return false }
        let sizes = ["width", "height"].compactMap { key -> String? in
            guard let value = attributes.options[key],
                let match = value.wholeMatch(of: /^(\d+(?:\.\d+)?)(px|%|in|cm|mm|pt)?$/),
                let number = Double(match.1), number > 0, number <= 10000
            else { return nil }
            return "\(key):\(match.1)\(match.2 ?? "px")"
        }.joined(separator: ";")
        let target =
            ComputationalLabel.kind(attributes.id) == "fig"
            ? register(attributes.id, kind: "fig") : nil
        let id = target?.attribute ?? (attributes.id.isEmpty ? "" : " id=\"\(HTML.escape(attributes.id))\"")
        let alt = HTML.escape(image.plainText)
        block("<figure\(id)><img src=\"\(HTML.escape(source))\" alt=\"\(alt)\" style=\"\(sizes)\">")
        if let caption = target.map({ $0.text + (alt.isEmpty ? "" : " " + alt) }) ?? (alt.isEmpty ? nil : alt) {
            block("<figcaption>\(caption)</figcaption>")
        }
        block("</figure>")
        return true
    }

    mutating func prose(_ line: String, at index: Int? = nil) {
        if let index, literal.lines.indices.contains(index), literal.lines[index] || formulaLines.contains(index) {
            output.append(line)
            return
        }
        let spans = index.map { (literal.spans[$0] ?? []) + (literal.htmlCode[$0] ?? []) } ?? []
        // The spans of a part of the line, measured from where the part starts.
        func spansOfPart(from start: String.Index, to end: String.Index? = nil) -> [Range<Int>] {
            let lower = line.utf8.distance(from: line.startIndex, to: start)
            let upper = line.utf8.distance(from: line.startIndex, to: end ?? line.endIndex)
            return ComputationalLiterals.spans(spans, within: lower..<upper)
        }
        if line.trimmingCharacters(in: .whitespaces) == #"\newpage"# {
            block("<div class=\"page-break\"></div>")
        } else if line.hasPrefix("#"), let match = line.wholeMatch(of: /^(#{1,6})\s+(.*?)(?:\s+\{([^{}]+)\})?\s*$/) {
            let level = match.1.count
            let attrs = ComputationalAttributes(match.3.map(String.init) ?? "")
            let title = String(match.2)
            let requested = attrs.id.isEmpty ? MarkdownExtensions.slug(title) : attrs.id
            let id = MarkdownExtensions.headingID(requested, used: &headingSuffixes)
            if ComputationalLabel.kind(id) == "sec" { _ = register(id, kind: "sec", heading: title) }
            if attrs.classes.contains("unnumbered") { unnumbered.insert(id) }
            if attrs.classes.contains("unlisted") { unlisted.insert(id) } else { headings.append((level, id, title)) }
            output.append("\(match.1) \(inline(title, literalSpans: spansOfPart(from: match.2.startIndex))) {#\(id)}")
        } else if rendersFrozenOutputs, frozenFigure(line) {
            return
        } else if line.contains("{#fig-"),
            let match = line.wholeMatch(of: /^\s*(!\[([^\]]*)\]\(.+\))\s*\{#(fig-[\w:.-]+)\}\s*$/)
        {
            let target = register(String(match.3), kind: "fig")
            block("<figure\(target.attribute)>")
            output.append(String(match.1))
            block("<figcaption>\(target.text) \(HTML.escape(String(match.2)))</figcaption></figure>")
        } else if line.hasPrefix(":"), let match = line.wholeMatch(of: /^:\s+(.+?)\s+\{#(tbl-[\w:.-]+)\}\s*$/) {
            let target = register(String(match.2), kind: "tbl")
            let caption = ["<div class=\"table-caption\">\(target.text) \(HTML.escape(String(match.1)))</div>"]
            if !wrapPrecedingTable(target.attribute, caption: caption) {
                block(
                    "<div\(target.attribute) class=\"table-caption\">\(target.text) \(HTML.escape(String(match.1)))</div>"
                )
            }
        } else if line.hasPrefix(":") || line.hasPrefix("Table:"),
            let match = line.wholeMatch(of: /^(?:Table)?:\s+\(\\#(tab:[\w:.-]+)\)\s*(.*?)\s*$/)
        {
            // bookdown labels a Markdown table in its caption: `Table: (\#tab:id) Caption`. The caption is a paragraph
            // the Markdown reader typesets as any other; `unwrappingCaptions` then takes its `p` away.
            let target = register(String(match.1), kind: "tab")
            let spans = spansOfPart(from: match.2.startIndex, to: match.2.endIndex)
            let text = target.text + " " + inline(String(match.2), literalSpans: spans)
            let caption = ["<div class=\"table-caption\" \(captionMark)>", "", text, "", "</div>"]
            if !wrapPrecedingTable(target.attribute, caption: caption) {
                block("<div\(target.attribute) class=\"table-caption\" \(captionMark)>")
                output.append(text)
                block("</div>")
            }
        } else if line.contains("{#eq-"), let match = line.wholeMatch(of: /^(.*\$\$)\s*\{#(eq-[\w:.-]+)\}\s*$/) {
            let target = register(String(match.2), kind: "eq")
            output.append(String(match.1))
            block("<div\(target.attribute) class=\"equation-number\">(\(target.shortText))</div>")
        } else if line.hasPrefix("| "), !line.dropFirst().contains("|") {
            // The line loses its first two characters, so the UTF-8 spans move with it.
            let rest = line.index(line.startIndex, offsetBy: 2)
            output.append(inline(String(line[rest...]), literalSpans: spansOfPart(from: rest)) + "  ")
        } else if line.hasPrefix("    ") || line.hasPrefix("\t") {
            output.append(line)
        } else {
            output.append(inline(line, literalSpans: spans))
        }
    }

    /// A caption written after its pipe table goes above it, as Quarto and knitr set table captions, and the
    /// table's id goes on an element that holds both: a link to the table lands where the table starts, not
    /// after its rows, and the paginator keeps a short table with its caption. False when no table comes just
    /// before, so the caption stays where it is written.
    mutating func wrapPrecedingTable(_ attribute: String, caption: [String]) -> Bool {
        var end = output.endIndex
        while end > output.startIndex, output[end - 1].trimmingCharacters(in: .whitespaces).isEmpty { end -= 1 }
        var start = end
        while start > output.startIndex, !output[start - 1].trimmingCharacters(in: .whitespaces).isEmpty {
            start -= 1
        }
        let rows = output[start..<end]
        // Only what the Markdown reader takes for a table: rows indented as code, or lines that only look like a
        // table, keep their caption where it is written. The block starts after a blank line, as it does there.
        guard rows.count >= 2, rows.allSatisfy({ $0.contains("|") }) else { return false }
        let blocks = Array(MarkdownNesting.document(parsing: rows.joined(separator: "\n")).children)
        guard blocks.count == 1, blocks[0] is Markdown.Table else { return false }
        output.replaceSubrange(
            start..<end,
            with: ["", "<div\(attribute) class=\"table-figure\">", ""] + caption + [""] + rows + ["", "</div>", ""])
        previousHiddenResult = false
        return true
    }

    /// Marks a caption written as a paragraph in its own element.
    var captionMark: String { "data-\(token)-caption" }

    /// The captions as the Markdown reader typeset them, without the paragraph around their text.
    func unwrappingCaptions(_ html: String) -> String {
        guard html.contains(captionMark) else { return html }
        let mark = NSRegularExpression.escapedPattern(for: " " + captionMark)
        let unwrapped = html.replacingOccurrences(
            of: "(<div[^>]*?)\(mark)>\\s*<p>([\\s\\S]*?)</p>\\s*</div>", with: "$1>$2</div>",
            options: .regularExpression)
        return unwrapped.replacingOccurrences(of: " " + captionMark, with: "")
    }

    mutating func resolveHeadings(_ anchors: [MarkdownExtensions.HeadingAnchor], numbered: Bool) {
        // Keep the native list's original title spelling, including inline markup.
        let titles = Dictionary(uniqueKeysWithValues: headings.map { ($0.id, $0.text) })
        headings = anchors.compactMap { anchor in
            if let requested = anchor.customID, var label = labels[requested], label.kind == "sec" {
                label.id = anchor.id
                if !anchor.number.isEmpty {
                    label.value = .number(String(anchor.number.dropLast()))
                } else if !anchor.text.contains(token) {
                    // With deferred inline markup, keep the original title rather than its placeholder.
                    label.value = .heading(anchor.text)
                }
                labels[requested] = label
            } else if case let requested = anchor.customID ?? anchor.id, labels[requested] == nil,
                bookdownTargets.contains(requested), !anchor.number.isEmpty
            {
                // bookdown refers to a section by its heading's ID and prints its number; a heading without a number
                // is not in its table, so the reference stays unresolved as bookdown leaves it. A Setext heading has
                // no written ID, only the one made from its title.
                labels[requested] = ComputationalLabel(
                    id: anchor.id, kind: "sec", value: .number(String(anchor.number.dropLast())),
                    name: metadata.japanese ? "節" : "Section")
            }
            let title = anchor.customID.flatMap { titles[$0] }
            guard numbered || title != nil, !unlisted.contains(anchor.customID ?? "") else { return nil }
            return (anchor.level, anchor.id, anchor.number + (title ?? anchor.text))
        }
    }

    func contents(depth: Int) -> String {
        let items = headings.filter { $0.level <= depth }.map {
            "<li><a href=\"#\(HTML.escape($0.id))\">\(HTML.escape($0.text))</a></li>"
        }
        guard !items.isEmpty else { return "" }
        let title = metadata.values["toc-title"] ?? (metadata.japanese ? "目次" : "Contents")
        return "<nav class=\"toc\"><p>\(HTML.escape(title))</p><ul>\(items.joined())</ul></nav>\n"
    }
}
