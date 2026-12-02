import CryptoKit
import Foundation
import Markdown

public enum MarkdownConverter {
    /// - Parameter pageBreakLine: A line of the reader's own that stands for a page break, besides the usual ones.
    /// The callbacks run on the converter's own thread while the caller waits for it (`StackSpace.onLargeStack`):
    /// they must not need the caller's thread or actor, and do not see its task-local values.
    public static func convert(
        _ text: String, pageBreakLine: String = "", proof: ProofMarks = .shown,
        contentsDepth: Int? = nil, reading: FormatReadingSettings = .init(), directory: URL? = nil,
        recordsBlockSources: Bool = false,
        readFile: @escaping @Sendable (URL) -> Data? = { _ in nil }
    ) -> HTMLFragment {
        convertDocument(
            text, mapsSource: false, pageBreakLine: pageBreakLine, proof: proof,
            embedded: .init(recordsBlockSources: recordsBlockSources), contentsDepth: contentsDepth, reading: reading,
            directory: directory,
            readFile: readFile
        ).fragment
    }

    /// The callbacks run on the converter's own thread while the caller waits for it (`StackSpace.onLargeStack`):
    /// they must not need the caller's thread or actor, and do not see its task-local values.
    public static func convertWithSourceMap(
        _ text: String, pageBreakLine: String = "", proof: ProofMarks = .shown,
        contentsDepth: Int? = nil, reading: FormatReadingSettings = .init(), directory: URL? = nil,
        recordsBlockSources: Bool = false,
        readFile: @escaping @Sendable (URL) -> Data? = { _ in nil }
    ) -> MarkdownMappedDocument {
        convertDocument(
            text, mapsSource: true, pageBreakLine: pageBreakLine, proof: proof,
            embedded: .init(recordsBlockSources: recordsBlockSources), contentsDepth: contentsDepth, reading: reading,
            directory: directory, readFile: readFile
        )
    }

    struct EmbeddedOptions: Sendable {
        var notebookTOC: String?
        var cjkEmphasis = true
        var numberDepth: ReadingDepth?
        var unnumbered: Set<String> = []
        var recordsBlockSources = false
    }

    static func embeddedBody(_ text: String, pageBreakLine: String, proof: ProofMarks, options: EmbeddedOptions)
        -> MarkdownMappedDocument
    {
        convertDocument(text, mapsSource: false, pageBreakLine: pageBreakLine, proof: proof, embedded: options)
    }

    /// Converts on a stack that holds the nesting limit, so a document reads the same on every thread.
    private static func convertDocument(
        _ text: String, mapsSource: Bool, pageBreakLine: String, proof: ProofMarks, embedded: EmbeddedOptions = .init(),
        contentsDepth: Int? = nil, reading: FormatReadingSettings? = nil, directory: URL? = nil,
        readFile: @escaping @Sendable (URL) -> Data? = { _ in nil }
    ) -> MarkdownMappedDocument {
        StackSpace.onLargeStack(
            {
                convertDocumentOnLargeStack(
                    text, mapsSource: mapsSource, pageBreakLine: pageBreakLine, proof: proof, embedded: embedded,
                    contentsDepth: contentsDepth, reading: reading, directory: directory, readFile: readFile)
            },
            withoutThread: {
                // swift-markdown's recursion has no guard of its own: without a stack known to hold the nesting
                // limit, the document is shown as its text, with the nesting notice.
                StackSpace.noteLimitReached()
                let body = "<pre class=\"markdown-unread\">" + HTML.escape(text) + "</pre>\n"
                return MarkdownMappedDocument(
                    fragment: HTMLFragment(body: body).notingLimit(true), blocks: [])
            })
    }

    private static func convertDocumentOnLargeStack(
        _ text: String, mapsSource: Bool, pageBreakLine: String, proof: ProofMarks, embedded: EmbeddedOptions,
        contentsDepth: Int?, reading: FormatReadingSettings?, directory: URL?,
        readFile: @escaping @Sendable (URL) -> Data?
    ) -> MarkdownMappedDocument {
        let (document, reachedLimit) = StackSpace.collectingLimit {
            convertDocumentInPlace(
                text, mapsSource: mapsSource, pageBreakLine: pageBreakLine, proof: proof, embedded: embedded,
                contentsDepth: contentsDepth, reading: reading, directory: directory, readFile: readFile)
        }
        guard reachedLimit, !document.fragment.readingDiagnostics.contains(.nestingLimit) else { return document }
        let fragment = document.fragment.notingLimit(true)
        return MarkdownMappedDocument(
            fragment: fragment, blocks: document.blocks, embeddedHeadings: document.embeddedHeadings)
    }

    private static func convertDocumentInPlace(
        _ text: String, mapsSource: Bool, pageBreakLine: String, proof: ProofMarks, embedded: EmbeddedOptions,
        contentsDepth: Int?, reading: FormatReadingSettings?, directory: URL?, readFile: @escaping (URL) -> Data?
    ) -> MarkdownMappedDocument {
        let notebookTOC = embedded.notebookTOC
        // CommonMark reads NUL as U+FFFD, and cmark widens it so before measuring columns; the rewriting before cmark
        // must see the same text, or its columns point past the end of the line.
        let original = TextDecoding.normalizeNewlines(text).replacingOccurrences(of: "\0", with: "\u{FFFD}")
            .components(separatedBy: "\n")
        var source = mapsSource ? MarkdownSourceLines(original) : .unmapped(original)
        var lines = original
        let mapping = mapsSource ? BlockMapping(original: original) : nil
        var metadata = MarkdownMetadata()
        if let end = frontMatterEnd(in: lines, allowsBOM: reading != nil) {
            metadata = MarkdownMetadata(lines: lines[1..<end], plainMarkdown: reading != nil)
            lines.removeFirst(end + 1)
            source = MarkdownSourceLines(lines, origins: Array(source.origins.dropFirst(end + 1)))
        }
        if PreviewConversion.expired { return MarkdownMappedDocument(fragment: HTMLFragment(body: ""), blocks: []) }
        let nesting = MarkdownNesting.flattened(source.lines)
        source.lines = MarkdownPageBreaks.marking(nesting.lines, customLine: pageBreakLine)
        let extracted = MarkdownExtensions.extractFootnotes(source)
        let footnotes = MarkdownExtensions.Footnotes(
            definitions: extracted.definitions.mapValues { $0.lines.joined(separator: "\n") })
        let citations =
            metadata.bibliography.isEmpty || notebookTOC != nil
            ? nil : MarkdownCitations(metadata: metadata, directory: directory, readFile: readFile)
        let formulas = MarkdownExtensions.Formulas(citations: citations)
        let options =
            reading.map {
                $0.resolve(
                    for: .markdown, numbers: metadata.numberInstructions, contents: metadata.contentsInstructions,
                    contentsDepth: contentsDepth)
            } ?? .init()
        let lead = reading == nil && notebookTOC == nil && metadata.tableOfContents ? .levels(3) : options.lead
        let cjkEmphasis = reading?.cjkEmphasis ?? embedded.cjkEmphasis
        let (body, document, marker, anchors) = renderBody(
            extracted.body, footnotes: footnotes, formulas: formulas, anchorsHeadings: true, mapping: mapping,
            proof: proof, embedded: embedded, cjkEmphasis: cjkEmphasis,
            leadDepth: metadata.tableOfContents ? lead?.headingLevels : nil, numberDepth: options.numbers,
            preservesBreaks: options.preservesBreaks, contentsTitle: metadata.contentsTitle)
        if PreviewConversion.expired { return MarkdownMappedDocument(fragment: HTMLFragment(body: ""), blocks: []) }
        let firstTitle = firstHeading(in: document, formulas: formulas)
        let titlePrefix = embedded.numberDepth == nil ? "" : anchors.first { $0.level == 1 }?.number ?? ""
        let title = metadata.title ?? firstTitle.map { titlePrefix + $0 }
        let leadingHeading = document.child(at: 0) as? Heading
        var html =
            (leadingHeading?.level != 1 && notebookTOC == nil ? metadata.titleBlock() : "") + body
            + (citations?.textEndMarker ?? "")
            + footnoteSection(
                footnotes, formulas: formulas, definitions: extracted.definitions, mapping: mapping, proof: proof,
                preservesBreaks: options.preservesBreaks, cjkEmphasis: cjkEmphasis)
        if let citations { html = citations.finish(html) }
        // The citations' issues come first: `UnreadFile.issueIndex` counts on it.
        var issues = (citations?.issues ?? []).map(ReadingDiagnostic.init(legacyText:))
        if nesting.changed { issues.append(.nestingLimit) }
        if metadata.hasCSL && notebookTOC == nil {
            issues.append(.legacy("CSL styles are not supported; numeric citations are used."))
        }
        // At the end of the body, so the theme's rules for the first block still find the document's first block.
        let fonts = notebookTOC == nil ? MathRenderer.fontFaces(for: html) : ""
        var fragment = HTMLFragment(
            body: html + (fonts.isEmpty ? "" : "<style>\n\(fonts)\n</style>\n"), title: title,
            language: metadata.language, decidesHeadingNumbers: options.ownsNumbers
        ).recordingContents(metadata.contentsInstructions)
        fragment.readingDiagnostics = issues
        fragment.numberInstructions = metadata.numberInstructions
        fragment.unreadFiles = citations?.unreadFiles ?? []
        fragment.inTextContentsMarker = marker
        fragment.contentsTitle = metadata.contentsTitle
        if !metadata.tableOfContents, let lead {
            var headings = DocumentOutline.headings(inHTML: fragment.body)
            fragment = fragment.addingLeadContents(headings: &headings, depth: lead)
        }
        return MarkdownMappedDocument(
            fragment: fragment, blocks: mapping?.blocks ?? [],
            embeddedHeadings: reading == nil && notebookTOC == nil ? anchors : [])
    }

    package static func frontMatterEnd(in lines: [String], allowsBOM: Bool = false) -> Int? {
        guard lines.first == "---" || (allowsBOM && lines.first == "\u{FEFF}---"), lines.count > 1,
            !lines[1].trimmingCharacters(in: .whitespaces).isEmpty,
            let end = lines.dropFirst().firstIndex(where: { $0 == "---" || $0 == "..." })
        else { return nil }
        // A thematic break may enclose ordinary prose, so only what reads as a YAML mapping is taken away: keys at
        // the left edge, each followed by its value, its indented lines or its list.
        var hasKey = false
        var takesList = false
        for line in lines[1..<end] {
            if line.trimmingCharacters(in: .whitespaces).isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix(" ") || line.hasPrefix("\t") {
                guard hasKey else { return nil }
                continue
            }
            if line == "-" || line.hasPrefix("- ") {
                // A list at the left edge belongs to the key just above it, and only when that key has no value.
                guard takesList else { return nil }
                continue
            }
            guard let value = frontMatterValue(of: line) else { return nil }
            hasKey = true
            takesList = value.trimmingCharacters(in: .whitespaces).isEmpty
        }
        return hasKey ? end : nil
    }

    /// What follows the key of a `key: value` line, or nil when the line is not one. A key is one word, or quoted.
    private static func frontMatterValue(of line: String) -> Substring? {
        var rest = line[...]
        if let quote = rest.first, quote == "\"" || quote == "'" {
            guard let close = rest.dropFirst().firstIndex(of: quote) else { return nil }
            rest = rest[rest.index(after: close)...]
        } else {
            guard let colon = rest.firstIndex(of: ":"), colon != rest.startIndex,
                !rest[..<colon].contains(where: \.isWhitespace)
            else { return nil }
            rest = rest[colon...]
        }
        guard rest.first == ":" else { return nil }
        let value = rest.dropFirst()
        guard value.isEmpty || value.first?.isWhitespace == true else { return nil }
        return value
    }

    private final class BlockMapping {
        let original: [String]
        var blocks: [MarkdownBlock] = []
        var occurrences: [String: Int] = [:]

        init(original: [String]) { self.original = original }

        func tag(_ html: String, lines: Set<Int>, kind: String) -> String {
            guard !lines.isEmpty, let end = html.firstIndex(of: ">"), html.first == "<" else { return html }
            let content = lines.sorted().compactMap { original.indices.contains($0 - 1) ? original[$0 - 1] : nil }
                .joined(separator: "\n")
            let digest = SHA256.hash(data: Data((kind + "\n" + content).utf8)).prefix(12).map {
                String(format: "%02x", $0)
            }.joined()
            let occurrence = occurrences[digest, default: 0]
            occurrences[digest] = occurrence + 1
            let id = "md-\(digest)-\(occurrence)"
            blocks.append(MarkdownBlock(id: id, lines: lines))
            return String(html[..<end]) + " data-surimono-block=\"\(id)\"" + html[end...]
        }
    }

    /// The source lines the AST was parsed from, the heading anchors still to hand out in document order, and the
    /// formulas whose tokens the text holds.
    private final class Context {
        let sourceLines: [String]
        var textStarts = MarkdownEmphasis.TextStarts()

        func definitionBody(_ line: [any InlineMarkup]) -> [any InlineMarkup]? {
            MarkdownExtensions.definitionBody(line, sourceLines: sourceLines, textStarts: textStarts)
        }
        let origins: [Set<Int>]
        let mapping: BlockMapping?
        let anchors: [MarkdownExtensions.HeadingAnchor]
        let formulas: MarkdownExtensions.Formulas
        var recordsBlockSources = false
        var nextAnchor = 0
        var preservesBreaks = false
        /// The block being rendered holds raw code, math or a comment; its line breaks are left as they are.
        var keepsWideBreaks = false
        var contentsTitle: String?
        var contentsMarker: String?
        var notebookTOC: String?
        func tableOfContents(levels: Int = 3) -> String {
            notebookTOC ?? formulas.citations?.tableOfContents(anchors, levels: levels, title: contentsTitle)
                ?? MarkdownExtensions.tableOfContents(anchors, levels: levels, title: contentsTitle)
        }

        init(
            source: MarkdownSourceLines, anchors: [MarkdownExtensions.HeadingAnchor],
            formulas: MarkdownExtensions.Formulas,
            mapping: BlockMapping?
        ) {
            sourceLines = source.lines
            origins = source.origins
            self.mapping = mapping
            self.anchors = anchors
            self.formulas = formulas
        }
    }

    private static func renderBody(
        _ lines: MarkdownSourceLines, footnotes: MarkdownExtensions.Footnotes, formulas: MarkdownExtensions.Formulas,
        anchorsHeadings: Bool, mapping: BlockMapping? = nil, proof: ProofMarks, embedded: EmbeddedOptions = .init(),
        cjkEmphasis: Bool, leadDepth: Int? = nil, numberDepth: ReadingDepth? = nil, preservesBreaks: Bool = false,
        contentsTitle: String? = nil
    ) -> (String, Document, String?, [MarkdownExtensions.HeadingAnchor]) {
        var source = MarkdownCallouts.preprocess(
            MarkdownExtensions.rewriteInline(lines, footnotes: footnotes, formulas: formulas, proof: proof),
            referencesMarker: formulas.citations?.referencesMarker)
        var textStarts = MarkdownEmphasis.TextStarts()
        let document = MarkdownEmphasis.document(lines: &source.lines, relaxed: cjkEmphasis, textStarts: &textStarts)
        var anchors =
            anchorsHeadings
            ? MarkdownExtensions.headingAnchors(
                in: document, formulas: formulas, hasFootnotes: !footnotes.order.isEmpty) : []
        let computational = embedded.numberDepth != nil
        if let depth = embedded.numberDepth ?? numberDepth,
            let top = computational ? 1 : MarkdownExtensions.sectionLevel(in: anchors)
        {
            var numbers = SectionNumbers()
            for index in anchors.indices {
                let level = anchors[index].level - top + 1
                if level > 0, level <= depth.headingLevels, !embedded.unnumbered.contains(anchors[index].customID ?? "")
                {
                    anchors[index].number = numbers.next(level: level, compact: computational) + " "
                }
            }
        }
        let context = Context(
            source: source, anchors: anchors,
            formulas: formulas, mapping: mapping)
        context.recordsBlockSources = embedded.recordsBlockSources
        context.textStarts = textStarts
        context.preservesBreaks = preservesBreaks
        context.contentsTitle = contentsTitle
        context.notebookTOC = embedded.notebookTOC
        let toc = leadDepth.map { ReaderContentsKind.lead.mark(context.tableOfContents(levels: $0)) } ?? ""
        let body = render(document, context)
        return (HTMLFragment.placingLead(toc, in: body), document, context.contentsMarker, anchors)
    }

    private static func sourceLines(of node: any Markup, _ context: Context) -> Set<Int> {
        guard let range = node.range else { return [] }
        let start = max(0, range.lowerBound.line - 1)
        var end = min(context.origins.count, range.upperBound.line)
        if node is ListItem {
            while end > start, context.sourceLines[end - 1].trimmingCharacters(in: .whitespaces).isEmpty { end -= 1 }
        }
        guard start < end else { return [] }
        return context.origins[start..<end].reduce(into: Set<Int>()) { $0.formUnion($1) }
    }

    private static func mapped(_ html: String, node: any Markup, _ context: Context) -> String {
        context.mapping?.tag(html, lines: sourceLines(of: node, context), kind: String(describing: type(of: node)))
            ?? html
    }

    /// The notes in the order the text first refers to them. A note may refer to another note, which then joins the
    /// end of the list. Paper has no way back from a note, so the notes carry no return links.
    private static func footnoteSection(
        _ footnotes: MarkdownExtensions.Footnotes, formulas: MarkdownExtensions.Formulas,
        definitions: [String: MarkdownSourceLines], mapping: BlockMapping?, proof: ProofMarks, preservesBreaks: Bool,
        cjkEmphasis: Bool
    ) -> String {
        guard !footnotes.order.isEmpty else { return "" }
        var items = ""
        footnotes.forEachReferenced { index, id in
            let definition = footnotes.definitions[id] ?? ""
            let (html, _, _, _) = renderBody(
                MarkdownSourceLines.unmapped(definition.components(separatedBy: "\n")), footnotes: footnotes,
                formulas: formulas,
                anchorsHeadings: false, proof: proof, cjkEmphasis: cjkEmphasis, preservesBreaks: preservesBreaks)
            let item = "<li id=\"fn-\(index + 1)\">\(html)</li>\n"
            let origins =
                definitions[id]?.origins.reduce(into: Set<Int>()) { $0.formUnion($1) } ?? []
            items += mapping?.tag(item, lines: origins, kind: "footnote") ?? item
        }
        return "<section class=\"footnotes\">\n<ol>\n\(items)</ol>\n</section>\n"
    }

    private static func firstHeading(in node: any Markup, formulas: MarkdownExtensions.Formulas) -> String? {
        if PreviewConversion.expired { return nil }
        if let heading = node as? Heading, heading.level == 1 {
            return MarkdownExtensions.splitCustomID(MarkdownExtensions.plainText(heading, formulas: formulas)).text
        }
        for child in node.children {
            if let title = firstHeading(in: child, formulas: formulas) { return title }
        }
        return nil
    }

    // Render from the AST because HTMLFormatter does not escape text or attributes.
    private static func render(_ node: any Markup, _ context: Context, autolinks: Bool = true) -> String {
        let html = renderUnmapped(node, context, autolinks: autolinks)
        switch node {
        case is Paragraph, is Heading, is CodeBlock, is BlockQuote, is ThematicBreak, is Table:
            return mapped(html, node: node, context)
        case let raw as HTMLBlock
        where raw.rawHTML.hasPrefix("<div class=\"math-block\"")
            || raw.rawHTML.hasPrefix("<div class=\"callout "):
            return mapped(html, node: node, context)
        default: return html
        }
    }

    private static func renderUnmapped(_ node: any Markup, _ context: Context, autolinks: Bool) -> String {
        func children(allowLinks: Bool? = nil) -> String {
            renderChildren(node, context, autolinks: allowLinks ?? autolinks)
        }
        func wrap(_ tag: String) -> String { "<\(tag)>\(children())</\(tag)>" }
        switch node {
        case let text as Text:
            let html =
                autolinks
                ? renderAutolinks(text.string, citations: context.formulas.citations)
                : HTML.escape(MarkdownExtensions.emojified(text.string))
            return context.formulas.restore(html)
        case let code as InlineCode: return "<code>\(HTML.escape(code.code))</code>"
        case let code as CodeBlock where CodeFence(code.language).language?.lowercased() == "math":
            let formula =
                MathRenderer.html(code.code, display: true) ?? MathRenderer.fallback(code.code, display: true)
            return "<div class=\"math-block\">\(formula)</div>\n"
        case let code as CodeBlock where CodeFence(code.language).language?.lowercased() == "mermaid":
            return MermaidBlock.html(code.code)
        case let code as CodeBlock
        where DiagramConverter.format(language: CodeFence(code.language).language) != nil:
            return DiagramConverter.block(
                code.code, format: DiagramConverter.format(language: CodeFence(code.language).language) ?? .graphviz)
        case let code as CodeBlock:
            let fence = CodeFence(code.language)
            let highlighted = fence.language.flatMap { SyntaxHighlighter.highlight(code.code, language: $0) }
            let language =
                fence.language.map { " class=\"language-\(HTML.escape($0))\(highlighted == nil ? "" : " hl")\"" } ?? ""
            let title = fence.title.map { "<div class=\"code-filename\">\(HTML.escape($0))</div>\n" } ?? ""
            return title + "<pre><code\(language)>\(highlighted ?? HTML.escape(code.code))</code></pre>\n"
        case let heading as Heading:
            var attributes = ""
            var number = ""
            if context.nextAnchor < context.anchors.count {
                attributes = " id=\"\(HTML.escape(context.anchors[context.nextAnchor].id))\""
                number = context.anchors[context.nextAnchor].number
                if context.recordsBlockSources, !number.isEmpty {
                    // Keep generated ASCII ordinals distinguishable from digits in the manuscript title.
                    attributes = " data-surimono-heading-prefix=\"\(number.utf8.count)\"" + attributes
                }
                context.nextAnchor += 1
            }
            let content = MarkdownExtensions.splitCustomID(children()).text
            return "<h\(heading.level)\(attributes)>\(number)\(content)</h\(heading.level)>\n"
        case let paragraph as Paragraph:
            if MarkdownExtensions.isTableOfContentsMarker(paragraph) {
                if context.contentsMarker == nil {
                    let label = MarkdownExtensions.plainText(paragraph).trimmingCharacters(in: .whitespaces)
                    context.contentsMarker = paragraph.children.contains { $0 is Emphasis } ? "[[_TOC_]]" : label
                }
                return context.tableOfContents()
            }
            return definitionList(paragraph, context, autolinks: autolinks) ?? (wrap("p") + "\n")
        case is Strong: return wrap("strong")
        case is Emphasis: return wrap("em")
        case is Strikethrough: return wrap("del")
        case let quote as BlockQuote:
            return renderCallout(quote, context, autolinks: autolinks) ?? (wrap("blockquote") + "\n")
        case is ThematicBreak: return "<hr>\n"
        case is LineBreak: return "<br>\n"
        case is SoftBreak: return context.preservesBreaks ? "<br>\n" : "\n"
        case let html as HTMLBlock: return MarkdownPageBreaks.html(forBlock: html.rawHTML) ?? html.rawHTML
        case let html as InlineHTML: return html.rawHTML
        case let link as Link:
            let title = link.title.map { " title=\"\(HTML.escape($0))\"" } ?? ""
            return "<a href=\"\(HTML.escape(link.destination ?? ""))\"\(title)>\(children(allowLinks: false))</a>"
        case let image as Image:
            let title = image.title.map { " title=\"\(HTML.escape($0))\"" } ?? ""
            return
                "<img src=\"\(HTML.escape(image.source ?? ""))\" alt=\"\(HTML.escape(context.formulas.strip(image.plainText)))\"\(title)>"
        case let list as OrderedList:
            return
                "<ol start=\"\(list.startIndex)\">\(renderItems(of: list, context, autolinks: autolinks))</ol>\n"
        case let list as UnorderedList:
            return "<ul>\(renderItems(of: list, context, autolinks: autolinks))</ul>\n"
        case let table as Table: return renderTable(table, context)
        default: return children()
        }
    }

    /// `Term` followed by lines that start with `: ` is a definition list; a later line without the colon starts the
    /// next term.
    private static func definitionList(_ paragraph: Paragraph, _ context: Context, autolinks: Bool) -> String? {
        let lines = MarkdownExtensions.lines(of: paragraph)
        guard lines.count >= 2, context.definitionBody(lines[0]) == nil,
            context.definitionBody(lines[1]) != nil
        else { return nil }
        let items = lines.map { line in
            if let body = context.definitionBody(line) {
                return "<dd>\(renderChildren(Paragraph(body), context, autolinks: autolinks))</dd>\n"
            }
            return "<dt>\(renderChildren(Paragraph(line), context, autolinks: autolinks))</dt>\n"
        }
        return "<dl>\n" + items.joined() + "</dl>\n"
    }

    /// The looser form: a paragraph of terms, then one or more paragraphs that start with `: `.
    private static func looseDefinitionList(
        _ blocks: [any Markup], at index: Int, _ context: Context, autolinks: Bool
    ) -> (html: String, consumed: Int)? {
        func startsWithDefinition(_ block: any Markup) -> Bool {
            guard let paragraph = block as? Paragraph, let first = MarkdownExtensions.lines(of: paragraph).first else {
                return false
            }
            return context.definitionBody(first) != nil
        }
        guard index + 1 < blocks.count, let terms = blocks[index] as? Paragraph,
            !MarkdownExtensions.isTableOfContentsMarker(terms),
            MarkdownExtensions.lines(of: terms).allSatisfy({
                context.definitionBody($0) == nil
            }),
            startsWithDefinition(blocks[index + 1])
        else { return nil }
        var html = "<dl>\n"
        for line in MarkdownExtensions.lines(of: terms) {
            html += "<dt>\(renderChildren(Paragraph(line), context, autolinks: autolinks))</dt>\n"
        }
        var cursor = index + 1
        while cursor < blocks.count, startsWithDefinition(blocks[cursor]), let paragraph = blocks[cursor] as? Paragraph
        {
            // Within one paragraph each `: ` line starts a definition and other lines continue it.
            var definitions: [[any InlineMarkup]] = []
            for line in MarkdownExtensions.lines(of: paragraph) {
                if let body = context.definitionBody(line) {
                    definitions.append(body)
                } else {
                    definitions[definitions.count - 1] += [SoftBreak()] + line
                }
            }
            for body in definitions {
                html += "<dd>\(renderChildren(Paragraph(body), context, autolinks: autolinks))</dd>\n"
            }
            cursor += 1
        }
        return (html + "</dl>\n", cursor - index)
    }

    private static func renderCallout(_ quote: BlockQuote, _ context: Context, autolinks: Bool) -> String? {
        let sourceLines = context.sourceLines
        // Text nodes have already decoded escapes and entities, so only a literal source marker opts in.
        guard let paragraph = quote.child(at: 0) as? Paragraph,
            let start = paragraph.range?.lowerBound,
            start.line > 0, start.line <= sourceLines.count, start.column > 0
        else { return nil }
        let source = String(Substring(sourceLines[start.line - 1].utf8.dropFirst(start.column - 1)))
        // A label followed by a colon is a link reference definition, which cmark drops from the paragraph without
        // moving its start; the marker below would then come from a later, possibly escaped, line. A valid kind name
        // has no brackets or backslashes, so its closing bracket is the one that would end such a label. cmark reads
        // the colon as a byte, whereas a Character would merge it with a following combining mark.
        guard MarkdownCallouts.quoteMarker(source) != nil, let close = source.firstIndex(of: "]"),
            source[source.index(after: close)...].utf8.first != UInt8(ascii: ":")
        else { return nil }
        let inline = Array(paragraph.children)
        let breakIndex = inline.firstIndex { $0 is SoftBreak || $0 is LineBreak } ?? inline.count
        let firstLine = inline[..<breakIndex]
        // cmark may split the bracket marker across adjacent Text nodes.
        let prefix = firstLine.prefix { $0 is Text }.compactMap { ($0 as? Text)?.string }.joined()
        guard let marker = MarkdownCallouts.quoteMarker(prefix) else { return nil }
        var remaining = marker.consumed
        var titleNodes: [any InlineMarkup] = []
        for node in firstLine {
            if let text = node as? Text, remaining > 0 {
                let skipped = min(remaining, text.string.count)
                remaining -= skipped
                let suffix = String(text.string.dropFirst(skipped))
                if !suffix.isEmpty { titleNodes.append(Text(suffix)) }
            } else if let node = node as? any InlineMarkup {
                titleNodes.append(node)
            }
        }
        let title = renderChildren(Paragraph(titleNodes), context, autolinks: autolinks)
        let titleHTML = title.isEmpty ? marker.kind.defaultTitleHTML : title
        var body = ""
        if breakIndex < inline.count {
            let remainder = inline.dropFirst(breakIndex + 1).compactMap { $0 as? any InlineMarkup }
            if !remainder.isEmpty {
                let paragraphHTML = render(Paragraph(remainder), context, autolinks: autolinks)
                let origins = Self.sourceLines(of: paragraph, context).subtracting(context.origins[start.line - 1])
                body += context.mapping?.tag(paragraphHTML, lines: origins, kind: "Paragraph") ?? paragraphHTML
            }
        }
        body += quote.children.dropFirst().map { render($0, context, autolinks: autolinks) }.joined()
        return marker.kind.opening + "\n" + marker.kind.title(titleHTML) + "\n" + body + "</div>\n"
    }

    /// Items of a tight list hold their paragraphs' text directly, as CommonMark renders them, so a task's checkbox
    /// stays on its text's line and the items keep no paragraph spacing.
    private static func renderItems(of list: any Markup, _ context: Context, autolinks: Bool) -> String {
        let tight = !isLoose(list, sourceLines: context.sourceLines)
        return list.children.map { child in
            guard let item = child as? ListItem else {
                return render(child, context, autolinks: autolinks)
            }
            // No space follows the box: the themes hang it in the margin with its own gap, and a space would push only
            // the first line past the edge its wrapped lines start at.
            let checkbox =
                item.checkbox.map {
                    "<input type=\"checkbox\" disabled" + ($0 == .checked ? " checked" : "") + ">"
                } ?? ""
            var leadsWithCheckbox = !checkbox.isEmpty
            let body = item.children.map { block -> String in
                guard block is Paragraph else { return render(block, context, autolinks: autolinks) }
                let text = renderChildren(block, context, autolinks: autolinks)
                // In a loose list the checkbox goes inside the first paragraph, so it still sits on the text's line.
                let prefix = leadsWithCheckbox ? checkbox : ""
                leadsWithCheckbox = false
                return tight ? prefix + text : "<p>\(prefix)\(text)</p>\n"
            }.joined()
            let attributes = item.checkbox == nil ? "" : " class=\"task-list-item\""
            return mapped("<li\(attributes)>\(leadsWithCheckbox ? checkbox : "")\(body)</li>\n", node: item, context)
        }.joined()
    }

    /// CommonMark calls a list loose when a blank line separates two of its items, or two blocks directly inside one
    /// of them. swift-markdown does not keep that, so it is read from the source lines between the blocks; blank lines
    /// inside a block, such as a code block or a nested list, do not count.
    private static func isLoose(_ list: any Markup, sourceLines: [String]) -> Bool {
        func lastLine(of node: any Markup) -> Int? {
            if node is ListItem || node is UnorderedList || node is OrderedList || node is BlockQuote {
                // An empty item's own range runs over the blank lines after it, so its marker line ends it.
                guard let last = Array(node.children).last else { return node.range?.lowerBound.line }
                return lastLine(of: last)
            }
            return node.range?.upperBound.line
        }
        // Inside block quotes a separating line still carries their markers, so ">" alone counts as blank.
        var quoteDepth = 0
        var ancestor = list.parent
        while let node = ancestor {
            if node is BlockQuote { quoteDepth += 1 }
            ancestor = node.parent
        }
        func isBlank(_ line: String) -> Bool {
            var rest = Substring(line)
            for _ in 0..<quoteDepth {
                let marker = rest.drop(while: { $0 == " " || $0 == "\t" })
                guard marker.first == ">" else { break }
                rest = marker.dropFirst()
                if rest.first == " " || rest.first == "\t" { rest = rest.dropFirst() }
            }
            return rest.trimmingCharacters(in: .whitespaces).isEmpty
        }
        func blankLine(between earlier: any Markup, and later: any Markup) -> Bool {
            // Lines are 1-based, so the lines strictly between are the indices from `end` to `start - 2`.
            guard let end = lastLine(of: earlier), let start = later.range?.lowerBound.line, start - 1 > end else {
                return false
            }
            return sourceLines[min(end, sourceLines.count)..<min(start - 1, sourceLines.count)].contains(where: isBlank)
        }
        let items = Array(list.children)
        for (earlier, later) in zip(items, items.dropFirst()) where blankLine(between: earlier, and: later) {
            return true
        }
        return items.contains { item in
            let blocks = Array(item.children)
            return zip(blocks, blocks.dropFirst()).contains { blankLine(between: $0, and: $1) }
        }
    }

    private static func renderChildren(_ node: any Markup, _ context: Context, autolinks: Bool = true) -> String {
        let children = Array(node.children)
        var output = ""
        var insideRawAnchor = false
        // Telling which breaks lie inside raw code would need the raw HTML parsed across emphasis and comments.
        // A block with any raw code, math or comment keeps all its breaks instead: a space too many, never a
        // character run together.
        let ownsInlines = node is Paragraph || node is Heading || node is Table.Cell
        let keptBefore = context.keepsWideBreaks
        if ownsInlines { context.keepsWideBreaks = Self.holdsRawCodeOrComment(node) }
        defer { if ownsInlines { context.keepsWideBreaks = keptBefore } }
        var index = 0
        while index < children.count {
            if PreviewConversion.expired { return "" }
            if let list = looseDefinitionList(children, at: index, context, autolinks: autolinks) {
                let origins = children[index..<(index + list.consumed)].reduce(into: Set<Int>()) {
                    $0.formUnion(sourceLines(of: $1, context))
                }
                output += context.mapping?.tag(list.html, lines: origins, kind: "definition-list") ?? list.html
                index += list.consumed
                continue
            }
            let child = children[index]
            // A line break inside a sentence is no space between two ideographs or kana, as CSS Text's segment break
            // rule says; WebKit draws a space there. Dropping it keeps the line ends of a source that wraps.
            if child is SoftBreak, !context.preservesBreaks, !context.keepsWideBreaks,
                Self.joinsWideCharacters(children, at: index)
            {
                index += 1
                continue
            }
            if let html = child as? InlineHTML {
                if html.rawHTML.range(of: #"^<a(?:\s|>)"#, options: [.regularExpression, .caseInsensitive]) != nil {
                    insideRawAnchor = true
                } else if html.rawHTML.lowercased().hasPrefix("</a>") {
                    insideRawAnchor = false
                }
            }
            output += render(child, context, autolinks: autolinks && !insideRawAnchor)
            index += 1
        }
        return output
    }

    /// Compiled once: every text run of a document goes through it, and compiling it for each run took most of the
    /// time of converting a long Markdown document. An address starts only where its run of local-part characters
    /// starts: tried from inside the run as well, 20,000 underscores without an `@` took seconds, and a later start
    /// in the same run reaches the same `@` or none. `autolinkMatches` restores the one start that rule would lose.
    private static let autolinkPattern = autolinkExpression(localPartStart: #"(?<![A-Za-z0-9._+\-])"#)
    /// The expression without that rule, tried only where a search resumes after a match.
    private static let resumedAutolinkPattern = autolinkExpression(localPartStart: "")

    private static func autolinkExpression(localPartStart: String) -> NSRegularExpression? {
        let domain = #"(?:[\p{L}\p{N}_-]+\.)*[\p{L}\p{N}-]+\.[\p{L}\p{N}-]+"#
        let web = #"(?<![^\s*_~(])(?:https?://|www\.)"# + domain + #"[^\s<]*"#
        let email =
            #"(?:mailto:|xmpp:)?"# + localPartStart + #"[A-Za-z0-9._+\-]+@[A-Za-z0-9_\-]+(?:\.[A-Za-z0-9_\-]+)+"#
        return try? NSRegularExpression(pattern: "(?<web>\(web))|\(email)", options: [.caseInsensitive])
    }

    /// The matches the expression without the local-part rule finds, left to right. A search resumes at the end of
    /// the previous match, and there an address may start right after a local-part character (`a@a.com+b@b.com`
    /// links both addresses), so the expression without the rule is tried there once, anchored. Which characters
    /// count as local-part ones is the expression's own (case-insensitive ICU, so `ſ` and the Kelvin sign are
    /// among them), not a judgment made here.
    static func autolinkMatches(_ text: String) -> [NSTextCheckingResult] {
        guard let regex = autolinkPattern, let resumed = resumedAutolinkPattern else { return [] }
        let length = (text as NSString).length
        var matches: [NSTextCheckingResult] = []
        var start = 0
        while start < length {
            let range = NSRange(location: start, length: length - start)
            var match: NSTextCheckingResult?
            if start > 0 {
                match = resumed.firstMatch(in: text, options: [.anchored, .withTransparentBounds], range: range)
            }
            if match == nil { match = regex.firstMatch(in: text, options: [.withTransparentBounds], range: range) }
            guard let match, match.range.length > 0 else { break }
            matches.append(match)
            start = match.range.location + match.range.length
        }
        return matches
    }

    struct Autolink {
        let label: String
        let isWeb: Bool
        let start: String.Index
        let resume: String.Index
        let range: NSRange
    }

    /// The stretches of `text` that are printed as links: each match without what follows a web address as
    /// punctuation (`?!.,:*_~`, an unmatched closing parenthesis, a trailing character reference), and without the
    /// addresses that end in `-` or `_`. The writing check leaves out the same stretches, so a sentence's full stop
    /// after an address stays the sentence's.
    static func autolinks(in text: String) -> [Autolink] {
        var links: [Autolink] = []
        for match in autolinkMatches(text) {
            guard let range = Range(match.range, in: text) else { continue }
            var label = String(text[range])
            let isWeb = match.range(withName: "web").location != NSNotFound
            if isWeb {
                var openingParentheses = 0
                var closingParentheses = 0
                for character in label {
                    if character == "(" { openingParentheses += 1 }
                    if character == ")" { closingParentheses += 1 }
                }
                while let last = label.last {
                    if "?!.,:*_~".contains(last) {
                        label.removeLast()
                    } else if last == ")", closingParentheses > openingParentheses {
                        label.removeLast()
                        closingParentheses -= 1
                    } else {
                        break
                    }
                }
                if let entity = label.range(of: #"&[A-Za-z0-9]+;$"#, options: .regularExpression) {
                    label.removeSubrange(entity)
                }
            } else if label.hasSuffix("-") || label.hasSuffix("_") {
                continue
            }
            // Trimming an entity can split a grapheme. Rendering resumes by the original character count;
            // the writing check maps the label's UTF-16 units independently.
            links.append(
                Autolink(
                    label: label, isWeb: isWeb, start: range.lowerBound,
                    resume: text.index(range.lowerBound, offsetBy: label.count),
                    range: NSRange(location: match.range.location, length: label.utf16.count)))
        }
        return links
    }

    private static func renderAutolinks(_ text: String, citations: MarkdownCitations?) -> String {
        func prose(_ text: String) -> String {
            citations?.prose(text) ?? HTML.escape(MarkdownExtensions.emojified(text))
        }
        guard autolinkPattern != nil else {
            return prose(text)
        }
        var output = ""
        var cursor = text.startIndex
        for link in autolinks(in: text) {
            let label = link.label
            let isWeb = link.isWeb
            let destination: String
            if isWeb && label.lowercased().hasPrefix("www.") {
                destination = "http://" + label
            } else if isWeb || label.lowercased().hasPrefix("mailto:") || label.lowercased().hasPrefix("xmpp:") {
                destination = label
            } else {
                destination = "mailto:" + label
            }
            // Emoji shortcodes apply around a URL, never inside it, so the link keeps its destination.
            output += prose(String(text[cursor..<link.start]))
            output += "<a href=\"\(HTML.escape(destination))\">\(HTML.escape(label))</a>"
            cursor = link.resume
        }
        return output + prose(String(text[cursor...]))
    }

    private static func renderTable(_ table: Table, _ context: Context) -> String {
        func cells(_ node: any Markup, tag: String) -> String {
            node.children.enumerated().map { index, cell in
                var attributes = ""
                if index < table.columnAlignments.count, let alignment = table.columnAlignments[index] {
                    attributes += " align=\"\(alignment)\""
                }
                return "<\(tag)\(attributes)>\(renderChildren(cell, context))</\(tag)>"
            }.joined()
        }
        let head = "<thead><tr>\(cells(table.head, tag: "th"))</tr></thead>"
        let body = table.body.children.map { "<tr>\(cells($0, tag: "td"))</tr>" }.joined()
        return "<table>\(head)<tbody>\(body)</tbody></table>\n"
    }
}

/// The page break syntaxes of other Markdown tools. A line asking for a page break becomes an HTML comment, which ends
/// on its own line and may interrupt a paragraph, so no other line changes its meaning or its number.
enum MarkdownPageBreaks {
    private static let markerPrefix = "<!--surimono-page-break:"

    static func marking(_ lines: [String], customLine: String) -> [String] {
        let custom = customLine.trimmingCharacters(in: .whitespaces)
        let candidates = lines.indices.compactMap { index -> (index: Int, syntax: PageBreakSyntax)? in
            let line = lines[index]
            // Four spaces make a code block or the continuation of a list item, neither a line of its own.
            guard line.prefix(while: { $0 == " " }).count <= 3 else { return nil }
            return syntax(ofLine: line.trimmingCharacters(in: .whitespaces), custom: custom).map { (index, $0) }
        }
        // Most texts have none, and they need no parsing here.
        guard !candidates.isEmpty else { return lines }
        let protection = MarkdownExtensions.protection(lines)
        let html = htmlRegions(lines)
        var result = lines
        for candidate in candidates {
            let index = candidate.index
            let isInBlock = protection.lines[index] && !html.ownLines.contains(index)
            if isInBlock || protection.spans[index] != nil || html.coveredLines.contains(index) { continue }
            // The indent keeps the marker in the list item it continues, which the next paragraph then stays in too.
            let indent = lines[index].prefix { $0 == " " }
            // A String here: Swift 6.2 (Xcode 26.3, the newest on macOS 15) finds Substring + String ambiguous.
            result[index] = String(indent) + markerPrefix + candidate.syntax.rawValue + "-->"
        }
        return result
    }

    /// The lines that are an HTML block all by themselves, which is what a comment asking for a page break is, and the
    /// lines of HTML that runs over several lines. Source positions do not tell how far either goes: an inline node's
    /// stop at its first line and a block closed by its own last line can end one line short, so its text decides.
    private static func htmlRegions(_ lines: [String]) -> (ownLines: Set<Int>, coveredLines: Set<Int>) {
        var ownLines: Set<Int> = []
        var coveredLines: Set<Int> = []
        func record(_ html: String, at first: Int, isBlock: Bool) {
            let breaks = html.trimmingCharacters(in: .newlines).filter(\.isNewline).count
            if breaks > 0 {
                coveredLines.formUnion(first...(first + breaks))
            } else if isBlock {
                ownLines.insert(first)
            }
        }
        func visit(_ node: any Markup) {
            if let block = node as? HTMLBlock, let range = block.range {
                record(block.rawHTML, at: range.lowerBound.line - 1, isBlock: true)
            } else if let inline = node as? InlineHTML, let range = inline.range {
                record(inline.rawHTML, at: range.lowerBound.line - 1, isBlock: false)
            }
            for child in node.children { visit(child) }
        }
        visit(MarkdownNesting.document(parsing: lines.joined(separator: "\n"), options: [.disableSmartOpts]))
        return (ownLines, coveredLines)
    }

    private static func syntax(ofLine line: String, custom: String) -> PageBreakSyntax? {
        if !custom.isEmpty, line == custom { return .custom }
        switch line {
        case "\\newpage": return .newpage
        case "{::pagebreak /}", "{::pagebreak/}": return .kramdown
        default: break
        }
        guard line.hasPrefix("<!--"), line.hasSuffix("-->"), line.count >= 7 else { return nil }
        let word = line.dropFirst(4).dropLast(3).trimmingCharacters(in: .whitespaces).lowercased()
        switch word {
        case "break": return .comment
        case "pagebreak": return .pagebreak
        default: return nil
        }
    }

    static func html(forBlock block: String) -> String? {
        let block = block.trimmingCharacters(in: .whitespacesAndNewlines)
        guard block.hasPrefix(markerPrefix), block.hasSuffix("-->"),
            let syntax = PageBreakSyntax(rawValue: String(block.dropFirst(markerPrefix.count).dropLast(3)))
        else { return nil }
        return "<div class=\"page-break\" data-syntax=\"\(syntax.rawValue)\"></div>\n"
    }
}

extension MarkdownConverter {
    /// Whether the characters on both sides of a soft break are Chinese or Japanese, looking through inline HTML
    /// (CriticMarkup and the other rewritten marks) and emphasis. Code, math placeholders and the rest end the search.
    static func joinsWideCharacters(_ siblings: [any Markup], at index: Int) -> Bool {
        func edge(of node: any Markup, last: Bool) -> Character?? {
            switch node {
            case let text as Text: return .some(last ? text.string.last : text.string.first)
            // The marks Surimono writes (CriticMarkup, highlights) are seen through; code and math are not prose.
            case let html as InlineHTML: return protectedTag(in: html.rawHTML) == nil ? nil : .some(nil)
            case is Emphasis, is Strong, is Strikethrough:
                let children = Array(node.children)
                for child in last ? children.reversed() : children {
                    if let found = edge(of: child, last: last) { return found }
                }
                return nil
            default: return .some(nil)
            }
        }
        func neighbour(_ range: some Sequence<Int>, last: Bool) -> Character? {
            for position in range {
                if let found = edge(of: siblings[position], last: last) { return found }
            }
            return nil
        }
        guard let before = neighbour(stride(from: index - 1, through: 0, by: -1), last: true), isWide(before),
            let after = neighbour((index + 1)..<siblings.count, last: false), isWide(after)
        else { return false }
        return true
    }

    /// The code or math element a raw HTML fragment opens or closes, if any. A Regex is not Sendable, so each call
    /// builds its own; only raw HTML fragments are read with it.
    static func protectedTag(in html: String) -> String? {
        html.firstMatch(of: /<\/?(code|pre|kbd|samp|math|textarea)(?=[\s>\/])/.ignoresCase()).map {
            String($0.1).lowercased()
        }
    }

    /// Whether any raw HTML among a block's inlines opens or closes code or math, or is a comment.
    static func holdsRawCodeOrComment(_ node: any Markup) -> Bool {
        var pending = Array(node.children)
        while let next = pending.popLast() {
            if let html = next as? InlineHTML {
                if html.rawHTML.contains("<!--") || protectedTag(in: html.rawHTML) != nil { return true }
            } else {
                pending.append(contentsOf: next.children)
            }
        }
        return false
    }

    /// East Asian wide characters other than Hangul, whose words are separated by spaces.
    static func isWide(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x2E80...0x2FDF, 0x3000...0x303F, 0x3040...0x30FF, 0x3100...0x312F, 0x3190...0x31FF, 0x3200...0x33FF,
            0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFE30...0xFE4F, 0xFF01...0xFF60, 0xFFE0...0xFFE6,
            0x20000...0x3FFFF:
            return true
        default:
            return false
        }
    }
}
