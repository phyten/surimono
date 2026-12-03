import Foundation
import PDFKit
import SurimonoCore
import SurimonoFormats
import SurimonoRendering
import Testing

@MainActor
struct BlockBreakOverrideTests {
    private func settings() throws -> RenderSettings {
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "standard" })
        return RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None"))
    }

    @Test(
        "表ごとの見出しの指定は改ページと独立し、継承に戻すと文書の設定に従う", .timeLimit(.minutes(1)),
        arguments: [DocumentFormat.markdown, .org])
    func tableHeaderOverrides(format: DocumentFormat) async throws {
        func table(_ name: String) -> String {
            let separator = format == .org ? "|---+---|" : "|---|---|"
            let rows = (1...65).map { "| \(name)\($0)X | 晴れ |" }
            return (["| \(name)Header | 観測結果 |", separator] + rows).joined(separator: "\n")
        }
        let source = DocumentSource(data: Data((table("Bay") + "\n\n" + table("Dune")).utf8), format: format)
        let renderer = DocumentRenderer()
        var settings = try settings()
        settings.finish.breaks.repeatsTableHeaders = false
        let initial = try await renderer.prepare(source, settings: settings)
        let id = try #require(initial.diagrams.first { $0.canSetTableHeader }?.blockID)
        settings.blockBreakOverrides[id] = .split
        for override: Bool? in [true, nil] {
            settings.tableHeaderOverrides[id] = override
            let result = try await renderer.prepare(source, settings: settings)
            #expect(
                result.diagrams.contains {
                    $0.blockID == id && $0.blockRule == .split && $0.canSetTableHeader && !$0.inheritedTableHeader
                        && $0.tableHeaderOverride == override
                })
            let pdf = result.logicalDocument
            let pages = (0..<pdf.pageCount).compactMap { pdf.page(at: $0)?.string?.filter { !$0.isWhitespace } }
            for name in ["Bay", "Dune"] {
                let tablePages = pages.filter { $0.range(of: name + "[0-9]+X", options: .regularExpression) != nil }
                try #require(tablePages.count >= 2)
                let headers = tablePages.filter { $0.contains(name + "Header") }.count
                #expect(headers == (override == true && name == "Bay" ? tablePages.count : 1))
            }
        }
    }

    @Test("選んだ表のみをまとめ、継承に戻すと分割し、本文の追記で別の表へ移らない")
    func appliesOnlyToMatchingTable() async throws {
        let url = try #require(
            Bundle.module.url(forResource: "field-table", withExtension: "qmd", subdirectory: "Fixtures"))
        let data = try Data(contentsOf: url)
        let source = DocumentSource(data: data, format: .quarto)
        let renderer = DocumentRenderer()
        var settings = try settings()
        let original = try await renderer.prepare(source, settings: settings)
        let id = try #require(original.diagrams.compactMap(\.blockID).first)
        #expect(original.logicalDocument.page(at: 0)?.string?.contains("T01X") == true)
        settings.blockBreakOverrides[id] = .keep
        let kept = try await renderer.prepare(source, settings: settings)
        #expect(kept.logicalDocument.page(at: 0)?.string?.contains("T01X") == false)
        #expect(kept.logicalDocument.page(at: 1)?.string?.contains("T24X") == true)
        let updated = DocumentSource(data: Data("An added paragraph.\n\n".utf8) + data, format: .quarto)
        #expect(
            try await renderer.prepare(updated, settings: settings).diagrams.contains {
                $0.blockID == id && $0.blockRule == .keep
            })
        settings.finish.breaks.keepsTablesWhole = true
        settings.blockBreakOverrides[id] = .split
        #expect(
            try await renderer.prepare(source, settings: settings).logicalDocument.page(at: 0)?.string?.contains("T01X")
                == true)
        settings.blockBreakOverrides[id] = nil
        #expect(
            try await renderer.prepare(source, settings: settings).logicalDocument.page(at: 0)?.string?.contains("T01X")
                == false)
        #expect(try Data(contentsOf: url) == data)
    }

    @Test("同じ節で重複したコードは操作できず、合本内で同じ本文を持つ別の文書に指定が移らない")
    func ambiguityAndBinder() async throws {
        let code = "```swift\nfirst()\nsecond()\n```"
        let source = DocumentSource(data: Data((code + "\n\n" + code).utf8), format: .markdown)
        let renderer = DocumentRenderer()
        var settings = try settings()
        #expect(try await renderer.prepare(source, settings: settings).diagrams.allSatisfy { $0.blockID == nil })
        let short = DocumentSource(data: Data("```swift\nlet coast = 24\n```".utf8), format: .markdown)
        #expect(try await renderer.prepare(short, settings: settings).diagrams.allSatisfy { $0.kind != .code })
        let members = ["One", "Two"].map {
            DocumentSource(
                data: Data(code.utf8), fileURL: URL(fileURLWithPath: "/fixtures/" + $0 + ".md"), format: .markdown)
        }
        let bound = try await renderer.prepare(.binder(members), settings: settings)
        let ids = Set(bound.diagrams.compactMap(\.blockID))
        try #require(ids.count == 2)
        let first = try #require(bound.diagrams.first?.blockID)
        settings.blockBreakOverrides[first] = .keep
        let reordered = try await renderer.prepare(.binder(Array(members.reversed())), settings: settings)
        #expect(reordered.diagrams.filter { $0.blockRule == .keep }.map(\.blockID) == [first])
        let cloned = try await renderer.prepare(.binder([members[0], members[0]]), settings: settings)
        #expect(cloned.diagrams.allSatisfy { $0.blockID == nil })
        #expect(cloned.blockMatches.ambiguous == [first])
        let saved = DocumentSettings()
        let old = try JSONDecoder().decode(DocumentSettings.self, from: JSONEncoder().encode(saved))
        #expect(old.blockBreakOverrides.isEmpty)
    }

    @Test("Orgの状態と優先度を変更しても合本の同じ表で改ページを保ち、宣言外の語は見出し本文として扱う")
    func orgTaskMarksRetainBoundBlock() async throws {
        let url = URL(fileURLWithPath: "/fixtures/coast.org")
        func source(_ title: String, declaration: String = "") -> DocumentSource {
            let text = "\(declaration)* \(title) Beacon\n| North | South |\n|-------+-------|\n| 12 | 14 |\n| 16 | 18 |"
            return .binder([DocumentSource(data: Data(text.utf8), fileURL: url, format: .org)])
        }
        let renderer = DocumentRenderer()
        var options = try settings()
        let first = try await renderer.prepare(source("REVIEW [#A]"), settings: options)
        let id = try #require(first.diagrams.compactMap(\.blockID).first)
        options.blockBreakOverrides[id] = .keep
        options.orgReading.defaults.todo = false
        let completed = try await renderer.prepare(source("DONE [#C]"), settings: options)
        #expect(completed.diagrams.contains { $0.blockID == id && $0.blockRule == .keep })
        let declared = try await renderer.prepare(
            source("REVIEW", declaration: "#+TODO: OPEN | CLOSED\n"), settings: options)
        let different = try #require(declared.diagrams.compactMap(\.blockID).first)
        #expect(different != id)
        #expect(declared.diagrams.allSatisfy { $0.blockRule == nil })
        #expect(declared.viewDocument.page(at: 0)?.string?.contains("REVIEW") == true)
    }

    @Test("Org の節番号と前の節を増減しても同じ表を特定し、一時非表示と重複を区別する")
    func stableOrgSection() async throws {
        let body =
            "* Coast\n** TODO [#A] Dunes [1/3] :survey:\n| Station | Reading |\n|---------+---------|\n| *Dune* [1/4] | C_{2} |\n| Bay | 8 |"
        let text = "#+TITLE: Field notes\n" + body
        let source = DocumentSource(data: Data(text.utf8), format: .org)
        let renderer = DocumentRenderer()
        var options = try settings()
        options.orgReading.defaults.sectionNumbers = .all
        let original = try await renderer.prepare(source, settings: options)
        let id = try #require(original.diagrams.compactMap(\.blockID).first)
        options.blockBreakOverrides[id] = .keep
        let prefixed = DocumentSource(
            data: Data(("#+TITLE: Field notes\n* Prelude\nNotes.\n\n" + body).utf8), format: .org)
        for numbered in [true, false] {
            options.orgReading.defaults.sectionNumbers = numbered ? .all : .off
            options.orgReading.defaults.title = numbered
            options.orgReading.defaults.emphasis = numbered
            options.orgReading.defaults.scripts = numbered ? .all : .off
            options.orgReading.defaults.statistics = numbered
            options.orgReading.defaults.tags = numbered ? .all : .off
            options.orgReading.defaults.todo = numbered
            options.orgReading.defaults.priority = numbered
            options.orgReading.defaults.headlineLevels = numbered ? 6 : 1
            let result = try await renderer.prepare(prefixed, settings: options)
            #expect(result.diagrams.contains { $0.blockID == id && $0.blockRule == .keep })
            #expect(result.blockMatches.ambiguous.isEmpty && result.blockMatches.missing.isEmpty)
        }
        options.orgReading.defaults.tables = false
        let hidden = try await renderer.prepare(source, settings: options)
        #expect(hidden.diagrams.allSatisfy { $0.blockID != id })
        #expect(hidden.blockMatches.ambiguous.isEmpty && hidden.blockMatches.missing.isEmpty)
        options.orgReading.defaults.tables = true
        let visible = try await renderer.prepare(source, settings: options)
        #expect(visible.diagrams.contains { $0.blockID == id && $0.blockRule == .keep })
    }

    @Test(
        "Org のドロワーや脚注の表は非表示の間に原稿に追記しても、消失した指定として破棄しない",
        arguments: [false, true])
    func hiddenOrgContents(footnote: Bool) async throws {
        let table = "| Bay | 4 |\n| Hill | 8 |"
        let contents =
            footnote
            ? "* Coast\nA note [fn:record].\n\n[fn:record] Reading\n" + table
            : "* Coast\n:RESULTS:\n" + table + "\n:END:"
        let source = DocumentSource(data: Data(contents.utf8), format: .org)
        let renderer = DocumentRenderer()
        var options = try settings()
        options.orgReading.defaults.drawers = .all
        let initial = try await renderer.prepare(source, settings: options)
        let id = try #require(initial.diagrams.compactMap(\.blockID).first)
        options.blockBreakOverrides[id] = .keep
        if footnote {
            options.orgReading.defaults.footnotes = false
        } else {
            options.orgReading.defaults.drawers = .off
        }
        let changed = DocumentSource(data: Data((contents + "\n\nAn unrelated note.").utf8), format: .org)
        let hidden = try await renderer.prepare(changed, settings: options)
        #expect(hidden.diagrams.allSatisfy { $0.blockID != id })
        #expect(hidden.blockMatches.ambiguous.isEmpty && hidden.blockMatches.missing.isEmpty)
        options.orgReading.defaults.drawers = .all
        options.orgReading.defaults.footnotes = true
        let shown = try await renderer.prepare(changed, settings: options)
        #expect(shown.diagrams.contains { $0.blockID == id && $0.blockRule == .keep })
    }

    @Test(
        "節番号を表示して前の節を挿入しても原稿の数字から生成番号を区別し、コードの指定を保つ",
        arguments: [DocumentFormat.markdown, .quarto, .rMarkdown, .asciidoc, .rst])
    func numberedManuscriptHeadings(format: DocumentFormat) async throws {
        let title: String
        let prelude: String
        let section: String
        switch format {
        case .asciidoc:
            title = "= Field\n\n"
            prelude = "== Prelude\n\nNotes.\n\n"
            section = "== 2 Coast\n\n[source,swift]\n----\ncoast()\ninland()\n----"
        case .rst:
            title = "Field\n=====\n\n"
            prelude = "Prelude\n-------\n\nNotes.\n\n"
            section = "2 Coast\n-------\n\n.. code-block:: swift\n\n   coast()\n   inland()"
        default:
            title = "# Field\n\n"
            prelude = "## Prelude\n\nNotes.\n\n"
            section = "## 2 Coast\n\n```swift\ncoast()\ninland()\n```"
        }
        var options = try settings()
        let renderer = DocumentRenderer()
        let original = DocumentSource(data: Data((title + section).utf8), format: format)
        let initial = try await renderer.prepare(original, settings: options)
        let id = try #require(initial.diagrams.compactMap(\.blockID).first)
        options.blockBreakOverrides[id] = .keep
        for numbered in [true, false] {
            options.formatReadingDefaults.set(
                format == .rMarkdown ? .toggle(numbered) : .outline(present: numbered, depth: .all),
                for: .sectionNumbers, format: format)
            let moved = DocumentSource(data: Data((title + prelude + section).utf8), format: format)
            let result = try await renderer.prepare(moved, settings: options)
            if format == .quarto || format == .rMarkdown {
                let text = try #require(result.logicalDocument.string)
                #expect(text.contains("1.2 2 Coast") == numbered)
            }
            #expect(result.diagrams.contains { $0.blockID == id && $0.blockRule == .keep })
            #expect(result.blockMatches.ambiguous.isEmpty && result.blockMatches.missing.isEmpty)
        }
        let renamed = DocumentSource(
            data: Data((title + section.replacingOccurrences(of: "2 Coast", with: "3 Coast")).utf8), format: format)
        #expect(try await renderer.prepare(renamed, settings: options).diagrams.allSatisfy { $0.blockID != id })
    }

    @Test("長いコード行を切る表示と番号を使っても全文を識別し、別のブロックへの指定は作らない")
    func clippedCodeKeepsIdentity() async throws {
        let source = DocumentSource(
            data: Data(("```swift\n" + String(repeating: "coastal", count: 80) + "\ninland()\n```").utf8),
            format: .markdown)
        let renderer = DocumentRenderer()
        var options = try settings()
        let original = try await renderer.prepare(source, settings: options)
        let id = try #require(original.diagrams.compactMap(\.blockID).first)
        options.blockBreakOverrides[id] = .keep
        options.code.block.longLines = .cut
        options.code.block.lineNumbers = .all
        let clipped = try await renderer.prepare(source, settings: options)
        #expect(clipped.diagrams.contains { $0.blockID == id && $0.blockRule == .keep })
        #expect(clipped.blockMatches.ambiguous.isEmpty && clipped.blockMatches.missing.isEmpty)
    }

    @Test("LaTeX では longtable と非浮動 listing だけに個別指定でき、通常表と浮動体を保持する")
    func eligibleLaTeXBlocks() async throws {
        let article = try #require(PrintThemeLibrary.load().first { $0.id == "latex-article" })
        let tex = #"""
            \documentclass{article}
            \usepackage{longtable,listings}
            \begin{document}
            \begin{longtable}{l}Station\\\endhead
            Coastal station\\Inland station\\\end{longtable}
            \begin{lstlisting}
            coastal()
            inland()
            \end{lstlisting}
            \begin{lstlisting}[float,caption={Protected}]
            north()
            south()
            \end{lstlisting}
            \begin{table}\begin{tabular}{l}FloatOne\\FloatTwo\\\end{tabular}\end{table}
            \begin{tabular}{l}FixedOne\\FixedTwo\\\end{tabular}
            \end{document}
            """#
        let source = DocumentSource(data: Data(tex.utf8), format: .latex)
        var options = RenderSettings(layout: .a4Single, theme: article, preset: .init(id: "none", name: "None"))
        let renderer = DocumentRenderer()
        let original = try await renderer.prepare(source, settings: options)
        let eligible = original.diagrams.filter { $0.blockID != nil }
        #expect(eligible.map(\.kind).filter { $0 == .table }.count == 1)
        #expect(eligible.map(\.kind).filter { $0 == .code }.count == 1)
        for block in eligible { options.blockBreakOverrides[try #require(block.blockID)] = .split }
        let changed = try await renderer.prepare(source, settings: options)
        #expect(changed.diagrams.filter { $0.blockRule == .split }.count == 2)
        let pages = (0..<changed.logicalDocument.pageCount).map { changed.logicalDocument.page(at: $0)?.string ?? "" }
        for pair in [("FloatOne", "FloatTwo"), ("FixedOne", "FixedTwo"), ("north()", "south()")] {
            #expect(pages.contains { $0.contains(pair.0) && $0.contains(pair.1) })
        }
    }
}
