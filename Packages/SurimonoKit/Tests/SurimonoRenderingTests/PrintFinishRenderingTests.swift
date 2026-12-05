import AppKit
import PDFKit
import SurimonoCore
import SurimonoRendering
import Testing

/// The finish on real pages: WebKit's page breaks and the text it leaves in the PDF.
@MainActor
struct PrintFinishRenderingTests {
    private func settings(_ layout: PrintLayout = .a4Single) throws -> RenderSettings {
        let themes = try PrintThemeLibrary.load()
        return RenderSettings(
            layout: layout, theme: try #require(themes.first { $0.id == "standard" }),
            preset: HTMLCleanupPreset(id: "none", name: "None"))
    }

    private func markdown(_ text: String) -> DocumentSource {
        DocumentSource(data: Data(text.utf8), format: .markdown)
    }

    private func logicalPages(_ source: DocumentSource, _ settings: RenderSettings) async throws -> PDFDocument {
        try await DocumentRenderer().prepare(source, settings: settings).logicalDocument
    }

    private func texts(_ document: PDFDocument) -> [String] {
        (0..<document.pageCount).map { document.page(at: $0)?.string ?? "" }
    }

    private let chapters = "# 第一章\n\n本文一\n\n# 第二章\n\n本文二\n\n# 第三章\n\n本文三\n"

    @Test("既定では表を行の間で分けてページを詰め、表を分けない設定なら次のページへ送る", .timeLimit(.minutes(1)))
    func tablesBreakBetweenRows() async throws {
        // Leave space for several rows, but not for the complete table. Crowding the fixture
        // can move its first fragment to the next sheet without testing the intended contrast.
        let paragraphCount = 12
        let filler = (1...paragraphCount).map { "段落 \($0) の文です。" }.joined(separator: "\n\n")
        let labels = (1...16).map { String(format: "行%02d", $0) }
        let rows = labels.map { "| \($0) | 値 |" }.joined(separator: "\n")
        let source = markdown(filler + "\n\n| 項目 | 値 |\n| --- | --- |\n" + rows + "\n")
        let finalParagraph = "段落\(paragraphCount)の文です。"
        func checkedPlacement(_ document: PDFDocument) throws -> (paragraph: Int, rows: [Int]) {
            // PDFKit can put a line break between a CJK character and adjacent digits.
            let pages = texts(document).map { $0.filter { !$0.isWhitespace } }
            let paragraph = try #require(pages.firstIndex { $0.contains(finalParagraph) })
            let placement = try labels.map { label in
                let matches = pages.enumerated().flatMap { index, text in text.ranges(of: label).map { _ in index } }
                try #require(matches.count == 1, "\(label) は出力全体に一度だけ載る")
                return try #require(matches.first)
            }
            #expect(placement == placement.sorted())
            return (paragraph, placement)
        }
        var settings = try settings()
        let split = try checkedPlacement(await logicalPages(source, settings))
        #expect(split.rows.first == split.paragraph)
        #expect(try #require(split.rows.last) > split.paragraph)

        settings.finish.breaks.keepsTablesWhole = true
        let whole = try checkedPlacement(await logicalPages(source, settings))
        let wholePage = try #require(whole.rows.first)
        #expect(wholePage == whole.paragraph + 1)
        #expect(whole.rows.allSatisfy { $0 == wholePage })
    }

    @Test("既定では見出しで改ページしない", .timeLimit(.minutes(1)))
    func noBreakByDefault() async throws {
        #expect(try await logicalPages(markdown(chapters), try settings()).pageCount == 1)
    }

    @Test("章の前の改ページは最初の見出しの前を除いて章ごとにページを分ける", .timeLimit(.minutes(1)))
    func breaksBeforeChapters() async throws {
        var settings = try settings()
        settings.finish.breaks.h1 = .page
        let pages = texts(try await logicalPages(markdown("前書き\n\n" + chapters), settings))
        #expect(pages.count == 3)
        #expect(pages[0].contains("前書き") && pages[0].contains("第一章"))
        #expect(pages[2].contains("第三章"))
    }

    @Test("右ページからは片面では白紙を足さず、両面では章を奇数ページに置く", .timeLimit(.minutes(1)))
    func rightPages() async throws {
        var settings = try settings()
        settings.finish.breaks.h1 = .rightPage
        #expect(try await logicalPages(markdown(chapters), settings).pageCount == 3)
        settings.layout = .a4Duplex
        let prepared = try await DocumentRenderer().prepare(markdown(chapters), settings: settings)
        let pages = texts(prepared.logicalDocument)
        #expect(pages.count == 5)
        #expect(pages[0].contains("第一章"))
        #expect(pages[1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        #expect(pages[2].contains("第二章"))
        #expect(pages[4].contains("第三章"))
        #expect(prepared.blankPages == [1, 3])
    }

    @Test("原文の記法の改ページは既定で効き、切ると何も出さない", .timeLimit(.minutes(1)))
    func sourceBreaks() async throws {
        let source = markdown("前\n\n<!--BREAK-->\n\n中\n\n\\newpage\n\n後\n")
        var settings = try settings()
        #expect(try await logicalPages(source, settings).pageCount == 3)
        settings.finish.breaks.ignoredSyntaxes = [.comment, .newpage]
        let pages = texts(try await logicalPages(source, settings))
        #expect(pages.count == 1)
        #expect(!pages[0].contains("newpage"))
    }

    @Test("--- は頼んだときだけ改ページにする", .timeLimit(.minutes(1)))
    func thematicBreak() async throws {
        let source = markdown("前\n\n---\n\n後\n")
        var settings = try settings()
        #expect(try await logicalPages(source, settings).pageCount == 1)
        settings.finish.breaks.breaksAtThematicBreaks = true
        #expect(try await logicalPages(source, settings).pageCount == 2)
    }

    @Test("見出しの規則と原文の改ページが同じ場所に重なっても白紙にしない", .timeLimit(.minutes(1)))
    func overlappingBreaks() async throws {
        var settings = try settings()
        settings.finish.breaks.h1 = .page
        let source = markdown("# 一\n\n本文\n\n<!--BREAK-->\n\n# 二\n\n本文\n")
        #expect(try await logicalPages(source, settings).pageCount == 2)
    }

    @Test("先頭に足す目次は同じ組版で見出しの番号を載せ、本文の番号と合う", .timeLimit(.minutes(1)))
    func frontContents() async throws {
        var settings = try settings()
        settings.finish.breaks.h1 = .page
        settings.finish.legacyPresetContents.mode = .front
        let prepared = try await DocumentRenderer().prepare(markdown(chapters), settings: settings)
        let pages = texts(prepared.logicalDocument)
        #expect(pages.count == 4)
        #expect(pages[0].contains("目次"))
        let lines = pages[0].components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(lines.contains { $0.contains("第一章") })
        // The contents take page 1, so the three chapters stand on pages 2, 3 and 4.
        #expect(pages[0].contains("2") && pages[0].contains("3") && pages[0].contains("4"))
        #expect(pages[1].contains("第一章"))
        #expect(prepared.addedContentsPages == 1)
    }

    @Test("目次と右ページ用の白紙を足しても、PDF の目次は本文の各章を指す", .timeLimit(.minutes(1)))
    func frontContentsWithRightPages() async throws {
        var settings = try settings(.a4Duplex)
        settings.finish.breaks.h1 = .rightPage
        settings.finish.legacyPresetContents.mode = .front
        let prepared = try await DocumentRenderer().prepare(markdown(chapters), settings: settings)
        let document = prepared.logicalDocument
        let pages = texts(document)
        #expect(prepared.addedContentsPages == 1)
        #expect(prepared.blankPages == [1, 3, 5])
        let actual = ["第一章", "第二章", "第三章"].compactMap { heading in
            pages.indices.dropFirst().first { pages[$0].contains(heading) }
        }
        #expect(actual == [2, 4, 6])
        let contents = try #require(document.page(at: 0))
        let destinations = contents.annotations.compactMap { annotation in
            ((annotation.action as? PDFActionGoTo)?.destination ?? annotation.destination)?.page
        }
        #expect(Set(destinations.map { document.index(for: $0) }) == Set(actual))
    }

    @Test("目次が 2 ページになっても本文の番号と合う", .timeLimit(.minutes(1)))
    func longContents() async throws {
        let titles = (1...40).map { "章\($0)番" }
        let text = titles.map { "# \($0)\n\n本文\n" }.joined(separator: "\n")
        var settings = try settings()
        settings.finish.breaks.h1 = .page
        settings.finish.legacyPresetContents.mode = .front
        let prepared = try await DocumentRenderer().prepare(markdown(text), settings: settings)
        #expect(prepared.addedContentsPages == 2)
        let pages = texts(prepared.logicalDocument)
        #expect(pages.count == 42)
        #expect(pages[2].contains("章1番"))
        // The first chapter comes after two pages of contents.
        let row = pages[0].components(separatedBy: .newlines).first { $0.contains("章1番") }
        #expect(row?.contains("3") == true)
    }

    /// A renderer whose contents take the next of `contentsPages` pages at each layout, with one page of text.
    private func renderer(contentsPages: [Int], layouts: @escaping @MainActor (Int) -> Void) -> DocumentRenderer {
        var count = 0
        return DocumentRenderer(paginate: { request in
            guard case .html(let html, _) = request.source, html.contains("paper-toc-title") else {
                return try RenderingFixtures.pdf(size: request.pageSize)
            }
            let pages = contentsPages[min(count, contentsPages.count - 1)]
            count += 1
            layouts(count)
            return try RenderingFixtures.pdf(count: pages, size: request.pageSize)
        })
    }

    @Test("目次を組み直してページ数が落ち着いたら、そこで止める", .timeLimit(.minutes(1)))
    func contentsSettle() async throws {
        var layouts = 0
        let renderer = renderer(contentsPages: [2, 2, 9]) { layouts = $0 }
        var settings = try settings()
        settings.finish.legacyPresetContents.mode = .front
        let prepared = try await renderer.prepare(markdown("# 一\n\n本文\n"), settings: settings)
        #expect(layouts == 2)
        #expect(prepared.addedContentsPages == 2)
        #expect(prepared.logicalDocument.pageCount == 3)
    }

    @Test("最後の組み直しでページ数が変わっても、目次のページを落とさず本文を続ける", .timeLimit(.minutes(1)))
    func contentsNeverSettle() async throws {
        var layouts = 0
        let renderer = renderer(contentsPages: [2, 3, 4]) { layouts = $0 }
        var settings = try settings()
        settings.finish.legacyPresetContents.mode = .front
        let prepared = try await renderer.prepare(markdown("# 一\n\n本文\n"), settings: settings)
        #expect(layouts == 3)
        #expect(prepared.addedContentsPages == 4)
        #expect(prepared.logicalDocument.pageCount == 5)
    }

    @Test("切った記法の直後の見出しは見出しの規則で改ページする", .timeLimit(.minutes(1)))
    func headingAfterIgnoredBreak() async throws {
        var settings = try settings()
        settings.finish.breaks.h1 = .page
        settings.finish.breaks.ignoredSyntaxes = [.comment]
        let source = markdown("# 一\n\n本文\n\n<!--BREAK-->\n\n# 二\n\n本文\n")
        #expect(try await logicalPages(source, settings).pageCount == 2)
    }

    @Test("原稿に目次が零・一・二個ある場合の仕上げを、組版に渡す本文と差し込んだページで確かめる")
    func readingContentsMatrix() async throws {
        let header = "---\ntoc: true\n---\n"
        let markdown = "# Alpha\n\n## Bravo\n\n[TOC]"
        let cases: [(DocumentFormat, String, Int)] = [
            (.org, "* Alpha\n** Bravo", 0), (.org, "#+OPTIONS: toc:1\n* Alpha\n** Bravo", 1),
            (.markdown, header + markdown, 2), (.quarto, header + markdown, 2),
            (.rMarkdown, "---\noutput:\n  html_document:\n    toc: true\n---\n" + markdown, 2),
            (.rMarkdown, "---\noutput: html_document\n---\n" + markdown, 1),
        ]
        let modes: [(PaperTOC.Mode, Bool, Bool, Int)] = [
            (.hidden, false, true, 0), (.source, false, false, 0),
            (.front, false, true, 1), (.front, true, false, 1),
        ]
        let base = try settings()
        for (format, text, navCount) in cases {
            let source = DocumentSource(data: Data(text.utf8), format: format)
            for (mode, keep, hides, added) in modes {
                var bodyHTML: String?
                let renderer = DocumentRenderer(paginate: { request in
                    if case .html(let html, _) = request.source, !html.contains("paper-toc-title") {
                        bodyHTML = html
                    }
                    return try RenderingFixtures.pdf(size: request.pageSize)
                })
                var settings = base
                settings.finish.legacyPresetContents.mode = mode
                settings.finish.legacyPresetContents.keepsSourceTOC = keep
                let pages = try await renderer.prepare(source, settings: settings)
                let body = try #require(bodyHTML)
                #expect(body.components(separatedBy: "<nav class=\"toc\"").count - 1 == navCount)
                #expect(body.contains("nav.toc { display: none !important; }") == hides)
                #expect(pages.addedContentsPages == added)
                #expect(pages.logicalDocument.pageCount == 1 + added)
            }
        }
    }

    @Test("七形式で先頭と本文中の目次を独立して組み、指定時だけ先頭に一ページ足す")
    func unifiedContentsMatrix() async throws {
        let cases: [(DocumentFormat, String, Int)] = [
            (.org, "* Alpha\n#+TOC: headlines 2\n** Bravo", 1),
            (.markdown, "# Alpha\n\n[TOC]\n\n## Bravo", 1),
            (.quarto, "# Alpha\n\n[TOC]\n\n## Bravo", 1),
            (.rst, "Alpha\n=====\n\n.. contents::\n   :local:\n\nBravo\n-----\n\nCharlie\n-----", 1),
            (.asciidoc, "= Title\n:toc: macro\n\ntoc::[]\n\n== Alpha\n\n== Bravo", 1),
            (.mediawiki, "== Alpha ==\n__TOC__\n=== Bravo ===", 1),
            (.djot, "# Alpha\n\n## Bravo", 0),
        ]
        let base = try settings()
        for (format, manuscript, textCount) in cases {
            let source = DocumentSource(data: Data(manuscript.utf8), format: format)
            var body = ""
            let renderer = DocumentRenderer(paginate: { request in
                if case .html(let html, _) = request.source, !html.contains("paper-toc-title") { body = html }
                return try RenderingFixtures.pdf(size: request.pageSize)
            })
            for present in [false, true] {
                for separate in [false, true] {
                    for hidden in [false, true] {
                        var settings = base
                        settings.orgReading.defaults.tableOfContents = present ? .levels(2) : .off
                        settings.formatReading.set(
                            .outline(present: present, depth: .levels(2)), for: .tableOfContents, format: format)
                        settings.finish.contents.placement = separate ? .page : .inline
                        settings.finish.contents.inText = hidden ? .hidden : .asWritten
                        let pages = try await renderer.prepare(source, settings: settings)
                        #expect(pages.facts?.contentsKinds.contains(.text) == (textCount > 0), "\(format)")
                        let hiddenCount = body.components(separatedBy: " data-surimono-hidden>").count - 1
                        let navCount = body.components(separatedBy: "<nav class=\"toc\"").count - 1
                        #expect(hiddenCount == (hidden ? textCount : 0), "\(format)")
                        #expect(navCount == textCount + (present && !separate ? 1 : 0), "\(format)")
                        #expect(pages.addedContentsPages == (present && separate ? 1 : 0), "\(format)")
                        #expect(pages.logicalDocument.pageCount == 1 + (present && separate ? 1 : 0))
                    }
                }
            }
        }
    }

    private func oldHiddenContents() throws -> DocumentSettings {
        let json = """
            {"printFinish":{"contents":{"placement":"inline","look":"dotted","inText":"hidden",
            "showsContents":true,"showsFigures":true,"showsTables":true}}}
            """
        return try JSONDecoder().decode(DocumentSettings.self, from: Data(json.utf8))
    }

    @Test("旧版の本文目次の非表示は、先頭目次を編集するまで原稿先頭の目次にも効く", arguments: [false, true])
    func rstSavedHiddenContents(separatePage: Bool) async throws {
        let text = ".. contents:: Map\n\nOne\n===\n\n.. contents:: Local\n   :local:\n\nChild\n-----\n\nTwo\n==="
        let source = DocumentSource(data: Data(text.utf8), format: .rst)
        var document = try oldHiddenContents()
        if separatePage { document.printFinish?.contents.placement = .page }
        let base = try settings()
        var html = ""
        let renderer = DocumentRenderer(paginate: { request in
            if case .html(let body, _) = request.source, !body.contains("paper-toc-title") { html = body }
            return try RenderingFixtures.pdf(size: request.pageSize)
        })
        func render(_ document: DocumentSettings) async throws -> PreparedRender {
            var settings = base
            settings.finish = try #require(document.printFinish)
            settings.formatReading = document.formatReading
            return try await renderer.prepare(source, settings: settings)
        }
        let old = try await render(document)
        let facts = try #require(old.facts)
        #expect(facts.contentsInstructions.present?.value == true)
        #expect(facts.visibleContentsEntries.isEmpty && old.addedContentsPages == 0)
        #expect(html.components(separatedBy: " data-surimono-hidden>").count - 1 == 2)
        #expect(html.contains("nav[data-surimono-hidden] { display: none !important; }"))
        #expect(html.contains(">Map</p>") && html.contains(">Local</p>"))

        let before = document
        let migrated = document.migrateContents(format: .rst, facts: facts)
        #expect(!migrated)
        document.setLeadContents(.off, format: .rst, facts: facts, defaults: .init(), orgDefaults: .surimono)
        #expect(document == before)

        // A lead already chosen in the old finish was separate from both manuscript directives.
        var oldWithLead = document
        oldWithLead.formatReading.set(.outline(present: true, depth: .all), for: .tableOfContents, format: .rst)
        let extra = try await render(oldWithLead)
        #expect(extra.addedContentsPages == (separatePage ? 1 : 0))
        #expect(html.components(separatedBy: "<nav class=\"toc\"").count - 1 == (separatePage ? 2 : 3))
        #expect(html.components(separatedBy: " data-surimono-hidden>").count - 1 == 2)

        document.printFinish?.contents.look = .plain
        document = try JSONDecoder().decode(DocumentSettings.self, from: JSONEncoder().encode(document))
        let reopened = try await render(document)
        #expect(reopened.facts?.visibleContentsEntries.isEmpty == true && reopened.addedContentsPages == 0)
        #expect(html.components(separatedBy: " data-surimono-hidden>").count - 1 == 2)

        document.setLeadContents(.levels(1), format: .rst, facts: facts, defaults: .init(), orgDefaults: .surimono)
        document = try JSONDecoder().decode(DocumentSettings.self, from: JSONEncoder().encode(document))
        let edited = try await render(document)
        #expect(edited.addedContentsPages == (separatePage ? 1 : 0))
        #expect(edited.facts?.contentsKinds == [.lead, .text])
        #expect(html.contains(">Map</p>") == !separatePage)
        #expect(html.contains(">Local</p>") && html.components(separatedBy: " data-surimono-hidden>").count - 1 == 1)
    }

    private func oldChapterContents() throws -> DocumentSettings {
        let json = #"{"printFinish":{"toc":{"mode":"front","depth":"chapters","keepsSourceTOC":false}}}"#
        return try JSONDecoder().decode(DocumentSettings.self, from: Data(json.utf8))
    }

    @Test("旧版の rST の別ページ目次は見た目だけを変えて保存しても章だけを載せる", arguments: [nil, 1, 2] as [Int?])
    func rstFrontLook(fileDepth: Int?) async throws {
        let option = fileDepth.map { "\n   :depth: \($0)" } ?? ""
        let text = ".. contents:: Map" + option + "\n\nOne\n===\n\nChild\n-----\n\nTwo\n==="
        let source = DocumentSource(data: Data(text.utf8), format: .rst)
        var document = try oldChapterContents()
        #expect(document.formatReading.isEmpty)
        var settings = try settings()
        var body = ""
        var front = ""
        let renderer = DocumentRenderer(paginate: { request in
            if case .html(let html, _) = request.source {
                if html.contains("paper-toc-title") { front = html } else { body = html }
            }
            return try RenderingFixtures.pdf(size: request.pageSize)
        })
        settings.finish = try #require(document.printFinish)
        let old = try await renderer.prepare(source, settings: settings)
        #expect(old.addedContentsPages == 1)
        #expect(front.matches(of: /class="paper-toc-text">([^<]*)</).map { String($0.1) } == ["One", "Two"])
        let facts = try #require(old.facts)
        #expect(facts.contentsInstructions.present?.value == true)
        #expect(facts.contentsInstructions.depth?.value == fileDepth.map(ReadingDepth.levels))

        let migrated = document.migrateContents(format: .rst, facts: facts, editing: .finish)
        #expect(migrated)
        document.printFinish?.contents.look = .ruled
        document = try JSONDecoder().decode(DocumentSettings.self, from: JSONEncoder().encode(document))
        settings.finish = try #require(document.printFinish)
        settings.formatReading = document.formatReading
        #expect(settings.finish.originalPresetContents == nil && settings.finish.contents.look == .ruled)
        #expect(document.formatReading.leadContents(for: .rst) == .levels(1))
        front = ""
        body = ""
        let reopened = try await renderer.prepare(source, settings: settings)
        #expect(reopened.addedContentsPages == 1)
        #expect(front.matches(of: /class="paper-toc-text">([^<]*)</).map { String($0.1) } == ["One", "Two"])
        #expect(body.contains(">Map</p>") && body.contains(" data-surimono-hidden>"))
        #expect(body.contains("nav[data-surimono-hidden] { display: none !important; }"))
        #expect(reopened.facts?.visibleContentsEntries.isEmpty == true)
    }

    @Test("原稿が先頭目次を指定する他形式では旧版の別ページの見た目を変えても原稿指定が効く")
    func nativeFrontLook() async throws {
        let headings = "# One\n## Child\n# Two"
        let cases: [(DocumentFormat, String, [String])] = [
            (.markdown, "---\ntoc: true\n---\n" + headings, ["One", "Two"]),
            (.quarto, "---\ntoc: true\ntoc-depth: 2\n---\n" + headings, ["One", "Child", "Two"]),
            (.rMarkdown, "---\noutput:\n  html_document:\n    toc: true\n---\n" + headings, ["One", "Two"]),
            (.mediawiki, "__FORCETOC__\n== One ==\n=== Child ===\n== Two ==", ["One", "Two"]),
            (.asciidoc, "= Title\n:toc:\n\n== One\n\n=== Child\n\n== Two", ["One", "Two"]),
            (.org, "#+OPTIONS: toc:2\n* One\n** Child\n* Two", ["One", "Child", "Two"]),
        ]
        let base = try settings()
        for (format, text, labels) in cases {
            var front = ""
            let renderer = DocumentRenderer(paginate: { request in
                if case .html(let html, _) = request.source, html.contains("paper-toc-title") { front = html }
                return try RenderingFixtures.pdf(size: request.pageSize)
            })
            let source = DocumentSource(data: Data(text.utf8), format: format)
            var document = try oldChapterContents()
            var settings = base
            settings.finish = try #require(document.printFinish)
            let old = try await renderer.prepare(source, settings: settings)
            let facts = try #require(old.facts)
            let migrated = document.migrateContents(format: format, facts: facts, editing: .finish)
            #expect(migrated)
            document.printFinish?.contents.look = .ruled
            settings.finish = try #require(document.printFinish)
            settings.formatReading = document.formatReading
            settings.orgReading = OrgReadingSettings(document: document.orgReading ?? .init())
            front = ""
            let pages = try await renderer.prepare(source, settings: settings)
            #expect(pages.addedContentsPages == 1, "\(format)")
            #expect(front.matches(of: /class="paper-toc-text">([^<]*)</).map { String($0.1) } == labels, "\(format)")
        }
    }

    @Test("ファイルの先頭指定と本文の目次が同時にあるとき、配置は先頭だけを移す", arguments: [false, true])
    func fileLeadAndMarker(oldHidden: Bool) async throws {
        let cases: [(DocumentFormat, String)] = [
            (.org, "#+OPTIONS: toc:1\n* Alpha\n#+TOC: headlines 1\n* Bravo"),
            (.markdown, "---\ntoc: true\n---\n# Alpha\n\n[TOC]\n\n# Bravo"),
            (.quarto, "---\ntoc: true\n---\n# Alpha\n\n[TOC]\n\n# Bravo"),
            (.rMarkdown, "---\noutput:\n  html_document:\n    toc: true\n---\n# Alpha\n\n[TOC]\n\n# Bravo"),
            (.asciidoc, "= Title\n:toc:\n\n== Alpha\n\ntoc::[]\n\n== Bravo"),
            (.mediawiki, "__FORCETOC__\n== Alpha ==\n__TOC__\n== Bravo =="),
        ]
        let base = try settings()
        for (format, text) in cases {
            var html = ""
            let renderer = DocumentRenderer(paginate: { request in
                if case .html(let body, _) = request.source, !body.contains("paper-toc-title") { html = body }
                return try RenderingFixtures.pdf(size: request.pageSize)
            })
            let source = DocumentSource(data: Data(text.utf8), format: format)
            for page in [false, true] {
                var settings = base
                if oldHidden { settings.finish = try #require(try oldHiddenContents().printFinish) }
                settings.finish.contents.placement = page ? .page : .inline
                let prepared = try await renderer.prepare(source, settings: settings)
                #expect(prepared.facts?.contentsKinds.contains(.text) == true, "\(format)")
                #expect(html.components(separatedBy: "<nav class=\"toc\"").count - 1 == (page ? 1 : 2), "\(format)")
                let attribute = oldHidden ? " data-surimono-hidden>" : " data-surimono-in-text>"
                #expect(html.components(separatedBy: attribute).count - 1 == 1, "\(format)")
                #expect(prepared.addedContentsPages == (page ? 1 : 0), "\(format)")
            }
        }
    }

    @Test("配置を替えても原稿の目次リンクと別ページの掲載順・階層・除外が一致する")
    func identicalContentsEntries() async throws {
        let yaml = "---\ntoc: true\ntoc-depth: 1\n---\n"
        let qmd = "# A {#first}\n## B\n# Skip {.unlisted}\n# A {#last}"
        let cases: [(DocumentFormat, String, [String])] = [
            (.quarto, yaml + "# A\n## B", ["A"]),
            (.quarto, yaml + qmd, ["A", "A"]),
            (.rMarkdown, "---\noutput:\n  html_document:\n    toc: true\n    toc_depth: 1\n---\n" + qmd, ["A", "A"]),
            (.quarto, qmd, ["A", "A"]), (.quarto, yaml + "# Skip {.unlisted}", []),
            (.org, "* A\n** B\n* Skip\n:PROPERTIES:\n:UNNUMBERED: notoc\n:END:\n* C", ["A", "C"]),
            (.markdown, "---\ntoc: true\n---\n# A\n## B\n### C", ["B"]),
            (.mediawiki, "__FORCETOC__\n== A ==\n=== B ===\n==== C ====", ["B"]),
            (.asciidoc, "= Title\n:toc:\n\n== A\n\n=== B\n\n== C", ["A", "C"]),
            (.rst, "A\n===\n\nB\n---\n\nC\n===", ["A", "C"]),
            (.djot, "# A\n\n## B\n\n# C", ["A", "C"]),
        ]
        for (format, text, labels) in cases {
            var html = ""
            var front = ""
            let renderer = DocumentRenderer(paginate: { request in
                if case .html(let body, _) = request.source {
                    if body.contains("paper-toc-title") { front = body } else { html = body }
                }
                return try RenderingFixtures.pdf(size: request.pageSize)
            })
            var settings = try settings()
            settings.orgReading.defaults.tableOfContents = .levels(1)
            settings.formatReading.set(
                .outline(present: true, depth: .levels(1)), for: .tableOfContents, format: format)
            let source = DocumentSource(data: Data(text.utf8), format: format)
            _ = try await renderer.prepare(source, settings: settings)
            let links = DocumentOutline.contentsHeadings(in: html, navIndex: 0)
            #expect(links.map(\.text) == labels, "\(format)")
            #expect(links.allSatisfy { $0.id != nil })
            if text.contains("{#last}") { #expect(links.compactMap(\.id) == ["first", "last"]) }

            settings.finish.contents.placement = .page
            let pages = try await renderer.prepare(source, settings: settings)
            #expect((pages.facts?.leadEntries ?? []) == links, "\(format)")
            #expect(pages.addedContentsPages == (labels.isEmpty ? 0 : 1))
            let printed = front.matches(of: /class="paper-toc-text">([^<]*)</).map { String($0.1) }
            #expect(printed == labels, "\(format)")
        }
    }

    @Test("以前に自動移行して保存した前付けは、最初の目次編集までは旧版の掲載項目を保つ")
    func previouslyMigratedFront() async throws {
        let source = DocumentSource(data: Data("# A\n## B".utf8), format: .quarto)
        let saved = #"{"migratedTOC":{"mode":"front","depth":"chapters","look":"dotted","keepsSourceTOC":true}}"#
        var settings = try settings()
        settings.finish = try JSONDecoder().decode(PrintFinish.self, from: Data(saved.utf8))
        settings.formatReading.set(.outline(present: true, depth: .levels(1)), for: .tableOfContents, format: .quarto)
        var front = ""
        let renderer = DocumentRenderer(paginate: { request in
            if case .html(let html, _) = request.source, html.contains("paper-toc-title") { front = html }
            return try RenderingFixtures.pdf(size: request.pageSize)
        })
        for label in ["B", "A"] {
            let pages = try await renderer.prepare(source, settings: settings)
            #expect(pages.addedContentsPages == 1)
            #expect(front.matches(of: /class="paper-toc-text">([^<]*)</).map { String($0.1) } == [label])
            settings.finish.contents.look = .plain
        }
    }

    @Test("本文途中の二つの全体目次は個々の深さと位置を保ち、本文中の目次としてだけ隠せる")
    func rstContentsPosition() async throws {
        let text =
            "Alpha\n=====\n\nBefore.\n\n.. contents:: First\n   :depth: 1\n\nBetween.\n\n.. contents:: Second\n   :depth: 2\n\nAfter.\n\nBravo\n-----\n\nCharlie\n======="
        let fragment = RSTConverter.convert(text)
        #expect(fragment.contentsInstructions == .init())
        #expect(Set(fragment.contentsKinds.values) == [.text])
        let entries = (0..<2).map { DocumentOutline.contentsHeadings(in: fragment.body, navIndex: $0).map(\.text) }
        #expect(entries == [["Alpha", "Charlie"], ["Alpha", "Bravo", "Charlie"]])
        let source = DocumentSource(data: Data(text.utf8), format: .rst)
        var html = ""
        let renderer = DocumentRenderer(paginate: { request in
            if case .html(let body, _) = request.source { html = body }
            return try RenderingFixtures.pdf(size: request.pageSize)
        })
        var settings = try settings()
        settings.finish.contents.placement = .page
        for hidden in [false, true] {
            settings.finish.contents.inText = hidden ? .hidden : .asWritten
            let pages = try await renderer.prepare(source, settings: settings)
            #expect(pages.addedContentsPages == 0)
            let positions = ["Before.", ">First<", "Between.", ">Second<", "After."].compactMap {
                html.range(of: $0)?.lowerBound
            }
            #expect(positions.count == 5 && positions == positions.sorted())
            #expect(html.components(separatedBy: " data-surimono-hidden>").count - 1 == (hidden ? 2 : 0))
        }
    }

    @Test("旧版のLaTeXは三つの一覧を一括で扱い、前付けのページ数も保つ")
    func legacyLatexLists() async throws {
        let text =
            #"\documentclass{article}\begin{document}\section{A}\tableofcontents\listoffigures\listoftables\end{document}"#
        let source = DocumentSource(data: Data(text.utf8), format: .latex)
        let base = try settings()
        for mode in PaperTOC.Mode.allCases {
            for keep in [false, true] {
                var body = ""
                let renderer = DocumentRenderer(paginate: { request in
                    if case .html(let html, _) = request.source, !html.contains("paper-toc-title") { body = html }
                    return try RenderingFixtures.pdf(size: request.pageSize)
                })
                var settings = base
                settings.finish.legacyPresetContents.mode = mode
                settings.finish.legacyPresetContents.keepsSourceTOC = keep
                let pages = try await renderer.prepare(source, settings: settings)
                #expect(body.components(separatedBy: "<nav class=\"toc\"").count - 1 == 3)
                #expect(
                    body.contains("nav.toc { display: none !important; }")
                        == (mode == .hidden || mode == .front && !keep))
                #expect(pages.addedContentsPages == (mode == .front ? 1 : 0))
            }
        }
    }

    @Test("先頭に足すと原文の目次は隠れ、残す設定なら両方出る", .timeLimit(.minutes(1)))
    func sourceContentsWithFront() async throws {
        let source = markdown("[TOC]\n\n# 第一章\n\n本文\n")
        var settings = try settings()
        settings.finish.legacyPresetContents.mode = .hidden
        #expect(
            texts(try await logicalPages(source, settings)).joined().components(separatedBy: "第一章").count - 1 == 1)
        settings.finish.legacyPresetContents.mode = .front
        let front = texts(try await logicalPages(source, settings))
        #expect(front.count == 2)
        #expect(front[1].components(separatedBy: "第一章").count - 1 == 1)
        settings.finish.legacyPresetContents.keepsSourceTOC = true
        let both = texts(try await logicalPages(source, settings))
        #expect(both[1].components(separatedBy: "第一章").count - 1 == 2)
    }

    @Test("原文の目次があっても右ページの章は見出しの本物の位置で判定する", .timeLimit(.minutes(1)))
    func rightPagesWithSourceContents() async throws {
        var settings = try settings(.a4Duplex)
        settings.finish.breaks.h1 = .rightPage
        let pages = texts(try await logicalPages(markdown("[TOC]\n\n" + chapters), settings))
        #expect(pages.count == 5)
        #expect(pages[2].contains("第二章"))
        #expect(pages[4].contains("第三章"))
    }

    @Test("ヘッダーの文字は PDF に入り、足した白紙には入らない", .timeLimit(.minutes(1)))
    func furnitureText() async throws {
        var settings = try settings(.a4Duplex)
        settings.finish.breaks.h1 = .rightPage
        settings.options.furniture = .name
        settings.documentName = "手引き.md"
        let result = try await DocumentRenderer().render(markdown(chapters), settings: settings)
        let sides = texts(result.sheetDocument)
        #expect(sides[0].contains("手引き.md"))
        #expect(sides[0].contains("1 / 5"))
        #expect(!sides[1].contains("手引き.md"))
        #expect(sides[2].contains("3 / 5"))
    }

    @Test("ヘッダーは PDF の文書にも画像の文書にも効く", .timeLimit(.minutes(1)))
    func furnitureOnEveryFormat() async throws {
        var settings = try settings()
        settings.options.furniture = .name
        settings.documentName = "資料"
        let pdf = DocumentSource(
            data: try #require(RenderingFixtures.pdf(count: 2).dataRepresentation()), format: .pdf)
        let sheets = try await DocumentRenderer().render(pdf, settings: settings).sheetDocument
        #expect(texts(sheets)[1].contains("2 / 2"))
        #expect(texts(sheets)[0].contains("資料"))
        let image = DocumentSource(data: try RenderingFixtures.image(), format: .image)
        #expect(texts(try await DocumentRenderer().render(image, settings: settings).sheetDocument)[0].contains("資料"))
        let html = DocumentSource(
            data: Data("<title>題</title><p>本文</p>".utf8), format: .html)
        settings.options.furniture.topLeft = "{題名}"
        #expect(texts(try await DocumentRenderer().render(html, settings: settings).sheetDocument)[0].contains("題"))
    }

    @Test("最初のページに入れない設定は 1 ページ目を飛ばす", .timeLimit(.minutes(1)))
    func skipsFirstPage() async throws {
        var settings = try settings()
        settings.options.furniture.bottomCenter = "第{ページ}面"
        settings.options.furniture.skipsFirstPage = true
        let pdf = DocumentSource(
            data: try #require(RenderingFixtures.pdf(count: 2).dataRepresentation()), format: .pdf)
        let sides = texts(try await DocumentRenderer().render(pdf, settings: settings).sheetDocument)
        #expect(!sides[0].contains("面"))
        #expect(sides[1].contains("面"))
    }

    @Test("日付は今日を書式で出す", .timeLimit(.minutes(1)))
    func date() async throws {
        var settings = try settings()
        settings.options.furniture.topRight = "{日付}"
        settings.options.furniture.dateFormat = "YYYY"
        let renderer = DocumentRenderer()
        renderer.now = { Date(timeIntervalSince1970: 1_800_000_000) }
        let pdf = DocumentSource(data: try #require(RenderingFixtures.pdf().dataRepresentation()), format: .pdf)
        #expect(texts(try await renderer.render(pdf, settings: settings).sheetDocument)[0].contains("2027"))
    }

    @Test("余白は上下左右を別々に組版へ通す", .timeLimit(.minutes(1)))
    func sideMargins() async throws {
        var settings = try settings()
        settings.options.margins = PageMargins(top: 10, left: 30, bottom: 20, right: 5)
        var requests: [WebPaginator.Margins] = []
        let renderer = DocumentRenderer(paginate: { request in
            requests.append(request.margins)
            return try RenderingFixtures.pdf(size: request.pageSize)
        })
        _ = try await renderer.prepare(markdown("本文"), settings: settings)
        #expect(requests.first == WebPaginator.Margins(settings.options.margins))
    }

    @Test("余白を内側・外側にすると偶数ページの本文だけが動く", .timeLimit(.minutes(1)))
    func mirroredMargins() async throws {
        var settings = try settings(.a4Duplex)
        settings.options.margins = PageMargins(top: 15, left: 30, bottom: 15, right: 10)
        let source = markdown("一\n\n<!--BREAK-->\n\n二\n")
        func textStart(_ page: PDFPage?) throws -> CGFloat {
            let page = try #require(page)
            let box = page.bounds(for: .cropBox)
            let bounds = try #require(page.selection(for: box)).bounds(for: page)
            return bounds.minX - box.minX
        }
        let plain = try await logicalPages(source, settings)
        settings.options.mirrorsMargins = true
        let mirrored = try await logicalPages(source, settings)
        #expect(mirrored.pageCount == 2)
        #expect(try abs(textStart(mirrored.page(at: 0)) - textStart(plain.page(at: 0))) < 0.5)
        // 20 mm between the two margins is 56.7 pt to the left.
        #expect(try abs(textStart(plain.page(at: 1)) - textStart(mirrored.page(at: 1)) - 56.7) < 1)
    }

    @Test("余白が奇数ページと偶数ページで入れ替わっても用紙の大きさは変わらない", .timeLimit(.minutes(1)))
    func mirroredSheets() async throws {
        var settings = try settings(.a4Duplex)
        settings.options.margins = PageMargins(top: 15, left: 30, bottom: 15, right: 10)
        settings.options.mirrorsMargins = true
        let result = try await DocumentRenderer().render(markdown("一\n\n<!--BREAK-->\n\n二\n"), settings: settings)
        let size = try #require(result.sheetDocument.page(at: 1)).bounds(for: .mediaBox).size
        #expect(abs(size.width - PaperSize.a4.size.width) < 0.5)
    }

    @Test("仕上げの変更はヘッダーだけなら組み直さず、改ページなら組み直す", .timeLimit(.minutes(1)))
    func caching() async throws {
        let renderer = DocumentRenderer(paginate: { request in try RenderingFixtures.pdf(size: request.pageSize) })
        var settings = try settings()
        let source = markdown("本文")
        _ = try await renderer.prepare(source, settings: settings)
        settings.options.furniture = .name
        _ = try await renderer.prepare(source, settings: settings)
        #expect(renderer.logicalRenderCount == 1)
        settings.finish.breaks.h1 = .page
        _ = try await renderer.prepare(source, settings: settings)
        #expect(renderer.logicalRenderCount == 2)
    }

    @Test("B4 中綴じは B5 の論理ページを面付けする", .timeLimit(.minutes(1)))
    func bSeriesBooklet() async throws {
        let pdf = DocumentSource(
            data: try #require(RenderingFixtures.pdf(count: 4, size: PaperSize.b5.size).dataRepresentation()),
            format: .pdf)
        let result = try await DocumentRenderer().render(pdf, settings: try settings(.b4BookletB5))
        let size = try #require(result.sheetDocument.page(at: 0)).bounds(for: .mediaBox).size
        #expect(abs(size.width - PaperSize.b4.size.height) < 0.5)
        #expect(result.plan.sheetCount == 1)
    }

    @Test("文書の数字を結果に載せる", .timeLimit(.minutes(1)))
    func facts() async throws {
        let prepared = try await DocumentRenderer().prepare(markdown("# 題\n\n本文\n"), settings: try settings())
        #expect(prepared.facts?.statistics.characters == 3)
        #expect(prepared.facts?.headings.map(\.text) == ["題"])
    }

    @Test("紙のあるテーマでは足した白紙と目次にも紙を敷き、動かした本文の下の紙は動かない", .timeLimit(.minutes(1)))
    func paperUnderFinishedPages() async throws {
        let previous = WebPaginator.clearBackground
        WebPaginator.clearBackground = try RenderingFixtures.clearBackground()
        defer { WebPaginator.clearBackground = previous }
        _ = NSApplication.shared
        var settings = try settings(.a4Duplex)
        settings.theme = try #require(PrintThemeLibrary.load().first { $0.id == "washi" })
        settings.finish.breaks.h1 = .rightPage
        settings.finish.legacyPresetContents.mode = .front
        settings.options.margins = PageMargins(top: 15, left: 30, bottom: 15, right: 10)
        settings.options.mirrorsMargins = true
        let document = try await logicalPages(markdown(chapters), settings)
        // Contents, blank, then the three chapters on odd pages with a blank before each of the last two.
        #expect(document.pageCount == 7)
        for index in 0..<document.pageCount {
            let pixels = try PagePixels(try #require(document.page(at: index)))
            for point in [CGPoint(x: 6, y: 6), CGPoint(x: 590, y: 838)] {
                let color = pixels.color(atX: point.x, y: point.y)
                #expect(abs(color.red - 0xfc) <= 3 && abs(color.blue - 0xf5) <= 3, "page \(index + 1)")
            }
        }
    }
}

extension PrintFinishRenderingTests {
    @Test("Markdown は既定・文書・原稿を成分ごとに解決し、目次と PDF のしおりに同じ番号を渡す")
    func markdownReadingLayers() async throws {
        let source = markdown(
            "---\nnumber-sections: true\ntoc-depth: 1\ntoc-title: List & Notes\n---\n# Book\n\n## *One*\n\n### Child\n\nFirst\nsecond"
        )
        var captured = ""
        let renderer = DocumentRenderer(paginate: { request in
            if case .html(let html, _) = request.source { captured = html }
            return try RenderingFixtures.pdf(pages: [["Book", "1. One", "1.1. Child"]], size: request.pageSize)
        })
        var settings = try settings()
        settings.formatReadingDefaults.set(.toggle(true), for: .preserveBreaks, format: .markdown)
        settings.formatReadingDefaults.set(
            .outline(present: true, depth: .all), for: .tableOfContents, format: .markdown)
        settings.formatReadingDefaults.set(
            .outline(present: true, depth: .all), for: .sectionNumbers, format: .markdown)
        settings.formatReading.set(
            .outline(present: false, depth: .all), for: .sectionNumbers, format: .markdown,
            defaults: settings.formatReadingDefaults)
        let prepared = try await renderer.prepare(source, settings: settings)
        #expect(captured.contains(" own-heading-numbers") && captured.contains("First<br>\nsecond"))
        let facts = try #require(prepared.facts)
        #expect(facts.headings.map(\.text) == ["Book", "1. One", "1.1. Child"])
        #expect(facts.leadEntries?.map(\.text) == ["1. One"])
        let outline = await ReadingPDFExporter.outline(
            of: source, in: prepared.logicalDocument, proof: .shown,
            includesSourceContents: true, facts: facts)
        let chapter = try #require(ReadingBookmark.tree(from: outline.entries).first?.children.first)
        #expect(chapter.entry.title == "1. One" && chapter.children.first?.entry.title == "1.1. Child")

        settings.formatReading.setAllowsFileChanges(true, for: .markdown)
        settings.formatReading.set(
            .toggle(false), for: .preserveBreaks, format: .markdown, defaults: settings.formatReadingDefaults)
        let changed = try await renderer.prepare(source, settings: settings)
        #expect(changed.facts?.headings.map(\.text) == ["Book", "One", "Child"])
        #expect(captured.contains("First\nsecond") && !captured.contains("First<br>"))
        settings.finish.contents.placement = .page
        let paper = try await renderer.prepare(source, settings: settings)
        #expect(paper.addedContentsPages == 1 && captured.contains(">List &amp; Notes</h1>"))
    }
}

extension PrintFinishRenderingTests {
    @Test(
        "Quarto と R Markdown は原稿・文書・既定の順で番号と目次を組み、しおりにも同じ番号を渡す",
        arguments: [DocumentFormat.quarto, .rMarkdown])
    func computationalReadingLayers(format: DocumentFormat) async throws {
        let header =
            format == .quarto
            ? "format:\n  pdf:\n    number-sections: true\n    toc-depth: 2"
            : "output:\n  html_document:\n    number_sections: true\n    toc_depth: 2"
        let body = "[TOC]\n\n# Book\n\n## One\n\n### Child"
        let source = DocumentSource(data: Data(("---\n" + header + "\n---\n" + body).utf8), format: format)
        var captured = ""
        let renderer = DocumentRenderer(paginate: { request in
            if case .html(let html, _) = request.source { captured = html }
            return try RenderingFixtures.pdf(pages: [["1 Book", "1.1 One", "1.1.1 Child"]], size: request.pageSize)
        })
        var settings = try settings()
        func numbering(_ enabled: Bool) -> ReadingSettingValue {
            format == .quarto ? .outline(present: enabled, depth: .all) : .toggle(enabled)
        }
        settings.formatReadingDefaults.set(numbering(true), for: .sectionNumbers, format: format)
        settings.formatReading.set(
            numbering(false), for: .sectionNumbers, format: format, defaults: settings.formatReadingDefaults)
        settings.formatReadingDefaults.set(.outline(present: true, depth: .all), for: .tableOfContents, format: format)
        let prepared = try await renderer.prepare(source, settings: settings)
        let facts = try #require(prepared.facts)
        #expect(facts.headings.map(\.text) == ["1 Book", "1.1 One", "1.1.1 Child"])
        #expect(facts.leadEntries?.map(\.text) == ["1 Book", "1.1 One"])
        #expect(DocumentOutline.contentsHeadings(in: captured, navIndex: 1).map(\.text) == ["1.1 One", "1.1.1 Child"])
        let outline = await ReadingPDFExporter.outline(
            of: source, in: prepared.logicalDocument, proof: .shown,
            includesSourceContents: true, facts: facts)
        let book = try #require(ReadingBookmark.tree(from: outline.entries).first)
        #expect(book.entry.title == "1 Book" && book.children.first?.children.first?.entry.title == "1.1.1 Child")

        settings.formatReading.setAllowsFileChanges(true, for: format)
        settings.formatReading.set(
            .outline(present: true, depth: .levels(1)), for: .tableOfContents, format: format,
            file: facts.contentsInstructions, defaults: settings.formatReadingDefaults)
        let changed = try await renderer.prepare(source, settings: settings)
        #expect(changed.facts?.headings.map(\.text) == ["Book", "One", "Child"])
        #expect(changed.facts?.leadEntries?.map(\.text) == ["Book"])
        settings.formatReading.revert(.sectionNumbers, for: format)
        let restored = try await renderer.prepare(source, settings: settings)
        #expect(restored.facts?.headings.first?.text == "1 Book")
    }

    @Test("AsciiDoc の原稿・文書・既定の番号と深さが二つの目次としおりに届く")
    func asciiDocReadingLayers() async throws {
        let text = "= Book\n:toc:\n:sectnums:\n:toclevels: 1\n\n== One\n\ntoc::[levels=2]\n\n=== Child"
        let source = DocumentSource(data: Data(text.utf8), format: .asciidoc)
        var html = ""
        let renderer = DocumentRenderer(paginate: { request in
            if case .html(let body, _) = request.source { html = body }
            return try RenderingFixtures.pdf(pages: [["Book", "1. One", "1.1. Child"]], size: request.pageSize)
        })
        var settings = try settings()
        settings.formatReadingDefaults.set(
            .outline(present: true, depth: .all), for: .sectionNumbers, format: .asciidoc)
        settings.formatReading.set(
            .outline(present: false, depth: .all), for: .sectionNumbers, format: .asciidoc,
            defaults: settings.formatReadingDefaults)
        settings.formatReadingDefaults.set(
            .outline(present: true, depth: .all), for: .tableOfContents, format: .asciidoc)
        let pages = try await renderer.prepare(source, settings: settings)
        let facts = try #require(pages.facts)
        #expect(facts.headings.map(\.text) == ["Book", "1. One", "1.1. Child"])
        #expect(facts.leadEntries?.map(\.text) == ["1. One"])
        #expect(DocumentOutline.contentsHeadings(in: html, navIndex: 1).map(\.text) == ["1. One", "1.1. Child"])
        let outline = await ReadingPDFExporter.outline(
            of: source, in: pages.logicalDocument, proof: .shown, includesSourceContents: true, facts: facts)
        #expect(
            ReadingBookmark.tree(from: outline.entries).first?.children.first?.children.first?.entry.title
                == "1.1. Child")
        settings.formatReading.setAllowsFileChanges(true, for: .asciidoc)
        settings.formatReading.set(
            .outline(present: true, depth: .levels(2)), for: .tableOfContents, format: .asciidoc,
            file: facts.contentsInstructions, defaults: settings.formatReadingDefaults)
        let changed = try await renderer.prepare(source, settings: settings)
        #expect(changed.facts?.leadEntries?.map(\.text) == ["One", "Child"])
        #expect(
            changed.facts?.headings.map(\.text) == ["Book", "One", "Child"] && html.contains(" own-heading-numbers"))
        settings.formatReading.revert(.sectionNumbers, for: .asciidoc)
        let plain = DocumentSource(data: Data("== One\n\n=== Child".utf8), format: .asciidoc)
        let inherited = try await renderer.prepare(plain, settings: settings)
        #expect(inherited.facts?.headings.map(\.text) == ["1. One", "1.1. Child"])
    }

    @Test("AsciiDoc に独立見出ししかなければ本文にも別ページにも先頭目次を作らない")
    func asciiDocEmptySectionList() async throws {
        let source = DocumentSource(data: Data("[discrete]\n== Aside".utf8), format: .asciidoc)
        var html = ""
        let renderer = DocumentRenderer(paginate: { request in
            if case .html(let body, _) = request.source { html = body }
            return try RenderingFixtures.pdf(pages: [["Aside"]], size: request.pageSize)
        })
        var settings = try settings()
        settings.formatReading.set(.outline(present: true, depth: .levels(2)), for: .tableOfContents, format: .asciidoc)
        for placement in [ContentsFinish.Placement.inline, .page] {
            settings.finish.contents.placement = placement
            let result = try await renderer.prepare(source, settings: settings)
            #expect(result.addedContentsPages == 0)
            #expect(result.facts?.leadEntries == nil)
            #expect(!html.contains("<nav class=\"toc\""))
        }
    }

    @Test("前文がない原稿でも目次を別ページに移せて原稿の題が残る")
    func asciiDocPreamblePage() async throws {
        let source = DocumentSource(
            data: Data("= Book\n:toc: preamble\n:toc-title: Map\n\n== One".utf8), format: .asciidoc)
        var front = ""
        let renderer = DocumentRenderer(paginate: { request in
            if case .html(let body, _) = request.source, body.contains("paper-toc-title") { front = body }
            return try RenderingFixtures.pdf(pages: [["Book", "One"]], size: request.pageSize)
        })
        var settings = try settings()
        let original = try await renderer.prepare(source, settings: settings)
        #expect(original.facts?.leadEntries == nil)
        settings.finish.contents.placement = .page
        let separate = try await renderer.prepare(source, settings: settings)
        #expect(separate.facts?.leadEntries?.map(\.text) == ["One"] && separate.addedContentsPages == 1)
        #expect(front.contains(">Map</h1>"))
    }

    @Test("rST の原稿・文書・既定の番号が本文・二つの目次・しおりに届く")
    func rstReadingLayers() async throws {
        let source = DocumentSource(
            data: Data(
                """
                .. sectnum::
                   :start: 4
                   :depth: 2

                .. contents:: Map

                One
                ===

                .. contents:: Local
                   :local:

                Child
                -----

                Two
                ===
                """.utf8), format: .rst)
        var html = ""
        let renderer = DocumentRenderer(paginate: { request in
            if case .html(let body, _) = request.source { html = body }
            return try RenderingFixtures.pdf(pages: [["4 One", "4.1 Child", "5 Two"]], size: request.pageSize)
        })
        var settings = try settings()
        settings.formatReadingDefaults.set(
            .outline(present: true, depth: .levels(1)), for: .sectionNumbers, format: .rst)
        settings.formatReading.set(
            .outline(present: false, depth: .all), for: .sectionNumbers, format: .rst,
            defaults: settings.formatReadingDefaults)
        settings.formatReadingDefaults.set(
            .outline(present: true, depth: .levels(1)), for: .tableOfContents, format: .rst)
        let pages = try await renderer.prepare(source, settings: settings)
        let facts = try #require(pages.facts)
        #expect(facts.headings.map(\.text) == ["4 One", "4.1 Child", "5 Two"])
        #expect(facts.leadEntries?.map(\.text) == ["4 One", "5 Two"])
        #expect(DocumentOutline.contentsHeadings(in: html, navIndex: 1).map(\.text) == ["4.1 Child"])
        let outline = await ReadingPDFExporter.outline(
            of: source, in: pages.logicalDocument, proof: .shown, includesSourceContents: true, facts: facts)
        #expect(ReadingBookmark.tree(from: outline.entries).first?.children.first?.entry.title == "4.1 Child")

        settings.formatReading.setAllowsFileChanges(true, for: .rst)
        let changed = try await renderer.prepare(source, settings: settings)
        #expect(
            changed.facts?.headings.map(\.text) == ["One", "Child", "Two"] && html.contains(" own-heading-numbers"))
        let plain = DocumentSource(data: Data("One\n===\n\nChild\n-----\n\nTwo\n===".utf8), format: .rst)
        settings.formatReading.revert(.sectionNumbers, for: .rst)
        let inherited = try await renderer.prepare(plain, settings: settings)
        #expect(inherited.facts?.headings.map(\.text) == ["1 One", "Child", "2 Two"])
        #expect(inherited.facts?.leadEntries?.map(\.text) == ["1 One", "2 Two"])
        settings.formatReadingDefaults.revert(.sectionNumbers, for: .rst)
        _ = try await renderer.prepare(plain, settings: settings)
        #expect(!html.contains(" own-heading-numbers"))
    }

    @Test("Wiki の先頭の目次は原稿・文書・既定の順で決まり、本文の目次はその場に残る")
    func wikiReadingLayers() async throws {
        let renderer = DocumentRenderer(paginate: { request in try RenderingFixtures.pdf(size: request.pageSize) })
        var settings = try settings()
        let text = "== One ==\n__TOC__\n=== Child ===\n== Two =="
        func facts(_ prefix: String) async throws -> DocumentFacts {
            let source = DocumentSource(data: Data((prefix + text).utf8), format: .mediawiki)
            let pages = try await renderer.prepare(source, settings: settings)
            return try #require(pages.facts)
        }
        settings.formatReadingDefaults.set(
            .outline(present: true, depth: .all), for: .tableOfContents, format: .mediawiki)
        #expect(try await facts("").leadEntries?.map(\.text) == ["One", "Child", "Two"])
        settings.formatReading.set(
            .outline(present: false, depth: .all), for: .tableOfContents, format: .mediawiki,
            defaults: settings.formatReadingDefaults)
        #expect(try await facts("").contentsKinds == [.text])
        #expect(try await facts("__FORCETOC__\n").leadEntries?.map(\.text) == ["One", "Child", "Two"])
        settings.formatReading.revert(.tableOfContents, for: .mediawiki)
        let off = try await facts("__NOTOC__\n")
        #expect(off.contentsKinds == [.text] && off.leadEntries == nil)
        settings.formatReading.setAllowsFileChanges(true, for: .mediawiki)
        settings.formatReading.set(
            .outline(present: true, depth: .levels(1)), for: .tableOfContents, format: .mediawiki,
            file: off.contentsInstructions, defaults: settings.formatReadingDefaults)
        #expect(try await facts("__NOTOC__\n").leadEntries?.map(\.text) == ["One", "Two"])
    }
}
