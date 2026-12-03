import PDFKit
import SurimonoCore
import Testing

@testable import Surimono
@testable import SurimonoRendering

@MainActor
struct FormatBlockBreakTests {
    @Test("表とコードの形式設定は、対応する組版がある形式にだけ表示・保存する")
    func supportedFormats() {
        let both: Set<DocumentFormat> = [
            .markdown, .quarto, .rMarkdown, .org, .rst, .asciidoc, .djot, .textile, .mediawiki, .notebook, .docx,
            .latex,
        ]
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let prefs = AppPreferences(defaults: suite.defaults)
        for format in DocumentFormat.allCases {
            let rows = SettingsCatalogue.rows.filter { $0.section == .documents && $0.format == format }
            for (option, applies): (FormatDefaultOption, Bool) in [
                (.keepTables, both.contains(format) || format == .csv), (.keepCodeBlocks, both.contains(format)),
                (.repeatTableHeaders, both.contains(format) || format == .csv),
            ] {
                #expect(rows.contains { $0.label == option.label.key } == applies, "\(format) \(option)")
                prefs.setFormatDefault(option, for: format, to: "true")
                #expect(prefs.formatDefault(option, for: format) == (applies ? "true" : nil))
            }
        }
    }

    @Test("利用者の形式プリセットは表とコードの明示値を個別に往復し、未指定の旧プリセットは全体から継承する")
    func presetRoundTrip() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.keepsTablesWhole = false
        prefs.keepsCodeBlocksWhole = true
        prefs.setFormatDefault(.keepTables, for: .markdown, to: "true")
        prefs.setFormatDefault(.keepCodeBlocks, for: .markdown, to: "false")
        let saved = try #require(prefs.saveFormatPreset(named: "調査票", for: .markdown))
        let loaded = AppPreferences(defaults: suite.defaults)
        let imported = try FormatPreset.read(FormatPreset.archive(saved), for: .markdown)
        #expect(imported.values.opening == ["keepTables": "true", "keepCodeBlocks": "false"])
        loaded.applyFormatPreset(.standard(for: .markdown))
        let inherited = loaded.openingDefaults(for: .markdown).applying(to: loaded.printFinish).breaks
        #expect(!inherited.keepsTablesWhole && inherited.keepsCodeBlocksWhole)
        loaded.applyFormatPreset(saved)
        let chosen = loaded.openingDefaults(for: .markdown).applying(to: loaded.printFinish).breaks
        #expect(chosen.keepsTablesWhole && !chosen.keepsCodeBlocksWhole)
        let csv = try #require(FormatPreset.builtIns(for: .csv).first { $0.values.opening["keepTables"] == "true" })
        #expect(try FormatPreset.read(FormatPreset.archive(csv), for: .csv).values.opening["keepCodeBlocks"] == nil)
    }

    @Test("合本のLaTeX見出しは全体仕上げの選択を表示し、同じ指定で本文を印刷して局所値だけを保存する")
    func boundHeadingsFollowFinish() async throws {
        let suite = TestDefaultsSuite()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            suite.remove()
            try? FileManager.default.removeItem(at: root)
        }
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.layoutID = PrintLayout.a4Single.id
        let url = root.appendingPathComponent("coast.tex")
        let bytes = Data(#"\documentclass{article}\begin{document}\section{Coast}Tide Journal.\end{document}"#.utf8)
        let binder = BinderModel(orderedURLs: [url], read: { _, _ in bytes })
        let model = DocumentViewModel(
            data: Data(), fileURL: nil, format: .pdf, preferences: prefs, library: UserLibrary(root: root),
            binder: binder)
        defer { model.stop() }
        let source = try await binder.source()
        var observed: [Bool] = []
        let renderer = DocumentRenderer(paginateWithResult: { request in
            observed.append(request.keepsHeadingsWithText)
            return try await WebPaginator().paginate(request)
        })
        for keep in [true, false, true] {
            var finish = prefs.printFinish
            finish.breaks.keepsHeadingsWithText = keep
            prefs.setFinishDefaults(options: prefs.printOptions, finish: finish)
            #expect(model.fallbackMemberValue(.keepHeadings, for: .latex) == String(keep))
            observed = []
            let printed = try await renderer.render(source, settings: #require(model.renderSettings(in: .print)))
            #expect(observed.contains(keep))
            #expect(printed.sheetDocument.string?.contains("Tide Journal") == true)
            #expect(model.rememberedSettings.localOpening.isEmpty)
        }
    }

    private func fixture(table: Bool) throws -> Data {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let folder = root.appendingPathComponent("Packages/SurimonoKit/Tests/SurimonoRenderingTests/Fixtures")
        return try Data(contentsOf: folder.appendingPathComponent(table ? "field-table.qmd" : "field-code.md"))
    }

    private func checkPages(_ pdf: PDFDocument, table: Bool, kept: Bool, offset: Int = 0) throws {
        let first = try #require(pdf.page(at: offset)?.string).filter { !$0.isWhitespace }
        let second = try #require(pdf.page(at: offset + 1)?.string).filter { !$0.isWhitespace }
        let count = table ? 24 : 32
        let markers = (1...count).map { String(format: table ? "T%02dX" : "C%02dX", $0) }
        #expect(first.contains("観測手帳"))
        #expect(first.contains(markers[0]) == !kept)
        #expect(second.contains(markers[count - 1]))
        for token in markers {
            #expect((first + second).ranges(of: token).count == 1, "\(token)")
        }
    }

    @Test(
        "同じ原稿の読む紙面・読むPDF・印刷用PDFで形式プリセットを反映し、文書の仕上げで改ページを戻せる",
        .timeLimit(.minutes(1)), arguments: [true, false])
    func documentAndExport(table: Bool) async throws {
        let suite = TestDefaultsSuite()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            suite.remove()
            try? FileManager.default.removeItem(at: directory)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.layoutID = PrintLayout.a4Single.id
        prefs.themeID = "standard"
        let library = UserLibrary(root: directory.appendingPathComponent("Library"))
        let store = DocumentSettingsStore(directory: directory.appendingPathComponent("Settings"))
        let bytes = try fixture(table: table)
        let format: DocumentFormat = table ? .quarto : .markdown
        let url = directory.appendingPathComponent(table ? "log.qmd" : "log.md")
        try bytes.write(to: url)
        let shortcut = HeadlessExport(preferences: prefs, library: library)
        for keep in [false, true] {
            prefs.setFormatDefault(.keepTables, for: format, to: String(table ? keep : !keep))
            prefs.setFormatDefault(.keepCodeBlocks, for: format, to: String(table ? !keep : keep))
            let preset = try #require(prefs.saveFormatPreset(named: "原稿 \(keep)", for: format))
            prefs.applyFormatPreset(.standard(for: format))
            prefs.applyFormatPreset(preset)
            let copy = try await shortcut.export(bytes, fileURL: url, format: format, name: "log")
            let pdf = try #require(PDFDocument(data: copy.data))
            try #require(pdf.pageCount == 2)
            try checkPages(pdf, table: table, kept: keep)
        }

        let model = DocumentViewModel(
            data: bytes, fileURL: url, format: format, preferences: prefs, library: library, settingsStore: store)
        defer { model.stop() }
        model.start()
        for keep in [true, false] {
            if !keep {
                if table {
                    model.printFinish.breaks.keepsTablesWhole = false
                } else {
                    model.printFinish.breaks.keepsCodeBlocksWhole = false
                }
                model.render()
            }
            for _ in 0..<1000 where !model.isUpToDate && model.error == nil {
                try await Task.sleep(for: .milliseconds(20))
            }
            try #require(model.isUpToDate, "\(model.error ?? "render")")
            let paper = try #require(model.result?.viewDocument)
            try #require(paper.pageCount == 2)
            try checkPages(paper, table: table, kept: keep)
            let started = await model.beginReadingPDFExport()
            try #require(started)
            let destination = directory.appendingPathComponent("reading.pdf")
            model.completePDFExport(to: destination)
            try checkPages(try #require(PDFDocument(url: destination)), table: table, kept: keep)
        }
        model.mode = .print
        model.render()
        for _ in 0..<1000 where !model.canOutput && model.error == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(model.beginPDFExport())
        let sheets = directory.appendingPathComponent("sheets.pdf")
        model.completePDFExport(to: sheets)
        try checkPages(try #require(PDFDocument(url: sheets)), table: table, kept: false)
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        let record = try #require(store.record(for: ContentHash.of(bytes).hex))
        let restored = DocumentViewModel(
            data: bytes, fileURL: url, format: format, preferences: prefs, library: library, settingsStore: store)
        defer { restored.stop() }
        restored.restoreClosedDocument(record)
        let rules = try #require(restored.renderSettings(in: .print)).finish.breaks
        #expect(!rules.keepsTablesWhole && !rules.keepsCodeBlocksWhole)
        #expect(try Data(contentsOf: url) == bytes)
    }

    @Test(
        "LaTeX の原稿用紙では longtable と浮動指定のない listing がそれぞれ形式の選択に従う",
        .timeLimit(.minutes(1)), arguments: [true, false])
    func latexManuscript(table: Bool) async throws {
        let suite = TestDefaultsSuite()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            suite.remove()
            try? FileManager.default.removeItem(at: directory)
        }
        let prefs = AppPreferences(defaults: suite.defaults)
        let intro = (1...30).map { #"\noindent Observation \#($0).\par"# }.joined(separator: "\n")
        let rows = (1...28).map { "Station\($0)X" + (table ? #" \\"# : "") }.joined(separator: "\n")
        let block =
            table
            ? #"\begin{longtable}{l}"# + "\n" + rows + "\n" + #"\end{longtable}"#
            : #"\begin{lstlisting}"# + "\n" + rows + "\n" + #"\end{lstlisting}"#
        let bytes = Data(
            ("\\documentclass[a4paper]{article}\n\\usepackage{longtable,listings}\n"
                + "\\begin{document}\n" + intro + "\n" + block + "\n\\end{document}").utf8)
        let source = DocumentSource(data: bytes, format: .latex)
        let renderer = DocumentRenderer()
        for keep in [false, true] {
            prefs.setFormatDefault(.keepTables, for: .latex, to: String(table ? keep : !keep))
            prefs.setFormatDefault(.keepCodeBlocks, for: .latex, to: String(table ? !keep : keep))
            let model = DocumentViewModel(
                data: bytes, fileURL: nil, format: .latex, preferences: prefs,
                library: UserLibrary(root: directory))
            defer { model.stop() }
            let settings = try #require(model.renderSettings(in: .view))
            let original = settings.forReadingLaTeX(
                renderer.latexClassInfo(for: source, composition: settings.latexComposition))
            let pdf = try await renderer.prepare(source, settings: original).viewDocument
            try #require(pdf.pageCount == 2)
            let first = try #require(pdf.page(at: 0)?.string)
            let second = try #require(pdf.page(at: 1)?.string)
            #expect(first.contains("Observation"))
            #expect(first.contains("Station1X") == !keep)
            #expect(second.contains("Station28X"))
            for n in 1...28 { #expect((first + second).ranges(of: "Station\(n)X").count == 1) }
        }
    }

    @Test("旧文書で保存した仕上げを形式プリセットより優先し、未保存の文書は新しい既定を使う")
    func legacyFinish() throws {
        let suite = TestDefaultsSuite()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            suite.remove()
            try? FileManager.default.removeItem(at: directory)
        }
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.setFormatDefault(.keepTables, for: .markdown, to: "false")
        prefs.setFormatDefault(.keepCodeBlocks, for: .markdown, to: "true")
        let model = DocumentViewModel(
            data: Data(), fileURL: nil, format: .markdown, preferences: prefs, library: UserLibrary(root: directory))
        defer { model.stop() }
        #expect(!model.printFinish.breaks.keepsTablesWhole && model.printFinish.breaks.keepsCodeBlocksWhole)
        let json = Data(#"{"printFinish":{"breaks":{"keepsTablesWhole":true}}}"#.utf8)
        let record = try JSONDecoder().decode(DocumentSettings.self, from: json)
        model.restoreClosedDocument(record)
        #expect(model.printFinish.breaks.keepsTablesWhole && !model.printFinish.breaks.keepsCodeBlocksWhole)
    }

    @Test("保存前に形式を読み直すと、別の仕上げを編集していても未変更のコード改ページは新しい形式から継承する")
    func reinterpretedDocument() throws {
        let suite = TestDefaultsSuite()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            suite.remove()
            try? FileManager.default.removeItem(at: directory)
        }
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.setFormatDefault(.keepCodeBlocks, for: .markdown, to: "true")
        prefs.setFormatDefault(.keepCodeBlocks, for: .quarto, to: "false")
        let bytes = Data("# Field log".utf8)
        let model = DocumentViewModel(
            data: bytes, fileURL: nil, format: .markdown, preferences: prefs, library: UserLibrary(root: directory))
        defer { model.stop() }
        #expect(model.printFinish.breaks.keepsCodeBlocksWhole)
        model.printFinish.breaks.keepsTablesWhole = true
        model.replaceContent(bytes, format: .quarto)
        #expect(!model.printFinish.breaks.keepsCodeBlocksWhole && model.printFinish.breaks.keepsTablesWhole)
    }

    @Test(
        "開いている合本で表・コードの全体設定を変えると、継承している章だけを組み直す",
        .timeLimit(.minutes(1)), arguments: [true, false])
    func liveBinderDefaults(table: Bool) async throws {
        let suite = TestDefaultsSuite()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            suite.remove()
            try? FileManager.default.removeItem(at: directory)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.layoutID = PrintLayout.a4Single.id
        prefs.themeID = "standard"
        prefs.keepsTablesWhole = true
        prefs.keepsCodeBlocksWhole = true
        let urls = ["inherited.qmd", "pinned.md", "appendix.txt"].map { directory.appendingPathComponent($0) }
        let manuscript = try fixture(table: table)
        try manuscript.write(to: urls[0])
        try manuscript.write(to: urls[1])
        try Data("Appendix".utf8).write(to: urls[2])
        let store = DocumentSettingsStore(directory: directory.appendingPathComponent("Settings"))
        func open() -> DocumentViewModel {
            DocumentViewModel(
                data: Data(), fileURL: nil, format: .pdf, preferences: prefs,
                library: UserLibrary(root: directory.appendingPathComponent("Library")), settingsStore: store,
                binder: BinderModel(orderedURLs: urls))
        }
        let model = open()
        defer { model.stop() }
        if table {
            prefs.setFormatDefault(.keepTables, for: .markdown, to: "true")
        } else {
            model.setLocalOpening(.keepCodeBlocks, for: .markdown, to: "true")
        }
        func checkBinder(_ model: DocumentViewModel, inherited: Bool) async throws {
            model.renderForChangedSettings()
            for _ in 0..<1000 where !model.isUpToDate && model.error == nil {
                try await Task.sleep(for: .milliseconds(20))
            }
            try #require(model.isUpToDate, "\(model.error ?? "render")")
            let pdf = try #require(model.result?.viewDocument)
            try #require(pdf.pageCount == 5)
            try checkPages(pdf, table: table, kept: inherited)
            try checkPages(pdf, table: table, kept: true, offset: 2)
            #expect(pdf.page(at: 4)?.string?.contains("Appendix") == true)
        }
        try await checkBinder(model, inherited: true)
        model.zoom = 1.25
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        let key = try #require(model.contentHash).hex
        let saved = try #require(store.record(for: key))
        #expect(saved.printFinish == nil)
        #expect(saved.localOpening == (table ? [:] : ["markdown": ["keepCodeBlocks": "true"]]))
        let rendered = model.renderer.binderChildRenderCount
        if table {
            prefs.keepsTablesWhole = false
        } else {
            prefs.keepsCodeBlocksWhole = false
        }
        try await checkBinder(model, inherited: false)
        #expect(model.renderer.binderChildRenderCount == rendered + 1)
        let reopened = open()
        defer { reopened.stop() }
        try await checkBinder(reopened, inherited: false)
        #expect(reopened.zoom == 1.25)
    }

    @Test(
        "合本のNotebook内の表とMarkdownのコードは全体・形式・合本個別の順に従い、復元後も該当する章だけ改ページが変わる",
        .timeLimit(.minutes(1)))
    func boundPages() async throws {
        let suite = TestDefaultsSuite()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            suite.remove()
            try? FileManager.default.removeItem(at: directory)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.layoutID = PrintLayout.a4Single.id
        prefs.themeID = "standard"
        prefs.keepsTablesWhole = true
        prefs.keepsCodeBlocksWhole = true
        prefs.setFormatDefault(.keepCodeBlocks, for: .markdown, to: "false")
        let urls = ["observations.ipynb", "steps.md"].map { directory.appendingPathComponent($0) }
        let table = String(decoding: try fixture(table: true), as: UTF8.self)
        let notebook = try JSONSerialization.data(withJSONObject: [
            "nbformat": 4, "nbformat_minor": 5, "metadata": [:],
            "cells": [["cell_type": "markdown", "source": table, "metadata": [:]]],
        ])
        try notebook.write(to: urls[0])
        try fixture(table: false).write(to: urls[1])
        func open() -> DocumentViewModel {
            DocumentViewModel(
                data: Data(), fileURL: nil, format: .pdf, preferences: prefs,
                library: UserLibrary(root: directory.appendingPathComponent("Library")),
                settingsStore: DocumentSettingsStore(directory: directory.appendingPathComponent("Settings")),
                binder: BinderModel(orderedURLs: urls))
        }
        let model = open()
        defer { model.stop() }
        let source = try await #require(model.binder).source()
        let renderer = DocumentRenderer()
        let baseline = try await renderer.prepare(source, settings: #require(model.renderSettings(in: .view)))
        try #require(baseline.viewDocument.pageCount == 4)
        try checkPages(baseline.viewDocument, table: true, kept: true)
        try checkPages(baseline.viewDocument, table: false, kept: false, offset: 2)

        // A preset supplies the per-format baseline. A later document choice and an identified block each override it.
        var values = FormatPreset.Values()
        values.opening[FormatDefaultOption.keepCodeBlocks.rawValue] = "true"
        let preset = try #require(prefs.saveFormatPreset(named: "Keep code", for: .markdown, values: values))
        model.applyReadingPreset(preset)
        #expect(model.fallbackMemberValue(.keepTables, for: .notebook) == "true")
        #expect(model.fallbackMemberValue(.keepCodeBlocks, for: .markdown) == "true")
        let id = try #require(baseline.diagrams.first { $0.kind == .code && $0.blockID != nil }?.blockID)
        model.blockBreakOverrides[id] = .split
        let scoped = try await renderer.render(source, settings: #require(model.renderSettings(in: .print)))
        try checkPages(scoped.sheetDocument, table: true, kept: true)
        try checkPages(scoped.sheetDocument, table: false, kept: false, offset: 2)
        model.blockBreakOverrides = [:]
        model.setLocalOpening(.keepCodeBlocks, for: .markdown, to: "false")
        let local = try await renderer.prepare(source, settings: #require(model.renderSettings(in: .view)))
        try checkPages(local.viewDocument, table: false, kept: false, offset: 2)
        model.setLocalOpening(.keepCodeBlocks, for: .markdown, to: nil)
        model.setLocalOpening(.keepTables, for: .notebook, to: "false")
        let reopened = open()
        defer { reopened.stop() }
        reopened.restoreClosedDocument(
            try JSONDecoder().decode(
                DocumentSettings.self, from: JSONEncoder().encode(model.rememberedSettings)))
        let result = try await renderer.render(source, settings: #require(reopened.renderSettings(in: .print)))
        for pdf in [result.logicalDocument, result.sheetDocument] {
            try #require(pdf.pageCount == 4)
            try checkPages(pdf, table: true, kept: false)
            try checkPages(pdf, table: false, kept: true, offset: 2)
        }
        #expect(prefs.formatDefault(.keepTables, for: .notebook) == nil)
        #expect(prefs.formatDefault(.keepCodeBlocks, for: .markdown) == "false")
    }
}
