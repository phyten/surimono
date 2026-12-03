import SurimonoCore

/// Only choices that affect a member's logical pages belong here. Sheet imposition belongs to the binder.
public struct MemberOpening: Equatable, Sendable {
    public var cjkEmphasis: Bool?
    public var sourceNumbers: CodeBlockOptions.LineNumbers?
    public var htmlCleanup: HTMLCleanupPreset?
    public var textScale: Double?
    public var blockNumbers: CodeBlockOptions.LineNumbers?
    public var keepHeadings: Bool?
    public var repeatTableHeaders: Bool?
    public var keepTables: Bool?
    public var keepCodeBlocks: Bool?
    public var fitTallImage: Bool?
    public init() {}
}

public struct MemberInstructions: Equatable, Sendable {
    public let reading: Set<ReadingSettingID>
    public let isSourceCode: Bool
    public let textScale: Double?
    public let org: OrgFileInstructions?
    public let contents: ReadingFileInstructions
    public let numbers: ReadingFileInstructions
    public var hasTextSize: Bool { textScale != nil }
    public var count: Int { reading.count + (hasTextSize ? 1 : 0) }

    init(facts: DocumentFacts?, directives: DocumentDirectives) {
        var rows = facts?.orgInstructions?.specifiedRows ?? []
        if facts?.contentsInstructions.hasInstructions == true { rows.insert(.tableOfContents) }
        if facts?.numberInstructions.hasInstructions == true { rows.insert(.sectionNumbers) }
        reading = rows
        isSourceCode = facts?.sourceLanguage != nil
        textScale = directives.textScale
        org = facts?.orgInstructions
        contents = facts?.contentsInstructions ?? .init()
        numbers = facts?.numberInstructions ?? .init()
    }
}

extension DocumentSource {
    var binderManuscriptDirectives: DocumentDirectives {
        guard format == .markdown else { return .init() }
        return DocumentDirectives.read(fromMarkdown: TextDecoding.decode(data).text)
    }
}

extension RenderSettings {
    public func settingsForBinderChild(_ child: DocumentSource) -> Self {
        settingsForBinderChild(child, directives: child.binderManuscriptDirectives)
    }

    func settingsForBinderChild(_ child: DocumentSource, directives: DocumentDirectives) -> Self {
        var childSettings = self
        childSettings.binderStartsOnFront = false
        childSettings.restrictReadingDefaults(to: child.documentFormats)
        let opening: MemberOpening?
        if child.children == nil {
            opening = childSettings.memberOpening[child.format]
            childSettings.formatReading = childSettings.memberReading
            childSettings.formatReading.cjkEmphasis = child.format.supportsCJKEmphasis ? opening?.cjkEmphasis : nil
            childSettings.formatReading.setAllowsFileChanges(false, for: child.format)
            childSettings.memberReading = .init()
            childSettings.memberOpening = [:]
        } else {
            opening = nil
            childSettings.formatReading = .init()
        }
        if let scale = opening?.textScale { childSettings.textScale = scale }
        if let scale = directives.textScale { childSettings.textScale = scale }
        if let numbers = opening?.sourceNumbers, child.format == .plainText,
            let name = child.name ?? child.fileURL?.lastPathComponent,
            SourceLanguage.detect(fileName: name, text: { TextDecoding.decode(child.data).text }) != nil
        {
            var block = childSettings.code.sourceBlock
            block.lineNumbers = numbers
            childSettings.code.block = block
        }
        if let cleanup = opening?.htmlCleanup { childSettings.preset = cleanup }
        if let numbers = opening?.blockNumbers { childSettings.code.block.lineNumbers = numbers }
        if let keep = opening?.keepHeadings { childSettings.finish.breaks.keepsHeadingsWithText = keep }
        if let repeatHeaders = opening?.repeatTableHeaders {
            childSettings.finish.breaks.repeatsTableHeaders = repeatHeaders
        }
        if let keep = opening?.keepTables { childSettings.finish.breaks.keepsTablesWhole = keep }
        if let keep = opening?.keepCodeBlocks { childSettings.finish.breaks.keepsCodeBlocksWhole = keep }
        if let fit = opening?.fitTallImage { childSettings.splitsTallImages = !fit }
        // Inline emphasis does not opt a manuscript into the newer contents layout.
        if !childSettings.formatReadingDefaults.hasFormatSpecificChoices
            && !childSettings.formatReading.hasFormatSpecificChoices
        {
            childSettings.finish.legacyPresetContents = PaperTOC()
        } else {
            childSettings.finish.contents = ContentsFinish()
        }
        childSettings.finish.footnotes = .end
        childSettings.markdownChanges = []
        // Left and right belong to the bound pages, which a document on its own does not know.
        childSettings.options.mirrorsMargins = false
        childSettings.notes = NotePages()
        // The range counts the pages of the binder, not of each document in it.
        childSettings.pageRange = .all
        return childSettings
    }
}
