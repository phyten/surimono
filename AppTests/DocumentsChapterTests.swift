import PDFKit
import SurimonoCore
import SurimonoRendering
import SwiftUI
import Testing

@testable import Surimono

@MainActor
struct DocumentsChapterTests {
    @Test("文書の章ですべての対応形式を一つずつ選べる")
    func formats() {
        #expect(SettingsGroup.opening.sections == [.clipboard, .documents])
        #expect(Set(DocumentsChapter.formats) == Set(DocumentFormat.allCases))
        #expect(DocumentsChapter.formats.count == DocumentFormat.allCases.count)
        #expect(
            DocumentsChapter.rows(for: .markdown).map(\.id) == [.sectionNumbers, .tableOfContents, .preserveBreaks])
        for format in [DocumentFormat.quarto, .rMarkdown, .rst, .asciidoc] {
            #expect(DocumentsChapter.rows(for: format).map(\.id) == [.sectionNumbers, .tableOfContents])
        }
        #expect(DocumentsChapter.rows(for: .mediawiki).map(\.id) == [.tableOfContents])
        #expect(CodeNumberRow.allCases.map(\.label.key) == ["Line Numbers", "Code Block Line Numbers"])
    }

    @Test("新しい文書の既定は形式名と拡張子で検索でき、固定紙面に本文の文字サイズを出さない")
    func controlsByFormat() {
        for format in DocumentFormat.allCases {
            let rows = SettingsCatalogue.rows.filter { $0.section == .documents && $0.format == format }
            #expect(rows.contains { $0.label == "Print Layout" }, "\(format)")
            #expect(rows.contains { $0.label == "Page Turn" }, "\(format)")
            let textFormats: Set<DocumentFormat> = [
                .markdown, .quarto, .rMarkdown, .rst, .asciidoc, .mediawiki, .org, .djot, .textile, .latex, .docx,
                .notebook, .csv, .plainText,
            ]
            let textSize = rows.contains { $0.label == "Text Size" }
            #expect(textSize == textFormats.contains(format), "\(format)")
        }
        let reset = String(localized: DocumentsChapter.resetLabel(for: .csv))
        let hits = SettingsCatalogue.search(reset, in: SettingsCatalogue.rows).hits(
            for: .documents, format: .csv, query: reset)
        #expect(hits.anchors.first == "Reset to Defaults…")
        for (suffix, format): (String, DocumentFormat) in [
            (".pdf", .pdf), (".jpg", .image), (".zip", .zipArchive), (".tex", .latex), (".tsv", .csv),
            (".ipynb", .notebook), (".docx", .docx), (".txt", .plainText), (".puml", .plantuml),
        ] {
            #expect(SettingsCatalogue.search(suffix, in: SettingsCatalogue.rows).formats.contains(format), "\(suffix)")
        }
    }

    @Test("形式ごとの明示値は全体と同じ値でも残り、継承に戻すとその形式だけ新しい全体値を使う")
    func formatOverridesSurviveReopening() {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.layoutID = PrintLayout.a4Single.id
        prefs.setFormatDefault(.printLayout, for: .pdf, to: PrintLayout.a4Single.id)
        prefs.setFormatDefault(.printLayout, for: .csv, to: PrintLayout.a3TwoUp.id)
        prefs.layoutID = PrintLayout.a4Duplex.id
        let loaded = AppPreferences(defaults: suite.defaults)
        #expect(loaded.openingDefaults(for: .pdf).layoutID == PrintLayout.a4Single.id)
        #expect(loaded.openingDefaults(for: .image).layoutID == PrintLayout.a4Duplex.id)
        #expect(loaded.openingDefaults(for: .csv).layoutID == PrintLayout.a3TwoUp.id)
        loaded.setFormatDefault(.printLayout, for: .pdf, to: nil)
        #expect(loaded.openingDefaults(for: .pdf).layoutID == PrintLayout.a4Duplex.id)
        #expect(loaded.openingDefaults(for: .csv).layoutID == PrintLayout.a3TwoUp.id)
    }

    @Test("形式の変更印は実効値の差を示し、明示した同値もリセットできる")
    func modifiedFormats() {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.defaultTextScale = 1.37
        prefs.setFormatDefault(.textSize, for: .csv, to: "137")
        #expect(!prefs.isFormatModified(.csv))
        #expect(prefs.changedOpeningOptions(for: .csv) == [.textSize])
        prefs.defaultTextScale = 1.25
        #expect(prefs.isFormatModified(.csv))
        #expect(prefs.inheritedValue(.textSize, for: .csv) == "125")
        prefs.clearOpeningOptions(for: .csv)
        #expect(!prefs.isFormatModified(.csv))
        prefs.setOrgDefaults(.emacs)
        prefs.allowsJavaScript = false
        prefs.codeLineNumbers.source = .everyFive
        prefs.formatReadingDefaults.set(.outline(present: false, depth: .all), for: .sectionNumbers, format: .markdown)
        #expect(Set(DocumentsChapter.formats.filter(prefs.isFormatModified)) == [.org, .html, .plainText, .markdown])
    }

    @Test("PDFとLaTeXの自動送りは、文書依存の既定と同じ種類を明示しても変更済みになる", arguments: [DocumentFormat.pdf, .latex])
    func automaticPageTurn(format: DocumentFormat) {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.defaultPageTurn = nil
        let fallback = prefs.inheritedValue(.pageTurn, for: format)
        prefs.setFormatDefault(.pageTurn, for: format, to: fallback)
        #expect(prefs.differsFromInherited(.pageTurn, for: format))
        #expect(prefs.isFormatModified(format))
        prefs.defaultPageTurn = ViewOptions.Transition(rawValue: fallback)
        #expect(!prefs.differsFromInherited(.pageTurn, for: format))
    }

    @Test("印刷レイアウトの名称は地域つき日本語と中国語の文字体系を保つ")
    func regionalLayoutTitles() {
        for (locale, language) in [("ja_JP", "ja"), ("zh-Hant_TW", "zh-Hant"), ("zh_CN", "zh-Hans")] {
            #expect(
                FormatDefaultOption.printLayout.valueTitle(PrintLayout.a4Duplex.id, locale: Locale(identifier: locale))
                    == PrintLayout.a4Duplex.displayName(language: language))
        }
    }

    @Test("文書の設定とショートカット出力が新規文書の形式別既定を使い、保存済みの値と出力時の指定を優先する")
    func formatDefaultsReachPaperAndExport() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let prefs = AppPreferences(defaults: suite.defaults)
        let library = UserLibrary(root: root)
        prefs.setFormatDefault(.printLayout, for: .csv, to: PrintLayout.a3TwoUp.id)
        prefs.setFormatDefault(.textSize, for: .csv, to: "125")
        prefs.setFormatDefault(.pageTurn, for: .csv, to: ViewOptions.Transition.fade.rawValue)
        prefs.setFormatDefault(.keepTables, for: .csv, to: "true")
        let model = DocumentViewModel(
            data: Data("name,count\nApple,4".utf8), fileURL: nil, format: .csv,
            preferences: prefs, library: library)
        defer { model.stop() }
        #expect(model.viewOptions.transition == .fade)
        let paper = try #require(model.renderSettings)
        #expect(
            paper.layout.id == PrintLayout.a3TwoUp.id && paper.textScale == 1.25 && paper.finish.breaks.keepsTablesWhole
        )
        let shortcut = HeadlessExport(preferences: prefs, library: library)
        let output = try shortcut.settings(format: .csv, name: "counts", layoutID: nil, style: nil)
        #expect(
            output.layout.id == paper.layout.id && output.textScale == 1.25 && output.finish.breaks.keepsTablesWhole)
        #expect(
            try shortcut.settings(format: .csv, name: "counts", layoutID: PrintLayout.b5Single.id, style: nil).layout.id
                == PrintLayout.b5Single.id)
        model.restoreClosedDocument(.init(layoutID: PrintLayout.b5Single.id, textScale: 1.5))
        #expect(model.layoutID == PrintLayout.b5Single.id && model.textScale == 1.5)
    }

    @Test("未知の形式や壊れた形式の既定を読み飛ばし、別形式の有効な値を使う")
    func malformedFormatDefaults() {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        suite.defaults.set(
            [
                "futureFormat": ["futureOption": "1"],
                "pdf": ["printLayout": "unknown", "textSize": "200", "futureOption": "1"],
                "csv": ["textSize": "150", "futureOption": "1"], "image": 7,
            ] as [String: Any],
            forKey: "formatOpeningChoices")
        let prefs = AppPreferences(defaults: suite.defaults)
        #expect(prefs.formatDefault(.printLayout, for: .pdf) == nil)
        #expect(prefs.formatDefault(.textSize, for: .pdf) == nil)
        #expect(prefs.openingDefaults(for: .csv).textScale == 1.5)
        #expect(prefs.openingDefaults(for: .image).layoutID == prefs.layoutID)
        #expect(!prefs.isFormatModified(.pdf) && prefs.canResetOpeningOptions(for: .pdf))
        prefs.clearOpeningOptions(for: .pdf)
        #expect(!prefs.canResetOpeningOptions(for: .pdf) && prefs.formatOpeningChoices["pdf"] == ["futureOption": "1"])
        #expect(prefs.formatOpeningChoices["futureFormat"] == ["futureOption": "1"])
    }

    @Test("再組版する文書・PDF・画像の実際の出力用紙が形式別の既定に従う", .timeLimit(.minutes(1)))
    func exportedSheetDimensions() async throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.defaultPaperOrientation = .portrait
        let export = HeadlessExport(preferences: prefs, library: UserLibrary(root: root))
        for (format, bytes): (DocumentFormat, Data) in [
            (.csv, Data("name,count\nApple,4".utf8)), (.pdf, TestFixtures.pdf("notes", pages: 1)),
            (.image, TestFixtures.png(red: 0.5)),
        ] {
            prefs.setFormatDefault(.printLayout, for: format, to: PrintLayout.b5Single.id)
            let output = try await export.export(bytes, fileURL: nil, format: format, name: "notes")
            let page = try #require(PDFDocument(data: output.data)?.page(at: 0))
            let size = page.bounds(for: .mediaBox).size
            #expect(abs(size.width - PaperSize.b5.size.width) < 1 && abs(size.height - PaperSize.b5.size.height) < 1)
        }
    }

    @Test("文書形式の再判定では既定値を新しい形式に合わせ、手動で選んだレイアウトを保つ")
    func reinterpretingFormat() {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.setFormatDefault(.textSize, for: .csv, to: "125")
        prefs.setFormatDefault(.textSize, for: .markdown, to: "150")
        prefs.setFormatDefault(.printLayout, for: .markdown, to: PrintLayout.b5Single.id)
        let model = DocumentViewModel(
            data: Data("a,b".utf8), fileURL: nil, format: .csv,
            preferences: prefs, library: UserLibrary(root: root))
        defer { model.stop() }
        model.layoutID = PrintLayout.a4Duplex.id
        model.updateViewOptions { $0.transition = .wipe }
        model.replaceContent(Data("# Notes".utf8), format: .markdown)
        #expect(
            model.textScale == 1.5 && model.layoutID == PrintLayout.a4Duplex.id && model.viewOptions.transition == .wipe
        )
        model.reopenAsText()
        #expect(model.textScale == prefs.defaultTextScale && model.layoutID == PrintLayout.a4Duplex.id)
    }

    @Test(
        "HTML や LaTeX スライドをテキストに読み直すと新しい文字サイズを使い、再解釈だけでは保存しない", .timeLimit(.minutes(1)),
        arguments: [DocumentFormat.html, .latex])
    func reinterpretingFixedPaperKeepsInheritance(format: DocumentFormat) async throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.defaultTextScale = 1.25
        prefs.setFormatDefault(.textSize, for: .plainText, to: "137")
        let bytes = Data(
            (format == .html
                ? "<p>Shoreline</p>"
                : #"\documentclass{beamer}\begin{document}\begin{frame}Shoreline\end{frame}\end{document}"#).utf8)
        let url = root.appendingPathComponent(format == .html ? "notes.html" : "notes.tex")
        try bytes.write(to: url)
        let store = DocumentSettingsStore(directory: root.appendingPathComponent("records"))
        let model = DocumentViewModel(
            data: bytes, fileURL: url, format: format, preferences: prefs,
            library: UserLibrary(root: root.appendingPathComponent("library")), settingsStore: store)
        defer { model.stop() }
        model.start()
        let deadline = ContinuousClock.now + .seconds(5)
        while model.contentHash == nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(15))
        }
        let hash = try #require(model.contentHash)
        if format == .html {
            #expect(model.textScale == 1)
        } else {
            #expect(model.classStyle != nil && model.themeID == model.classStyle)
        }
        model.reopenAsText()
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        #expect(model.textScale == 1.37 && model.classStyle == nil && model.themeID == prefs.themeID)
        #expect(!model.hasSavedSettings && store.record(for: hash.hex) == nil)
    }

    @Test("保存済みの HTML をテキストで開くと本文の文字サイズはテキストの既定から始まる")
    func savedFixedPaperScale() {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.setFormatDefault(.textSize, for: .plainText, to: "137")
        let model = DocumentViewModel(
            data: Data("<p>Shoreline</p>".utf8), fileURL: nil, format: .html,
            preferences: prefs, library: UserLibrary(root: root))
        defer { model.stop() }
        model.restoreClosedDocument(.init(layoutID: PrintLayout.b5Single.id))
        model.reopenAsText()
        #expect(model.textScale == 1.37 && model.layoutID == PrintLayout.b5Single.id)
    }

    @Test("HTML の形式別既定だけ変更してもリセットでき、他形式の設定を保つ")
    func resetHTMLFormat() {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let prefs = AppPreferences(defaults: suite.defaults)
        prefs.setFormatDefault(.printLayout, for: .csv, to: PrintLayout.b5Single.id)
        prefs.setFormatDefault(.printLayout, for: .html, to: PrintLayout.a4Duplex.id)
        #expect(!prefs.usesDefaultHTMLSettings)
        prefs.resetHTMLDefaults()
        #expect(prefs.usesDefaultHTMLSettings && prefs.formatDefault(.printLayout, for: .html) == nil)
        #expect(prefs.formatDefault(.printLayout, for: .csv) == PrintLayout.b5Single.id)
    }

    @Test("LaTeX スライドの送り方は原稿の種類に従い、LaTeX の改ページと画像の分割は画面と出力に反映される")
    func manuscriptAndFormatSpecificDefaults() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let prefs = AppPreferences(defaults: suite.defaults)
        let library = UserLibrary(root: root)
        prefs.setFormatDefault(.pageTurn, for: .latex, to: ViewOptions.Transition.fade.rawValue)
        prefs.setFormatDefault(.keepHeadings, for: .latex, to: "false")
        prefs.setFormatDefault(.fitTallImage, for: .image, to: "true")
        let tex = DocumentViewModel(
            data: Data(#"\documentclass{beamer}\begin{document}\begin{frame}Talk\end{frame}\end{document}"#.utf8),
            fileURL: nil, format: .latex, preferences: prefs, library: library)
        let image = DocumentViewModel(
            data: TestFixtures.png(red: 0.7), fileURL: nil, format: .image,
            preferences: prefs, library: library)
        defer {
            tex.stop()
            image.stop()
        }
        #expect(tex.viewOptions.transition == .slide)
        #expect(tex.renderSettings?.finish.breaks.keepsHeadingsWithText == false)
        #expect(image.renderSettings?.splitsTallImages == false)
        let shortcut = HeadlessExport(preferences: prefs, library: library)
        #expect(
            try !shortcut.settings(format: .latex, name: "slides", layoutID: nil, style: nil).finish.breaks
                .keepsHeadingsWithText)
        #expect(try !shortcut.settings(format: .image, name: "scan", layoutID: nil, style: nil).splitsTallImages)
    }

    @Test("先頭の目次を変えた成分だけ覚え、形式ごとに初期値に戻す")
    func sparseChanges() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let prefs = AppPreferences(defaults: suite.defaults)
        let md = FormatDefaultsPane(format: .markdown, preferences: prefs)
        let wiki = FormatDefaultsPane(format: .mediawiki, preferences: prefs)
        #expect(md.defaults.status.key == "Surimono defaults")
        md.set(.outline(present: true, depth: .levels(3)), for: .tableOfContents)
        let bytes = try #require(suite.defaults.data(forKey: "formatReadingDefaults"))
        let saved = try JSONDecoder().decode([String: [String: [String: Bool]]].self, from: bytes)
        #expect(saved == ["markdown": ["tableOfContents": ["present": true]]])
        wiki.set(.outline(present: true, depth: .all), for: .tableOfContents)
        #expect(md.defaults.status.key == "Modified")
        md.reset()
        #expect(md.defaults.status.key == "Surimono defaults" && wiki.defaults.status.key == "Modified")
        #expect(AppPreferences(defaults: suite.defaults).formatReadingDefaults == prefs.formatReadingDefaults)
        wiki.reset()
        #expect(suite.defaults.object(forKey: "formatReadingDefaults") == nil)
    }

    @Test("Quarto と R Markdown の番号と目次の既定を別々に保存して戻せる")
    func computationalDefaults() {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let preferences = AppPreferences(defaults: suite.defaults)
        let quarto = FormatDefaultsPane(format: .quarto, preferences: preferences)
        let rmd = FormatDefaultsPane(format: .rMarkdown, preferences: preferences)
        quarto.set(.outline(present: true, depth: .levels(2)), for: .sectionNumbers)
        rmd.set(.toggle(true), for: .sectionNumbers)
        rmd.set(.outline(present: true, depth: .levels(1)), for: .tableOfContents)
        let saved = AppPreferences(defaults: suite.defaults).formatReadingDefaults
        guard case .outline(let present, let depth) = saved.resolve(.sectionNumbers, for: .quarto),
            case .toggle(let all) = saved.resolve(.sectionNumbers, for: .rMarkdown)
        else {
            Issue.record("見出し番号の選択がない")
            return
        }
        #expect(present.value && depth.value == .levels(2) && all.value)
        #expect(saved.leadContents(for: .quarto) == nil && saved.leadContents(for: .rMarkdown) == .levels(1))
        quarto.reset()
        #expect(quarto.defaults.status.key == "Surimono defaults" && rmd.defaults.status.key == "Modified")
        rmd.reset()
        #expect(preferences.formatReadingDefaults.isEmpty)
    }

    @Test("Markdown の新規文書とショートカットは設定画面の目次を引き継ぎ、文書に保存した選択は残る")
    func newDocument() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let prefs = AppPreferences(defaults: suite.defaults)
        FormatDefaultsPane(format: .markdown, preferences: prefs).set(
            .outline(present: true, depth: .levels(2)), for: .tableOfContents)
        let markdownDefaults = prefs.formatReadingDefaults
        FormatDefaultsPane(format: .quarto, preferences: prefs).set(
            .outline(present: true, depth: .all), for: .tableOfContents)
        let library = UserLibrary(root: root)
        let model = DocumentViewModel(
            data: Data("# Title".utf8), fileURL: nil, format: .markdown, preferences: prefs, library: library)
        defer { model.stop() }
        #expect(model.leadContents == .levels(2))
        #expect(model.rememberedSettings.formatReading.isEmpty)
        let render = try #require(model.renderSettings)
        #expect(render.formatReadingDefaults == markdownDefaults && render.finish.legacyTOC == nil)
        let shortcut = try HeadlessExport(preferences: prefs, library: library).settings(
            format: .markdown, name: "Title", layoutID: nil, style: nil)
        #expect(shortcut.formatReadingDefaults == markdownDefaults && shortcut.finish.legacyTOC == nil)
        var saved = DocumentSettings()
        saved.formatReading.set(
            .outline(present: false, depth: .levels(2)), for: .tableOfContents, format: .markdown,
            defaults: prefs.formatReadingDefaults)
        model.restoreClosedDocument(saved)
        #expect(model.leadContents == .off && model.rememberedSettings.formatReading == saved.formatReading)
    }

    @Test("ソースと文書内の行番号は個別に永続化し、保存済みのコード設定を優先する")
    func codeDefaults() throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let prefs = AppPreferences(defaults: suite.defaults)
        #expect(prefs.codeLineNumbers.source == .all && prefs.codeLineNumbers.blocks == .none)
        prefs.codeLineNumbers = .init(source: .none, blocks: .everyFive)
        let restored = AppPreferences(defaults: suite.defaults)
        let library = UserLibrary(root: root)
        let source = DocumentViewModel(
            data: Data("let x = 1".utf8), fileURL: root.appendingPathComponent("reader.swift"),
            format: .plainText, preferences: restored, library: library)
        let md = DocumentViewModel(
            data: Data("# A".utf8), fileURL: nil, format: .markdown, preferences: restored, library: library)
        defer {
            source.stop()
            md.stop()
        }
        #expect(source.codeBlock.frame == .none && source.codeBlock.lineNumbers == .none)
        #expect(md.codeBlock.frame == .style && md.codeBlock.lineNumbers == .everyFive)
        #expect(source.rememberedSettings.codeBlock == nil && md.rememberedSettings.codeBlock == nil)
        let fragment = PlainTextConverter.convert("let x = 1", fileName: "reader.swift")
        let style = try #require(source.renderSettings).code
        #expect(
            !CodeBlockMarkup.apply(style, to: fragment.body, language: fragment.sourceLanguage).contains(
                "class=\"source-no\""))
        let block = try #require(md.renderSettings).code
        #expect(CodeBlockMarkup.apply(block, to: "<pre><code>a\nb\nc\nd\ne</code></pre>").contains("data-no=\"5\""))
        let saved = CodeBlockOptions(frame: .none, lineNumbers: .all)
        source.restoreClosedDocument(.init(codeBlock: saved))
        restored.codeLineNumbers = .init()
        #expect(source.rememberedSettings.codeBlock == saved)
        restored.codeLineNumbers.source = .everyFive
        #expect(source.codeBlock == saved)
        restored.codeLineNumbers = .init()
        #expect(
            suite.defaults.object(forKey: "sourceLineNumbers") == nil
                && suite.defaults.object(forKey: "codeBlockLineNumbers") == nil)
    }

    @Test("開いた Markdown は自分が継承する目次と行番号だけで再組版する", arguments: [false, true])
    func renderInheritedDefaults(storedCode: Bool) async throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let prefs = AppPreferences(defaults: suite.defaults)
        var calls = 0
        let page = TestFixtures.pdf("Defaults", pages: 1)
        let renderer = DocumentRenderer(paginate: { _ in
            calls += 1
            return try #require(PDFDocument(data: page))
        })
        let model = DocumentViewModel(
            data: Data("# Heading\n\n```swift\nlet n = 1\n```".utf8), fileURL: nil, format: .markdown,
            preferences: prefs, library: UserLibrary(root: root), renderer: renderer)
        defer { model.stop() }
        if storedCode { model.restoreClosedDocument(.init(codeBlock: .init(lineNumbers: .everyFive))) }
        func settle() async throws {
            let deadline = ContinuousClock.now + .seconds(10)
            while model.isRendering {
                try #require(ContinuousClock.now < deadline)
                try await Task.sleep(for: .milliseconds(10))
            }
            try #require(model.isUpToDate)
        }
        model.render()
        try await settle()
        let original = try #require(model.renderSettings)
        let starts = model.renderStartCount
        prefs.formatReadingDefaults.set(.outline(present: true, depth: .all), for: .tableOfContents, format: .quarto)
        prefs.codeLineNumbers.source = .none
        #expect(model.renderSettings == original)
        model.renderForChangedSettings()
        #expect(model.renderStartCount == starts && calls == 1)

        prefs.codeLineNumbers.blocks = .all
        #expect((model.renderSettings == original) == storedCode)
        model.renderForChangedSettings()
        try await settle()
        #expect(model.renderStartCount == starts + (storedCode ? 0 : 1))
        #expect(calls == (storedCode ? 1 : 2))

        prefs.formatReadingDefaults.set(.outline(present: true, depth: .all), for: .tableOfContents, format: .markdown)
        model.renderForChangedSettings()
        try await settle()
        #expect(calls == (storedCode ? 2 : 3))
    }

    @Test("拡張子・原稿の指定・項目名で文書の章と形式と表示する行が決まる")
    func search() {
        let contents = "Table of Contents at the Top"
        let cases: [(String, DocumentFormat, String)] = [
            (".md", .markdown, "Heading Numbers"), (".qmd", .quarto, "Heading Numbers"),
            (".Rmd", .rMarkdown, "Heading Numbers"),
            (".rst", .rst, "Heading Numbers"), (".. sectnum::", .rst, "Heading Numbers"),
            (".adoc", .asciidoc, "Heading Numbers"),
            (".wiki", .mediawiki, contents),
            (".mediawiki", .mediawiki, contents), (".org", .org, "Heading Numbers"),
            (".html", .html, "Default HTML Preset"), ("toc-depth", .markdown, contents),
            ("number-depth", .quarto, "Heading Numbers"), ("number_sections", .rMarkdown, "Heading Numbers"),
            ("toc_depth", .rMarkdown, contents), ("__NOTOC__", .mediawiki, contents),
            (":toclevels:", .asciidoc, contents),
            (":sectnums:", .asciidoc, "Heading Numbers"),
            ("Code Block Line Numbers", .markdown, "Code Block Line Numbers"), ("num:", .org, "Heading Numbers"),
        ]
        for (query, format, row) in cases {
            let results = SettingsCatalogue.search(query, in: SettingsCatalogue.rows, localize: { $0 })
            #expect(results.bestSection(keeping: .general) == .documents, "\(query)")
            #expect(results.bestFormat(keeping: .markdown) == format, "\(query)")
            #expect(
                results.hits(for: .documents, format: format, query: query).scrollTarget(excluding: []) == row,
                "\(query)")
        }
    }

    @Test("検索で表示した Quarto を選び直したときだけ検索解除後もそのページに残る", arguments: [820, 1120])
    func reselectSearchFormat(width: CGFloat) async throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let preferences = AppPreferences(defaults: suite.defaults)
        preferences.settingsSection = .documents
        preferences.settingsDocumentFormat = .markdown
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let screen = OrgReadingTestWindow(width: width, height: 540) {
            SettingsView(
                preferences: preferences, library: UserLibrary(root: root),
                arrangementEditor: BandArrangementEditorSession(preferences: preferences)
            ).environment(\.locale, Locale(identifier: "en"))
        }
        defer { screen.window.close() }

        func control<T: NSView>(_ type: T.Type, in view: NSView, matching: (T) -> Bool) -> T? {
            if let candidate = view as? T, matching(candidate) { return candidate }
            for child in view.subviews {
                if let found = control(type, in: child, matching: matching) { return found }
            }
            return nil
        }
        func list() -> NSTableView? {
            control(NSTableView.self, in: screen.host) { $0.accessibilityLabel() == "Format" }
        }
        func picker() -> NSPopUpButton? {
            control(NSPopUpButton.self, in: screen.host) { $0.accessibilityLabel() == "Format" }
        }
        func shows(_ title: String, filtered: Bool) -> Bool {
            if width == 820, let button = picker() {
                return button.titleOfSelectedItem == title && (button.numberOfItems == 1) == filtered
            }
            guard let table = list(), table.selectedRow >= 0,
                let cell = table.view(atColumn: 0, row: table.selectedRow, makeIfNecessary: true) as? NSTableCellView
            else { return false }
            return cell.textField?.stringValue == title && (table.numberOfRows == 1) == filtered
        }
        func selectedIsMarked() -> Bool {
            if width == 820 { return picker()?.titleOfSelectedItem?.contains("Modified") == true }
            guard let table = list(), table.selectedRow >= 0 else { return false }
            return table.view(atColumn: 0, row: table.selectedRow, makeIfNecessary: true)?.toolTip != nil
        }
        func query(_ text: String) throws {
            let field = try #require(control(NSTextField.self, in: screen.host) { $0.isEditable })
            field.stringValue = text
            field.delegate?.controlTextDidChange?(
                Notification(name: NSControl.textDidChangeNotification, object: field))
        }

        try await screen.wait("Markdown before search") { shows("Markdown", filtered: false) }
        for explicitlySelected in [false, true] {
            try query(".qmd")
            try await screen.wait("Quarto search hit") { shows("Quarto", filtered: true) }
            preferences.setFormatDefault(.textSize, for: .quarto, to: "137")
            try await screen.wait("Quarto marked while searching") { selectedIsMarked() }
            preferences.setFormatDefault(.textSize, for: .quarto, to: nil)
            try await screen.wait("Quarto inherits again") { !selectedIsMarked() && shows("Quarto", filtered: true) }
            #expect(preferences.settingsDocumentFormat == .markdown)
            if explicitlySelected {
                if width == 820 {
                    let button = try #require(picker())
                    let menu = try #require(button.menu)
                    menu.performActionForItem(at: button.indexOfSelectedItem)
                } else {
                    let table = try #require(list())
                    let rect = table.convert(table.rect(ofRow: table.selectedRow), to: nil)
                    let point = CGPoint(x: rect.midX, y: rect.midY)
                    func event(_ type: NSEvent.EventType) throws -> NSEvent {
                        try #require(
                            NSEvent.mouseEvent(
                                with: type, location: point, modifierFlags: [],
                                timestamp: ProcessInfo.processInfo.systemUptime,
                                windowNumber: screen.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                pressure: type == .leftMouseDown ? 1 : 0))
                    }
                    // Native row tracking can consume mouse-up synchronously inside mouseDown.
                    screen.window.postEvent(try event(.leftMouseUp), atStart: true)
                    table.mouseDown(with: try event(.leftMouseDown))
                }
                try #require(preferences.settingsDocumentFormat == .quarto)
            }
            try query("")
            let expected = explicitlySelected ? "Quarto" : "Markdown"
            try await screen.wait("Page after clearing search") { shows(expected, filtered: false) }
        }
    }

    @Test("以前の Org と HTML の呼び出しは同じ章を開いて形式を切り替える")
    func deepLinks() {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let prefs = AppPreferences(defaults: suite.defaults)
        let editor = BandArrangementEditorSession(preferences: prefs)
        for (section, format) in [(SettingsSection.org, DocumentFormat.org), (.html, .html), (.org, .org)] {
            BandArrangementEditorSession.showSection(section, preferences: prefs, editor: editor)
            #expect(prefs.settingsSection == .documents && prefs.settingsDocumentFormat == format)
        }
    }

    @Test("HTML はプリセットと JavaScript の両方が出荷時の値に戻ると初期値と示す")
    func htmlStatus() {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let prefs = AppPreferences(defaults: suite.defaults)
        #expect(prefs.usesDefaultHTMLSettings)
        prefs.presetID = "reader"
        #expect(!prefs.usesDefaultHTMLSettings)
        prefs.allowsJavaScript = false
        prefs.presetID = "none"
        #expect(!prefs.usesDefaultHTMLSettings)
        prefs.allowsJavaScript = true
        #expect(prefs.usesDefaultHTMLSettings)
    }

    @Test("リセットの確認には選んだ形式の表示名が八言語それぞれで入る", arguments: UILanguage.supported)
    func resetQuestions(language: String) throws {
        let locale = Locale(identifier: language)
        let url = try #require(Bundle.main.url(forResource: language, withExtension: "lproj"))
        let strings = try #require(Bundle(url: url))
        for format in DocumentsChapter.formats {
            let title = DocumentsChapter.title(format)
            let name = strings.localizedString(forKey: title, value: title, table: nil)
            for var label in [DocumentsChapter.resetLabel(for: format), DocumentsChapter.resetQuestion(for: format)] {
                label.locale = locale
                let template = strings.localizedString(forKey: label.key, value: "MISSING", table: nil)
                #expect(template != "MISSING")
                let expected = String(format: template, locale: locale, name)
                #expect(expected.contains(name))
                #expect(String(localized: label) == expected)
            }
        }
    }

    @Test("形式一覧は各行を同じ高さとし、ソースコードの前だけ間隔を空ける", arguments: UILanguage.supported)
    func formatList(language: String) async throws {
        var selected = DocumentFormat.rst
        let selection = Binding(get: { selected }, set: { selected = $0 })
        let screen = OrgReadingTestWindow(width: 780, height: 320) {
            DocumentsChapterView(
                formats: DocumentsChapter.formats, selection: selection,
                isModified: { [.plainText, .rst].contains($0) }
            ) { Color.clear }
            .environment(\.locale, Locale(identifier: language))
        }
        defer { screen.window.close() }
        func table(in view: NSView) -> NSTableView? {
            (view as? NSTableView) ?? view.subviews.lazy.compactMap { table(in: $0) }.first
        }
        screen.window.alphaValue = 0
        screen.window.orderFront(nil)
        try await screen.wait("format list") {
            table(in: screen.host)?.numberOfRows == DocumentFormat.allCases.count + 1
        }
        let list = try #require(table(in: screen.host))
        let column = try #require(list.enclosingScrollView)
        #expect((176...180).contains(column.frame.width))
        let last = list.numberOfRows - 1
        let separator = last - 1
        let rects = (0...last).map(list.rect(ofRow:))
        let ordinary = rects.enumerated().filter { $0.offset != separator }.map(\.element)
        #expect(ordinary.allSatisfy { (30...32).contains($0.height) }, "\(rects)")
        #expect((10...12).contains(rects[last].minY - rects[separator - 1].maxY), "\(rects)")
        let url = try #require(Bundle.main.url(forResource: language, withExtension: "lproj"))
        let strings = try #require(Bundle(url: url))
        screen.window.layoutIfNeeded()
        let clip = column.contentView
        var titles = DocumentsChapter.formats.map { Optional(DocumentsChapter.title($0)) }
        titles.insert(nil, at: separator)
        for (row, title) in titles.enumerated() {
            guard let title else { continue }
            list.scrollRowToVisible(row)
            list.layoutSubtreeIfNeeded()
            let cell = try #require(list.view(atColumn: 0, row: row, makeIfNecessary: false) as? NSTableCellView)
            let text = try #require(cell.textField)
            let marked = title == DocumentsChapter.title(.rst) || title == DocumentsChapter.title(.plainText)
            let modified = strings.localizedString(forKey: "Modified", value: nil, table: nil)
            #expect(cell.toolTip == (marked ? modified : nil))
            if marked { #expect(text.accessibilityLabel()?.contains(modified) == true) }
            #expect(text.stringValue == strings.localizedString(forKey: title, value: title, table: nil))
            try await screen.wait(
                "\(language) \(title) clip=\(clip.bounds) table=\(list.bounds) column=\(list.rect(ofColumn: 0)) "
                    + "cell=\(cell.bounds) label=\(text.convert(text.bounds, to: clip)) intrinsic=\(text.intrinsicContentSize)"
            ) {
                let label = text.convert(text.bounds, to: clip)
                return label.width >= text.intrinsicContentSize.width && clip.bounds.contains(label)
                    && clip.bounds.maxX - label.maxX >= 16
            }
        }
        #expect(list.effectiveStyle == .sourceList && list.selectedRow == 3)
        #expect(list.delegate?.tableView?(list, shouldSelectRow: separator) == false)
        list.selectRowIndexes(IndexSet(integer: last), byExtendingSelection: false)
        #expect(selected == .plainText)
    }

    @Test("最小幅の形式選択と広い窓の形式一覧で八言語の各ページが収まる", arguments: UILanguage.supported, [519, 720, 780])
    func layout(language: String, width: CGFloat) async throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let prefs = AppPreferences(defaults: suite.defaults)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let settings = SettingsView(
            preferences: prefs, library: UserLibrary(root: root),
            arrangementEditor: BandArrangementEditorSession(preferences: prefs))
        let height = SettingsWindowPlacement.minimumContentSize.height
        let pages =
            DocumentsChapter.formats.map { ($0, "Surimono defaults") } + [
                (.org, "Emacs defaults"), (.org, "Custom"), (.csv, "Modified"),
            ]
        for (format, status) in pages {
            var expectedOrigin = "Built-in Preset"
            if status == "Emacs defaults" { prefs.setOrgDefaults(.emacs) }
            if format == .csv && status == "Modified" { prefs.setFormatDefault(.textSize, for: .csv, to: "137") }
            if format == .org && status == "Custom" {
                var custom = OrgReadingDefaults.surimono
                custom.headlineLevels = 5
                prefs.setOrgDefaults(custom)
                _ = try #require(prefs.saveFormatPreset(named: "編集用", for: .org))
                expectedOrigin = "Your Preset"
            }
            let frames = SettingsRowFrames()
            var viewport = CGRect.null
            var labels: [Text.Layout] = []
            frames.inspectDocumentHeader = { labels = $0.map(\.layout) }
            let screen = OrgReadingTestWindow(width: width, height: height) {
                DocumentsChapterView(
                    formats: DocumentsChapter.formats, selection: .constant(format),
                    isModified: prefs.isFormatModified
                ) {
                    settings.documentSettingsPage(format)
                }
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .global)
                } action: {
                    viewport = $0
                }
                .environment(\.locale, Locale(identifier: language))
                .environment(\.settingsRowFrames, frames)
            }
            defer { screen.window.close() }
            let keys: [String] =
                switch format {
                case .org: ["Heading Numbers", "Use Emacs Defaults…", "Reset to Defaults…"]
                case .html: ["Default HTML Preset", "Allow JavaScript in HTML", "Open Presets Folder"]
                case .plainText: ["Line Numbers", "Code Block Line Numbers", "Reset to Defaults…"]
                case .quarto, .rMarkdown, .rst, .asciidoc:
                    ["Heading Numbers", "Table of Contents at the Top", "Reset to Defaults…"]
                case .markdown, .mediawiki: ["Table of Contents at the Top", "Reset to Defaults…"]
                case .csv: ["Text Size", "Do Not Split Tables", "Reset to Defaults…"]
                case .image: ["Fit Tall Images on One Page", "Print Layout", "Reset to Defaults…"]
                default: ["Page Turn", "Print Layout", "Reset to Defaults…"]
                }
            try await screen.wait("\(language), \(width), \(format), header labels=\(labels.count), \(frames.rows)") {
                !viewport.isNull && labels.count == 2 && keys.allSatisfy { frames.rows[$0] != nil }
            }
            #expect(viewport.size == CGSize(width: width, height: height))
            for key in keys {
                let frame = try #require(frames.rows[key])
                // Longer sets of options scroll vertically; every label must still fit the available width.
                #expect(
                    !frame.isEmpty && viewport.minX <= frame.minX && frame.maxX <= viewport.maxX,
                    "\(key) \(frame), viewport=\(viewport)")
                #expect(frame.minX >= (width >= 720 ? viewport.minX + 178 : viewport.minX))
            }
            let left = try #require(frames.rows["Defaults for New Documents"])
            let right = try #require(frames.rows[expectedOrigin])
            let preset = try #require(frames.rows["Preset"])
            #expect(!preset.isEmpty && viewport.contains(preset) && left.maxY <= preset.minY)
            #expect(!left.isEmpty && !right.isEmpty && left.maxX < right.minX)
            #expect(abs(left.midY - right.midY) <= 1)
            let header = "\(language) \(width) \(format) \(status) title=\(left) status=\(right)"
            #expect(viewport.contains(left) && viewport.contains(right), "\(header)")
            #expect(labels.map(\.count) == [1, 1], "\(header)")
            #expect(labels.map(\.isTruncated) == [false, false], "\(header)")
            if format == .org {
                let filter = try #require(frames.rows["Show Only Changed Settings"])
                #expect(filter.midY > left.midY)
            }
            let first = try #require(frames.rows[keys[0]])
            #expect((first.minX - viewport.minX > 178) == (width >= 720))
        }
    }
}
