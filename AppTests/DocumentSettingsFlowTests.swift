import AppKit
import CoreGraphics
import Foundation
import PDFKit
import SurimonoCore
import SurimonoRendering
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import Surimono

@MainActor
struct DocumentSettingsFlowTests {
    @Test("本文書体の「スタイルのまま」はアプリの既定書体とは独立して再開する")
    func explicitTypefaceReopens() async throws {
        let env = try environment()
        defer { env.cleanUp() }
        env.preferences.defaultTypeface = .installed("Helvetica")
        let bytes = Data("A paragraph for preview.".utf8)
        func make() throws -> DocumentViewModel {
            try env.openFile(bytes, named: "body-font.md", type: UTType(filenameExtension: "md") ?? .plainText)
        }
        let first = try make()
        try await open(first)
        #expect(first.typeface == .installed("Helvetica"))
        first.setTypeface(.style)
        first.rememberedSettingsDidChange()
        try await waitUntil { first.hasSavedSettings }
        first.closeWindow()

        let reopened = try make()
        defer { reopened.stop() }
        try await open(reopened)
        #expect(reopened.typeface == .style)
        #expect(reopened.rememberedSettings.typeface == .style)
        reopened.setTypeface(nil)
        reopened.rememberedSettingsDidChange()
        let hash = try #require(reopened.contentHash)
        try await waitUntil { env.store.record(for: hash.hex)?.followsDefaultTypeface == true }
        reopened.closeWindow()

        env.preferences.defaultTypeface = .installed("Times New Roman")
        let followsNewDefault = try make()
        defer { followsNewDefault.stop() }
        try await open(followsNewDefault)
        #expect(followsNewDefault.typefaceChoice == nil)
        #expect(followsNewDefault.typeface == .installed("Times New Roman"))
        let destination = env.directory.appendingPathComponent("body-font-export.pdf")
        try #require(await followsNewDefault.beginReadingPDFExport())
        followsNewDefault.completePDFExport(to: destination)
        let exported = try Data(contentsOf: destination)
        #expect(String(decoding: exported, as: UTF8.self).contains("TimesNewRoman"))
        #expect(PDFDocument(data: exported)?.string?.contains("A paragraph for preview.") == true)
    }

    @Test("別の窓に設定を引き継いでも本文書体の継承を固定値にしない")
    func takeoverPreservesTypefaceInheritance() throws {
        let env = try environment()
        defer { env.cleanUp() }
        let bytes = Data("Paragraph".utf8)
        func make() -> DocumentViewModel {
            DocumentViewModel(
                data: bytes, fileURL: nil, format: .markdown, preferences: env.preferences,
                library: env.library, settingsStore: env.store)
        }
        env.preferences.defaultTypeface = .installed("Helvetica")
        let source = make()
        env.preferences.defaultTypeface = .installed("Times New Roman")
        let target = make()
        #expect(source.typeface == .installed("Helvetica"))
        target.takeOver(from: source)
        #expect(target.typeface == .installed("Times New Roman"))
        #expect(target.typefaceChoice == nil)
    }

    @Test("LaTeX文書ではインストール済み書体を保持せず従来のスタイルを使う")
    func latexDoesNotStoreInstalledTypeface() throws {
        let env = try environment()
        defer { env.cleanUp() }
        env.preferences.defaultTypeface = .installed("Helvetica")
        let model = DocumentViewModel(
            data: Data(#"\documentclass{article}"#.utf8),
            fileURL: nil, format: .latex, preferences: env.preferences,
            library: env.library, settingsStore: env.store)
        #expect(model.typeface == .style)
        model.setTypeface(.installed("Times New Roman"))
        #expect(model.typeface == .style)
        #expect(model.rememberedSettings.typeface == .style)
        #expect(model.currentPrintSettingSet.typeface == .style)
    }

    @MainActor private struct Environment {
        let preferences: AppPreferences
        let library: UserLibrary
        let store: DocumentSettingsStore
        let directory: URL
        let suite: TestDefaultsSuite

        var locations: KeyedRecordStore<ContentHash> {
            KeyedRecordStore(directory: directory.appendingPathComponent("DocumentLocations"))
        }

        func file(_ bytes: Data, named name: String) throws -> URL {
            let url = directory.appendingPathComponent(name)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: url)
            return url
        }

        func openFile(_ bytes: Data, named name: String, type: UTType) throws -> DocumentViewModel {
            let url = try file(bytes, named: name)
            let document = try SurimonoDocument(file: FileWrapper(url: url), contentType: type)
            return DocumentViewer.makeModel(
                document: document, fileURL: url, preferences: preferences, library: library, settingsStore: store)
        }

        func cleanUp() {
            try? FileManager.default.removeItem(at: directory)
            suite.remove()
        }

        func model(_ data: Data, url: URL? = nil) -> DocumentViewModel {
            DocumentViewModel(
                data: data, fileURL: url, format: .pdf, preferences: preferences, library: library,
                settingsStore: store)
        }
    }

    private func environment() throws -> Environment {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = TestDefaultsSuite()
        return Environment(
            preferences: AppPreferences(defaults: suite.defaults),
            library: UserLibrary(root: directory.appendingPathComponent("Library")),
            store: DocumentSettingsStore(directory: directory.appendingPathComponent("Settings")),
            directory: directory, suite: suite)
    }

    private func pdf(_ label: String, pages: Int = 4) -> Data { TestFixtures.pdf(label, pages: pages) }

    private func waitUntil(
        _ detail: @autoclosure () -> String = "", sourceLocation: SourceLocation = #_sourceLocation,
        _ condition: () -> Bool
    ) async throws {
        for _ in 0..<500 where !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(condition(), "\(detail())", sourceLocation: sourceLocation)
    }

    @Test("紙面のコードだけの改ページ指定を原稿に書かず再開し、重複後に他のコピーへ引き継がない", .timeLimit(.minutes(1)))
    func rememberedBlockBreaks() async throws {
        let env = try environment()
        defer { env.cleanUp() }
        let code = "```swift\nfirst()\nsecond()\n```"
        let raw = Data(code.utf8)
        let url = try env.file(raw, named: "worksheet.md")
        func make(_ bytes: Data) -> DocumentViewModel {
            DocumentViewModel(
                data: bytes, fileURL: url, format: .markdown, preferences: env.preferences,
                library: env.library, settingsStore: env.store)
        }
        let first = make(raw)
        try await open(first)
        let graphic = try #require(first.paperDiagrams.first { $0.blockID != nil })
        let id = try #require(graphic.blockID)
        first.setBlockBreak(graphic, to: .keep)
        first.undoLastBlockBreak()
        #expect(first.blockBreakOverrides.isEmpty)
        first.setBlockBreak(graphic, to: .keep)
        #expect(first.rememberedSettings.blockBreakOverrides == [id: .keep])
        first.closeWindow()
        #expect(try Data(contentsOf: url) == raw)

        let updated = Data(("A note.\n\n" + code).utf8)
        try updated.write(to: url)
        let next = make(updated)
        defer { next.closeWindow() }
        try await open(next)
        try await waitUntil { next.blockBreakOverrides[id] == .keep && !next.isRendering }
        #expect(next.rememberedSettings.blockBreakOverrides == [id: .keep])
        try Data((code + "\n\n" + code).utf8).write(to: url)
        next.reload()
        try await waitUntil { next.blockBreakOverrides.isEmpty && !next.isRendering }
        try raw.write(to: url)
        next.reload()
        try await waitUntil { next.paperDiagrams.contains { $0.blockID == id } && !next.isRendering }
        #expect(next.blockBreakOverrides.isEmpty)
        #expect(try Data(contentsOf: url) == raw)

        let restored = try #require(next.paperDiagrams.first { $0.blockID == id })
        next.setBlockBreak(restored, to: .keep)
        #expect(next.blockBreakOverrides[id] == .keep)
        let noCode = Data("A manuscript without a code block.".utf8)
        try noCode.write(to: url)
        next.reload()
        try await waitUntil { next.blockBreakOverrides.isEmpty && !next.isRendering }
        #expect(try Data(contentsOf: url) == noCode)
    }

    @Test("表見出しの文書指定は同値でも保存し、継承へ戻すと形式の設定に従う")
    func documentTableHeaders() throws {
        let env = try environment()
        defer { env.cleanUp() }
        let model = DocumentViewModel(
            data: Data("name,value\nA,1".utf8), fileURL: nil, format: .csv,
            preferences: env.preferences, library: env.library, settingsStore: env.store)
        defer { model.stop() }
        #expect(model.printFinish.breaks.repeatsTableHeaders)
        model.setLocalOpening(.repeatTableHeaders, for: .csv, to: "true")
        let saved = model.rememberedSettings
        #expect(saved.localOpening["csv"]?["repeatTableHeaders"] == "true")
        env.preferences.setFormatDefault(.repeatTableHeaders, for: .csv, to: "false")
        model.restoreClosedDocument(saved)
        #expect(model.renderSettings(in: .print)?.finish.breaks.repeatsTableHeaders == true)
        model.setLocalOpening(.repeatTableHeaders, for: .csv, to: nil)
        #expect(model.localOpening(.repeatTableHeaders, for: .csv) == nil)
        #expect(model.renderSettings(in: .view)?.finish.breaks.repeatsTableHeaders == false)
    }

    @Test("表ごとの見出しと分割指定は独立し、再開・取り消し・重複時の解除に対応する", .timeLimit(.minutes(1)))
    func rememberedTableHeaders() async throws {
        let env = try environment()
        defer { env.cleanUp() }
        let table = "| Region | Count |\n| --- | --- |\n| Coast | 12 |\n| Inland | 8 |"
        let raw = Data(table.utf8)
        let url = try env.file(raw, named: "regions.md")
        func make(_ bytes: Data) -> DocumentViewModel {
            DocumentViewModel(
                data: bytes, fileURL: url, format: .markdown, preferences: env.preferences,
                library: env.library, settingsStore: env.store)
        }
        let first = make(raw)
        try await open(first)
        let graphic = try #require(first.paperDiagrams.first { $0.canSetTableHeader })
        let id = try #require(graphic.blockID)
        first.setTableHeader(graphic, to: false)
        first.undoLastBlockBreak()
        #expect(first.tableHeaderOverrides.isEmpty)
        first.setTableHeader(graphic, to: false)
        #expect(first.rememberedSettings.tableHeaderOverrides == [id: false])
        first.closeWindow()
        #expect(try Data(contentsOf: url) == raw)

        let next = make(raw)
        defer { next.closeWindow() }
        try await open(next)
        #expect(next.tableHeaderOverrides == [id: false])
        // The document view observes settings restored after the first render and requests the updated paper.
        next.renderForChangedSettings()
        try await waitUntil { next.isUpToDate && next.paperDiagrams.contains { $0.tableHeaderOverride == false } }
        let restored = try #require(next.paperDiagrams.first { $0.blockID == id && $0.canSetBlockBreak })
        next.setBlockBreak(restored, to: .keep)
        #expect(next.renderSettings(in: .print)?.tableHeaderOverrides == [id: false])
        #expect(next.renderSettings(in: .print)?.blockBreakOverrides == [id: .keep])
        next.clearTableHeaders()
        #expect(next.tableHeaderOverrides.isEmpty)
        #expect(next.blockBreakOverrides == [id: .keep])
        next.undoLastBlockBreak()
        #expect(next.tableHeaderOverrides == [id: false])
        try Data((table + "\n\n" + table).utf8).write(to: url)
        next.reload()
        try await waitUntil {
            next.tableHeaderOverrides.isEmpty && next.blockBreakOverrides.isEmpty && !next.isRendering
        }
    }

    @Test("合本では形式の列見出しの既定を継承し、同じ表を持つ別の原稿に個別指定を移さない", .timeLimit(.minutes(1)))
    func binderTableHeaders() async throws {
        let env = try environment()
        defer { env.cleanUp() }
        let raw = Data("| Region | Count |\n| --- | --- |\n| Coast | 12 |\n| Inland | 8 |".utf8)
        let urls = try ["spring.md", "autumn.md"].map { try env.file(raw, named: $0) }
        let model = DocumentViewModel(
            data: Data(), fileURL: nil, format: .pdf, preferences: env.preferences, library: env.library,
            settingsStore: env.store, binder: BinderModel(orderedURLs: urls))
        defer { model.closeWindow() }
        model.setLocalOpening(.repeatTableHeaders, for: .markdown, to: "false")
        try await open(model)
        let tables = model.paperDiagrams.filter(\.canSetTableHeader)
        let ids = Set(tables.compactMap(\.blockID))
        try #require(ids.count == 2)
        #expect(tables.allSatisfy { !$0.inheritedTableHeader })
        let first = try #require(tables.first)
        let id = try #require(first.blockID)
        model.setTableHeader(first, to: true)
        #expect(model.renderSettings(in: .print)?.memberOpening[.markdown]?.repeatTableHeaders == false)
        #expect(model.renderSettings(in: .print)?.tableHeaderOverrides == [id: true])
        model.render()
        try await waitUntil { !model.isRendering && model.paperDiagrams.contains { $0.tableHeaderOverride == true } }
        #expect(Set(model.paperDiagrams.filter { $0.tableHeaderOverride == true }.compactMap(\.blockID)) == [id])
    }

    @Test("合本の表示・印刷でも一方の原稿にだけ個別指定を渡し、一括解除できる", .timeLimit(.minutes(1)))
    func binderBlockBreaks() async throws {
        let env = try environment()
        defer { env.cleanUp() }
        let bytes = Data("```swift\ncoast()\ninland()\n```".utf8)
        let urls = try ["one.md", "two.md"].map { try env.file(bytes, named: $0) }
        let model = DocumentViewModel(
            data: Data(), fileURL: nil, format: .pdf, preferences: env.preferences, library: env.library,
            settingsStore: env.store, binder: BinderModel(orderedURLs: urls))
        defer { model.closeWindow() }
        try await open(model)
        let blocks = model.paperDiagrams.compactMap(\.blockID)
        try #require(Set(blocks).count == 2)
        let block = try #require(model.paperDiagrams.first)
        let id = try #require(block.blockID)
        model.setBlockBreak(block, to: .keep)
        #expect(model.renderSettings(in: .print)?.blockBreakOverrides == [id: .keep])
        model.render()
        try await waitUntil { !model.isRendering && model.paperDiagrams.first?.blockRule == .keep }
        #expect(model.paperDiagrams.filter { $0.blockRule == .keep }.map(\.blockID) == [id])
        model.clearBlockBreaks()
        #expect(model.rememberedSettings.blockBreakOverrides.isEmpty)
    }

    /// What decides a page turn, for a wait that times out.
    private func pageTurnState(_ model: DocumentViewModel, waitingFor condition: String) -> String {
        "waiting for \(condition): transition=\(model.viewOptions.transition) layout=\(model.viewOptions.layout) "
            + "direction=\(model.viewOptions.direction) slideDeck=\(model.slideDeck != nil) "
            + "beamer=\(model.result?.facts?.beamerPageSize != nil) result=\(model.result != nil) "
            + "rendering=\(model.isRendering) hash=\(model.contentHash != nil) theme=\(model.themeID) "
            + "\(model.pageTurnDiagnostics)"
    }

    private func open(_ model: DocumentViewModel, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        model.start()
        try await waitUntil(pageTurnState(model, waitingFor: "the first layout"), sourceLocation: sourceLocation) {
            model.contentHash != nil && model.result != nil && !model.isRendering
        }
    }

    @Test("初回組版前に形式の既定スタイルを変えても、開いた書類に旧スタイルを記録しない")
    func openingStyleChangeDoesNotSaveUntouchedDocument() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let bytes = Data("# A document without a custom style".utf8)
        let type = UTType(filenameExtension: "md") ?? .plainText
        fixture.preferences.themeID = "standard"
        let first = try fixture.openFile(bytes, named: "untouched.md", type: type)
        defer { first.stop() }
        #expect(first.themeID == "standard")
        fixture.preferences.setOpeningStyleID("tategaki", for: .markdown)
        try await open(first)
        first.flushPendingSettings()
        #expect(first.themeID == "standard")
        #expect(fixture.store.record(for: ContentHash.of(bytes).hex) == nil)

        let next = try fixture.openFile(bytes, named: "untouched.md", type: type)
        defer { next.stop() }
        try await open(next)
        #expect(next.themeID == "tategaki")
    }

    @Test("文書のプリセットは再開時に原稿指定を尊重し、既定に戻せば次回の形式既定に従う")
    func documentPresetReopensWithManuscript() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let bytes = Data("---\nsurimono:\n  text-size: 135%\n---\n# Harbor".utf8)
        let prefs = fixture.preferences
        var values = FormatPreset.Values()
        values.opening = ["textSize": "160", "printLayout": PrintLayout.b5Single.id]
        let saved = try #require(prefs.saveFormatPreset(named: "Study", for: .markdown, values: values))
        let first = try fixture.openFile(bytes, named: "sample.md", type: UTType(filenameExtension: "md") ?? .plainText)
        defer { first.stop() }
        try await open(first)
        first.applyReadingPreset(saved)
        #expect(first.textScale == 1.35 && first.layoutID == PrintLayout.b5Single.id)
        first.rememberedSettingsDidChange()
        first.flushPendingSettings()
        let record = try #require(fixture.store.record(for: ContentHash.of(bytes).hex))
        #expect(record.documentFormatPresets["markdown"]?.id == saved.id)
        #expect(record.textScale == nil && record.layoutID == nil)
        prefs.removeFormatPreset(saved.id, for: .markdown)
        prefs.setFormatDefault(.printLayout, for: .markdown, to: PrintLayout.a4Duplex.id)
        let reopened = try fixture.openFile(
            bytes, named: "sample.md", type: UTType(filenameExtension: "md") ?? .plainText)
        defer { reopened.stop() }
        try await open(reopened)
        #expect(reopened.layoutID == PrintLayout.b5Single.id && reopened.textScale == 1.35)
        reopened.setReadingPreset(nil, for: .markdown)
        #expect(reopened.layoutID == PrintLayout.a4Duplex.id && reopened.textScale == 1.35)
        #expect(try Data(contentsOf: #require(reopened.fileURL)) == bytes)
    }

    @Test(
        "保存済み HTML をテキストに読み直すと未指定項目は新しい形式から継承し、同じ内容の旧記録の明示値は保つ",
        .timeLimit(.minutes(1)), arguments: [nil, 1.0] as [Double?])
    func reinterpretingSparseHTMLRecord(savedScale: Double?) async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let bytes = Data("<p>Field notes</p>".utf8)
        let hash = ContentHash.of(bytes)
        let saved = DocumentSettings(zoom: 1.5, textScale: savedScale)
        try fixture.store.save(saved, for: hash.hex)
        fixture.preferences.setFormatDefault(.textSize, for: .plainText, to: "137")
        fixture.preferences.setFormatDefault(.printLayout, for: .plainText, to: PrintLayout.b5Single.id)
        let model = try fixture.openFile(bytes, named: "notes.html", type: .html)
        defer { model.stop() }
        model.start()
        try await waitUntil { model.hasSavedSettings }
        #expect(model.format == .html && model.textScale == 1)
        model.reopenAsText()
        #expect(model.zoom == 1.5 && model.textScale == (savedScale ?? 1.37))
        #expect(model.layoutID == PrintLayout.b5Single.id)
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        #expect(fixture.store.record(for: hash.hex) == saved)
    }

    @Test("読み直す前に手で選んだ用紙だけを保存し、次回の文字サイズと改ページはその時の既定に従う", .timeLimit(.minutes(1)))
    func reinterpretingWithPendingLayout() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let bytes = Data("item,count\npears,4".utf8)
        let hash = ContentHash.of(bytes)
        fixture.preferences.setFormatDefault(.keepTables, for: .csv, to: "true")
        fixture.preferences.setFormatDefault(.textSize, for: .csv, to: "125")
        fixture.preferences.setFormatDefault(.textSize, for: .plainText, to: "137")
        let model = try fixture.openFile(bytes, named: "counts.csv", type: .commaSeparatedText)
        defer { model.stop() }
        try await open(model)
        #expect(model.printFinish.breaks.keepsTablesWhole)
        model.layoutID = PrintLayout.a4Duplex.id
        model.rememberedSettingsDidChange()
        model.reopenAsText()
        #expect(!model.printFinish.breaks.keepsTablesWhole)
        #expect(model.textScale == 1.37 && model.layoutID == PrintLayout.a4Duplex.id)
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        let record = try #require(fixture.store.record(for: hash.hex))
        #expect(record.layoutID == PrintLayout.a4Duplex.id && record.textScale == nil && record.printFinish == nil)
        #expect(record.view == nil && record.transitionFollowsKind == nil)

        fixture.preferences.setFormatDefault(.textSize, for: .plainText, to: "155")
        fixture.preferences.setFormatDefault(.pageTurn, for: .plainText, to: "fade")
        fixture.preferences.keepsTablesWhole = true
        let restored = try fixture.openFile(bytes, named: "counts.txt", type: .plainText)
        defer { restored.stop() }
        try await open(restored)
        #expect(restored.textScale == 1.55 && restored.layoutID == PrintLayout.a4Duplex.id)
        #expect(restored.printFinish.breaks.keepsTablesWhole && restored.viewOptions.transition == .fade)
    }

    @Test(
        "beamer をテキストに読み直すとクラステーマが外れ、一時的なズームを戻しても記録を作らない",
        .timeLimit(.minutes(1)), arguments: [false, true])
    func reinterpretingBeamerDoesNotSaveTheme(pendingZoom: Bool) async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        fixture.preferences.themeID = "compact"
        let bytes = Data(#"\documentclass{beamer}\begin{document}\frame{Notes}\end{document}"#.utf8)
        let model = try fixture.openFile(bytes, named: "slides.tex", type: .surimonoLaTeX)
        defer { model.stop() }
        try await open(model)
        #expect(model.themeID == PrintThemeLibrary.slideStyleID)
        if pendingZoom {
            model.zoom = 1.5
            model.rememberedSettingsDidChange()
        }
        model.reopenAsText()
        if pendingZoom { model.zoom = 1 }
        #expect(model.themeID == "compact" && model.classStyle == nil)
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        try await waitUntil { !model.isRendering }
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        #expect(!model.hasSavedSettings && fixture.store.record(for: ContentHash.of(bytes).hex) == nil)
    }

    @Test(
        "ライブ入力を beamer に再判定すると組版前からスライド送りを使い、旧記録の明示指定は残る",
        arguments: [false, true])
    func reinterpretingLiveBeamer(legacyRecord: Bool) throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        fixture.preferences.setFormatDefault(.pageTurn, for: .latex, to: "fade")
        fixture.preferences.setFormatDefault(.keepHeadings, for: .latex, to: "false")
        fixture.preferences.setFormatDefault(.textSize, for: .latex, to: "137")
        fixture.preferences.setFormatDefault(.printLayout, for: .latex, to: PrintLayout.b5Single.id)
        let model = DocumentViewModel(
            data: Data("Notes".utf8), fileURL: nil, format: .plainText, preferences: fixture.preferences,
            library: fixture.library)
        defer { model.stop() }
        if legacyRecord {
            let json = Data(#"{"textScale":1,"layoutID":"a4Single"}"#.utf8)
            var record = try JSONDecoder().decode(DocumentSettings.self, from: json)
            record.printFinish = PrintFinish()
            record.view = model.viewOptions
            record.view?.transition = .wipe
            model.restoreClosedDocument(record)
        }
        model.replaceContent(
            Data(#"\documentclass{beamer}\begin{document}\frame{Notes}\end{document}"#.utf8), format: .latex)
        #expect(model.viewOptions.transition == (legacyRecord ? .wipe : .slide))
        #expect(model.printFinish.breaks.keepsHeadingsWithText == legacyRecord)
        #expect(model.textScale == (legacyRecord ? 1 : 1.37))
        #expect(model.layoutID == (legacyRecord ? PrintLayout.a4Single.id : PrintLayout.b5Single.id))
    }

    @Test("文書に適用されない設定や既定値は保存用の JSON に含めない")
    func rememberedSettingsProjection() throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let htmlBytes = Data("<p>Sample</p>".utf8)
        let url = try fixture.file(htmlBytes, named: "sample.html")
        let html = DocumentViewModel(
            data: htmlBytes, fileURL: url, format: .html, preferences: fixture.preferences,
            library: fixture.library, settingsStore: fixture.store)
        let pdf = fixture.model(pdf("PDF"))
        defer {
            html.stop()
            pdf.stop()
        }

        for model in [html, pdf] {
            model.zoom = 1.236
            model.isSmartRemovalEnabled = false
            model.smartRemovalKeptIDs = ["item-1"]
        }

        func record(_ model: DocumentViewModel) throws -> [String: Any] {
            let encoded = try JSONEncoder().encode(model.rememberedSettings)
            return try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        }

        let htmlRecord = try record(html)
        let pdfRecord = try record(pdf)
        #expect(htmlRecord["zoom"] as? Double == 1.24)
        #expect(pdfRecord["zoom"] as? Double == 1.24)
        #expect(htmlRecord["htmlPresentation"] != nil)
        let removed = try #require(htmlRecord["smartRemoval"] as? [String: Any])
        #expect(removed["isEnabled"] as? Bool == false)
        #expect(removed["keptIDs"] as? [String] == ["item-1"])
        #expect(pdfRecord["smartRemoval"] == nil)
        #expect(pdfRecord["htmlPresentation"] == nil)
        #expect(pdfRecord["themeID"] == nil)
        #expect(pdfRecord["textScale"] == nil)
        for saved in [htmlRecord, pdfRecord] {
            for key in [
                "windowSize", "typeface", "notes", "pageRange", "bookmarks", "contentsPanel", "binderStartsOnFront",
            ] {
                #expect(saved[key] == nil, "\(key) should be absent")
            }
        }
    }

    @Test("形式別の全体既定は別のキーで往復し、Org の旧記録と文書の保存値を保つ")
    func formatReadingPreferences() throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let defaults = fixture.suite.defaults
        let old = Data(#"{"sectionNumbers":{"all":{}},"title":false}"#.utf8)
        defaults.set(old, forKey: "orgReadingDefaults")
        let prefs = AppPreferences(defaults: defaults)
        prefs.formatReadingDefaults.set(.toggle(true), for: .preserveBreaks, format: .markdown)
        let reloaded = AppPreferences(defaults: defaults)
        #expect(reloaded.formatReadingDefaults == prefs.formatReadingDefaults)
        #expect(reloaded.orgReadingDefaults?.sectionNumbers == .all && reloaded.orgReadingDefaults?.title == false)
        #expect(defaults.data(forKey: "orgReadingDefaults") == old)
        let model = DocumentViewModel(
            data: Data("# Reading".utf8), fileURL: nil, format: .markdown, preferences: prefs,
            library: fixture.library, settingsStore: fixture.store)
        defer { model.stop() }
        let saved = DocumentSettings(formatReading: prefs.formatReadingDefaults)
        model.restoreClosedDocument(saved)
        #expect(model.rememberedSettings.formatReading == saved.formatReading)
        reloaded.formatReadingDefaults.set(.toggle(false), for: .preserveBreaks, format: .markdown)
        #expect(defaults.data(forKey: "formatReadingDefaults") == nil)
    }

    @Test("Org の全体既定は文書に保存せず、変更した項目だけを内容ハッシュから復元する", .timeLimit(.minutes(1)))
    func orgReadingPreferences() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        #expect(fixture.preferences.orgReadingDefaults == nil)
        fixture.preferences.orgReadingDefaults = .init(sectionNumbers: .all, tableOfContents: .off, scripts: .braces)
        let prefs = AppPreferences(defaults: fixture.suite.defaults)
        let source = Data("* A".utf8)
        let page = pdf("A", pages: 1)
        func open() async throws -> DocumentViewModel {
            let model = DocumentViewModel(
                data: source, fileURL: nil, format: .org, preferences: prefs, library: fixture.library,
                renderer: DocumentRenderer(paginate: { _ in PDFDocument(data: page)! }), settingsStore: fixture.store)
            try await self.open(model)
            return model
        }
        let first = try await open()
        #expect(first.renderSettings?.orgReading.defaults.sectionNumbers == .all)
        first.rememberedSettingsDidChange()
        first.flushPendingSettings()
        #expect(fixture.store.keys().isEmpty)

        var settings = first.orgReading
        settings.set(.off, for: .sectionNumbers, file: .init())
        settings.set(.notInContents, for: .tags, file: .init())
        settings.set(true, for: .planning, file: .init())
        settings.set(6, for: .headlineLevels, file: .init())
        first.orgDocumentReading = settings.document
        first.rememberedSettingsDidChange()
        first.flushPendingSettings()
        first.stop()
        #expect(
            fixture.store.record(for: ContentHash.of(source).hex)?.orgReading?.optionsLine
                == "#+OPTIONS: num:nil H:6 tags:not-in-toc p:t")

        let second = try await open()
        defer { second.stop() }
        #expect(second.renderSettings?.orgReading.document == settings.document)
        prefs.orgReadingDefaults = nil
        #expect(AppPreferences(defaults: fixture.suite.defaults).orgReadingDefaults == nil)
    }

    @Test("Org のパネルで変えると保存して組み直し、既定に戻すと継承して開いたまま全体設定に追従する", .timeLimit(.minutes(1)))
    func orgPanelEdits() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let data = Data("* One\nA_1".utf8)
        let key = ContentHash.of(data).hex
        let page = pdf("One", pages: 1)
        var output: [Bool] = []
        let model = DocumentViewModel(
            data: data, fileURL: try fixture.file(data, named: "one.org"), format: .org,
            preferences: fixture.preferences, library: fixture.library,
            renderer: DocumentRenderer(paginate: { request in
                if case .html(let html, _) = request.source { output.append(html.contains("A<sub>1</sub>")) }
                return PDFDocument(data: page)!
            }), settingsStore: fixture.store)
        let window = NSWindow(
            contentRect: NSRect(x: 40, y: 40, width: 900, height: 640),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer {
            window.close()
            model.stop()
        }
        window.contentView = NSHostingView(rootView: DocumentContent(model: model))
        window.orderBack(nil)
        try await waitUntil { model.orgFileInstructions != nil && model.contentHash != nil && !model.isRendering }
        model.isReadingPanelOpen = true
        #expect(model.showsReadingPanel)
        #expect(fixture.store.keys().isEmpty && output.last == false)
        model.setOrgValue(.all, for: .scripts)
        try await waitUntil {
            output.last == true && fixture.store.record(for: key)?.orgReading?.optionsLine == "#+OPTIONS: ^:t"
        }
        model.setOrgValue(.braces, for: .scripts)
        try await waitUntil { output.last == false && fixture.store.record(for: key)?.orgReading == nil }
        fixture.preferences.setOrgDefaults(.init(sectionNumbers: .off, tableOfContents: .off, scripts: .all))
        try await waitUntil { output.last == true && !model.isRendering }
        #expect(model.orgDocumentReading.changedCount == 0)
    }

    @Test("状態語の装飾を変えると表示中の紙面を組み直し、原稿で隠したタグは復元後も現れない", .timeLimit(.minutes(1)))
    func orgNotationEdits() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let data = Data("#+OPTIONS: tags:nil\n* TODO Fold the paper :privateTag:".utf8)
        let page = pdf("Fold", pages: 1)
        var styled: Bool?
        let model = DocumentViewModel(
            data: data, fileURL: try fixture.file(data, named: "fold.org"), format: .org,
            preferences: fixture.preferences, library: fixture.library,
            renderer: DocumentRenderer(paginate: { request in
                if case .html(let html, _) = request.source {
                    #expect(html.contains("TODO") && !html.contains("privateTag"))
                    styled = html.contains(#"class="org-todo">TODO"#)
                }
                return PDFDocument(data: page)!
            }), settingsStore: fixture.store)
        let window = NSWindow(
            contentRect: NSRect(x: 40, y: 40, width: 900, height: 640),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer {
            window.close()
            model.stop()
        }
        window.contentView = NSHostingView(rootView: DocumentContent(model: model))
        window.orderBack(nil)
        try await waitUntil { model.orgFileInstructions != nil && styled == true && !model.isRendering }
        #expect(!model.orgDocumentReading.allowsFileChanges)
        model.setOrgValue(false, for: .styleTodo)
        model.setOrgValue(false, for: .styleTags)
        try await waitUntil { styled == false && !model.isRendering }
        #expect(model.orgDocumentReading.changedCount == 2)
        #expect(model.orgDocumentReading.optionsLine == nil)
        let record = try JSONDecoder().decode(
            DocumentSettings.self, from: JSONEncoder().encode(model.rememberedSettings))
        model.resetOrgValues()
        try await waitUntil { styled == true && !model.isRendering }
        model.restoreClosedDocument(record)
        try await waitUntil { styled == false && !model.isRendering }
        model.makeOrgDefaults()
        #expect(fixture.preferences.orgReadingDefaults?.styleTags == false)
        model.resetOrgValues()
        #expect(model.orgDocumentReading.changedCount == 0)
        fixture.preferences.setOrgDefaults(.surimono)
        try await waitUntil { styled == true && !model.isRendering }
    }

    @Test("タスクと日時・印刷に含める内容の初期表示を原稿から決め、開閉は同じ窓だけで覚える", .timeLimit(.minutes(1)), arguments: [true, false])
    func orgPanelGroups(hasTasks: Bool) async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let source = "#+OPTIONS: p:t f:nil tasks:nil\n" + (hasTasks ? "* TODO [#B] One" : "* One")
        let page = pdf("One", pages: 1)
        func document() async throws -> DocumentViewModel {
            let model = DocumentViewModel(
                data: Data(source.utf8), fileURL: nil, format: .org, preferences: fixture.preferences,
                library: fixture.library, renderer: DocumentRenderer(paginate: { _ in PDFDocument(data: page)! }),
                settingsStore: fixture.store)
            try await open(model)
            return model
        }
        let model = try await document()
        defer { model.stop() }
        // AppKit-backed controls may omit their SwiftUI accessibility identifier. Measure the
        // actual rows at the panel width; a closed group contributes only its disclosure label.
        func panelHeight(_ subject: DocumentViewModel) -> CGFloat {
            let width = ReadingPanelMetrics.width - 24
            let rows = OrgReadingRows(model: subject, preferences: fixture.preferences)
                .frame(width: width).fixedSize(horizontal: false, vertical: true)
            return NSHostingController(rootView: rows).sizeThatFits(in: CGSize(width: width, height: 2_400)).height
        }
        #expect(model.orgGroupExpanded(.tasksAndDates) == hasTasks && !model.orgGroupExpanded(.printedContent))
        let initial = panelHeight(model)
        model.setOrgGroupExpanded(false, for: .tasksAndDates)
        let closed = panelHeight(model)
        model.setOrgGroupExpanded(true, for: .tasksAndDates)
        let tasksOpen = panelHeight(model)
        #expect(closed > 0 && tasksOpen > closed)
        #expect(initial == (hasTasks ? tasksOpen : closed))
        model.setOrgGroupExpanded(true, for: .printedContent)
        let bothOpen = panelHeight(model)
        #expect(bothOpen > tasksOpen)
        model.setOrgGroupExpanded(!hasTasks, for: .tasksAndDates)
        let reopened = panelHeight(model)
        #expect(hasTasks ? reopened < bothOpen : reopened == bothOpen)
        #expect(model.orgGroupExpanded(.tasksAndDates) != hasTasks && model.orgGroupExpanded(.printedContent))
        let next = try await document()
        defer { next.stop() }
        #expect(next.orgGroupExpanded(.tasksAndDates) == hasTasks && !next.orgGroupExpanded(.printedContent))
        #expect(panelHeight(next) == initial)
    }

    @Test("Org パネルはグループを開かずに外部指定の注記を一つだけ表示し、指定が消えると行を詰める")
    func orgPanelExternalSettingsNote() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let body = "* 本文"
        let page = pdf("本文", pages: 1)
        let model = DocumentViewModel(
            data: Data(body.utf8), fileURL: nil, format: .org, preferences: fixture.preferences,
            library: fixture.library,
            renderer: DocumentRenderer(paginate: { _ in PDFDocument(data: page)! }), settingsStore: fixture.store)
        defer { model.stop() }
        try await open(model)
        func height() -> CGFloat {
            let rows = VStack { OrgReadingRows(model: model, preferences: fixture.preferences) }
            return NSHostingView(rootView: rows.fixedSize()).fittingSize.height
        }
        func reload(_ lines: [String]) async throws -> CGFloat {
            model.replaceContent(Data((lines + [body]).joined(separator: "\n").utf8), format: .org)
            try await waitUntil { model.orgFileInstructions != nil && !model.isRendering }
            #expect(model.orgDocumentReading.changedCount == 0)
            return height()
        }
        let plain = height()
        let withNote = try await reload(["#+SETUPFILE: a.org"])
        #expect(withNote > plain)
        #expect(try await reload(["#+INCLUDE: b.org"]) == withNote)
        #expect(try await reload(["#+INCLUDE: b.org", "#+SETUPFILE: a.org"]) == withNote)
        #expect(try await reload([]) == plain)
    }

    @Test("Org の既定には変更した値だけを写し、上書きを切ってもファイルが指定しない項目は残る", .timeLimit(.minutes(1)))
    func promoteOrgChanges() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let page = pdf("One", pages: 1)
        let model = DocumentViewModel(
            data: Data("#+OPTIONS: toc:2 num:t\n* One".utf8), fileURL: nil, format: .org,
            preferences: fixture.preferences, library: fixture.library,
            renderer: DocumentRenderer(paginate: { _ in PDFDocument(data: page)! }), settingsStore: fixture.store)
        defer { model.stop() }
        try await open(model)
        let file = try #require(model.orgFileInstructions)
        model.setOrgValue(.levels(1), for: .tableOfContents)
        #expect(model.orgDocumentReading.changedCount == 0)
        model.enableOrgFileChanges()
        #expect(model.orgReading.fileOverrideCount(file: file) == 0)
        model.setOrgValue(.levels(1), for: .tableOfContents)
        model.setOrgValue(.off, for: .scripts)
        #expect(model.orgReading.fileOverrideCount(file: file) == 1)
        model.makeOrgDefaults()
        #expect(
            fixture.preferences.orgReadingDefaults
                == .init(sectionNumbers: .off, tableOfContents: .levels(1), scripts: .off))
        #expect(model.orgDocumentReading.changedCount == 2)
        model.setOrgValue(.levels(2), for: .tableOfContents)
        #expect(model.orgReading.fileOverrideCount(file: file) == 0)
        model.setOrgValue(.off, for: .tableOfContents)
        let lock = model.lockOrgFileInstructions()
        guard case .needsConfirmation(let approval) = lock else {
            Issue.record("ファイル指定の上書きを破棄する前に確認する")
            return
        }
        #expect(model.lockOrgFileInstructions(confirming: approval) == .finished)
        #expect(model.orgDocumentReading.optionsLine == "#+OPTIONS: ^:nil")
        #expect(
            !model.orgDocumentReading.allowsFileChanges
                && model.orgReading.resolve(.tableOfContents, file: file).value == .levels(2))
        model.resetOrgValues()
        #expect(model.orgDocumentReading == .init())
    }

    @Test(
        "上書きの破棄は確認した原稿世代・項目・保存値が一致したときだけ実行する", .timeLimit(.minutes(1)),
        arguments: [false, true])
    func orgDiscardAfterReload(initiallyLocksContents: Bool) async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let page = pdf("A")
        let initial = initiallyLocksContents ? "num:nil toc:nil" : "num:nil"
        let model = DocumentViewModel(
            data: Data("#+OPTIONS: \(initial)\n* A".utf8), fileURL: nil, format: .org,
            preferences: fixture.preferences, library: fixture.library,
            renderer: DocumentRenderer(paginate: { _ in PDFDocument(data: page)! }), settingsStore: fixture.store)
        defer { model.stop() }
        try await open(model)
        model.enableOrgFileChanges()
        model.setOrgValue(.all, for: .sectionNumbers)
        model.setOrgValue(.all, for: .tableOfContents)
        model.setOrgValue(.all, for: .scripts)
        func proposal(_ result: OrgFileLockResult) throws -> OrgDiscardConfirmation {
            let confirmation: OrgDiscardConfirmation? =
                if case .needsConfirmation(let approval) = result { approval } else { nil }
            return try #require(confirmation)
        }
        let first = try proposal(model.lockOrgFileInstructions())
        #expect(first.overrides.optionsLine == (initiallyLocksContents ? "#+OPTIONS: num:t toc:t" : "#+OPTIONS: num:t"))
        model.replaceContent(Data("#+OPTIONS: ^:nil\n* A".utf8), format: .org)
        #expect(model.lockOrgFileInstructions(confirming: first) == .awaitingInstructions)
        try await waitUntil { model.orgFileInstructions != nil }
        let second = try proposal(model.lockOrgFileInstructions(confirming: first))
        #expect(second.overrides.optionsLine == "#+OPTIONS: ^:t")
        #expect(model.orgDocumentReading.optionsLine == "#+OPTIONS: num:t toc:t ^:t")
        model.setOrgValue(.braces, for: .scripts)
        let third = try proposal(model.lockOrgFileInstructions(confirming: second))
        #expect(third.overrides.optionsLine == "#+OPTIONS: ^:{}")
        model.replaceContent(Data("#+OPTIONS: ^:t\n* A".utf8), format: .org)
        try await waitUntil { model.orgFileInstructions != nil }
        let fourth = try proposal(model.lockOrgFileInstructions(confirming: third))
        #expect(fourth.overrides == third.overrides && fourth != third)
        #expect(model.orgDocumentReading.allowsFileChanges)
        model.setOrgValue(.levels(2), for: .sectionNumbers)
        #expect(model.lockOrgFileInstructions(confirming: fourth) == .finished)
        #expect(!model.orgDocumentReading.allowsFileChanges)
        #expect(model.orgDocumentReading.optionsLine == "#+OPTIONS: num:2 toc:t")
    }

    @Test("Emacs の初期値を読み方の既定として保存し、リセットで保存値を消す")
    func orgDefaultsPersistence() {
        let emacs = OrgReadingDefaults.emacs
        #expect(emacs.sectionNumbers == .all && emacs.tableOfContents == .all && emacs.scripts == .all)
        #expect(
            emacs.headlineLevels == 3 && emacs.todo && emacs.tags == .all && emacs.title && emacs.author && emacs.date)
        #expect(!emacs.preserveBreaks && !emacs.planning && !emacs.priority && !emacs.clocks)
        #expect(emacs.drawers == .excluding(["LOGBOOK"]) && emacs.properties == .off && emacs.archived == .headline)
        #expect(emacs.emphasis && emacs.statistics && emacs.tables && emacs.fixedWidth && emacs.footnotes)
        #expect(emacs.tasks == .all && emacs.timestamps == .all && emacs.math == .render)
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let preferences = AppPreferences(defaults: suite.defaults)
        preferences.setOrgDefaults(emacs)
        #expect(AppPreferences(defaults: suite.defaults).orgReadingDefaults == emacs)
        preferences.setOrgDefaults(.surimono)
        #expect(AppPreferences(defaults: suite.defaults).orgReadingDefaults == nil)
    }

    @Test("縦書きの右から左へのページ送りと冊子の右とじは既定で、文書に保存した向きととじ側を優先する")
    func verticalReadingOrder() throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let model = DocumentViewModel(
            data: Data("本文".utf8), fileURL: nil, format: .org,
            preferences: fixture.preferences, library: fixture.library, settingsStore: fixture.store)
        model.layoutID = PrintLayout.a4BookletA5.id
        model.selectTheme("tategaki")
        #expect(model.viewOptions.direction == .rightToLeft)
        #expect(model.viewOptions.scrollAxis == .horizontal)
        #expect(model.layout.bookletBinding == .right)
        #expect(model.bookletBinding == nil)
        model.selectTheme("standard")
        #expect(model.viewOptions.direction == .leftToRight)
        var saved = model.rememberedSettings
        saved.bookletBinding = .left
        saved.themeID = "tategaki"
        model.restoreClosedDocument(saved)
        #expect(model.viewOptions.direction == .leftToRight)
        #expect(model.layout.bookletBinding == .left)
        model.selectTheme("standard")
        model.selectTheme("tategaki")
        #expect(model.viewOptions.direction == .leftToRight)
    }

    @Test(
        "LaTeXは文書クラスに合う既定スタイルで開き、明示的に選んだスタイルだけを記憶する", .timeLimit(.minutes(1)),
        arguments: [
            ("ctexart", "latex-plain-zh"), ("oblivoir", "latex-plain-ko"), ("article", "latex-article"),
            ("book", "latex-report"), ("report", "latex-report"),
            ("jsarticle", "latex-plain-ja"), ("ltjsreport", "latex-plain-ja"), ("ltjsbook", "latex-plain-ja"),
        ])
    func latexClassStyle(documentClass: String, expected: String) async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        fixture.preferences.themeID = "compact"
        let bytes = Data("\\documentclass{\(documentClass)}\\begin{document}Body\\end{document}".utf8)
        let page = pdf("Body", pages: 1)
        func makeModel(_ format: DocumentFormat) -> DocumentViewModel {
            DocumentViewModel(
                data: bytes, fileURL: nil, format: format, preferences: fixture.preferences,
                library: fixture.library,
                renderer: DocumentRenderer(paginate: { _ in try #require(PDFDocument(data: page)) }),
                settingsStore: fixture.store)
        }
        let original = makeModel(.latex)
        try await open(original)
        #expect(original.themeID == expected)
        original.rememberedSettingsDidChange()
        original.flushPendingSettings()
        #expect(fixture.store.keys().isEmpty)
        #expect(fixture.preferences.recentThemeIDs.isEmpty)
        original.selectTheme("latex-report" == expected ? "latex-article" : "latex-report")
        original.rememberedSettingsDidChange()
        original.flushPendingSettings()
        #expect(original.hasSavedSettings)
        original.stop()
        let restored = makeModel(.latex)
        defer { restored.stop() }
        try await open(restored)
        #expect(restored.themeID == original.themeID)
        // A clipboard document may reinterpret exactly the same bytes, and so encounter the same saved record.
        let markdown = makeModel(.markdown)
        defer { markdown.stop() }
        try await open(markdown)
        #expect(markdown.themeID == "compact")
        #expect(!markdown.availableThemes.contains { $0.id == original.themeID })
    }

    @Test("組み方は変更時だけ保存し、同一内容と同一場所から復元してリセットできる", .timeLimit(.minutes(1)))
    func latexComposition() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let bytes = Data(#"\documentclass{article}\begin{document}Body.\end{document}"#.utf8)
        let changed = bytes + Data("\n% edited".utf8)
        let file = try fixture.file(bytes, named: "main.tex")
        let page = pdf("Body.", pages: 1)
        func model(_ data: Data, url: URL) -> DocumentViewModel {
            DocumentViewModel(
                data: data, fileURL: url, format: .latex, preferences: fixture.preferences,
                library: fixture.library,
                renderer: DocumentRenderer(paginate: { _ in try #require(PDFDocument(data: page)) }),
                settingsStore: fixture.store)
        }
        let original = model(bytes, url: file)
        try await open(original)
        original.rememberedSettingsDidChange()
        original.flushPendingSettings()
        #expect(fixture.store.keys().isEmpty)
        original.selectComposition(.proof)
        original.rememberedSettingsDidChange()
        original.flushPendingSettings()
        original.stop()
        let copy = model(bytes, url: try fixture.file(bytes, named: "copy.tex"))
        try await open(copy)
        #expect(copy.latexComposition == .proof)
        copy.stop()
        try changed.write(to: file)
        let revised = model(changed, url: file)
        defer { revised.stop() }
        try await open(revised)
        #expect(revised.latexComposition == .proof)
        revised.resetDocumentSettings()
        #expect(revised.latexComposition == .document)
        #expect(revised.rememberedSettings.latexComposition == nil)
    }

    @Test("学会誌の判型で開き、用紙を選び直すとその選択を復元する", .timeLimit(.minutes(1)))
    func societyStock() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let bytes = Data(#"\documentclass{ieice}\begin{document}Body.\end{document}"#.utf8)
        let document = pdf("Body", pages: 1)
        func model() -> DocumentViewModel {
            DocumentViewModel(
                data: bytes, fileURL: nil, format: .latex, preferences: fixture.preferences, library: fixture.library,
                renderer: DocumentRenderer(paginate: { _ in try #require(PDFDocument(data: document)) }),
                settingsStore: fixture.store)
        }
        let initial = model()
        try await open(initial)
        #expect(initial.layout == .journalSingle)
        #expect(fixture.store.keys().isEmpty)
        initial.chooseCard(at: 0)
        #expect(initial.layout == .journalSingle)
        initial.chooseLayout(PrintLayout.b5Single.id)
        initial.rememberedSettingsDidChange()
        initial.flushPendingSettings()
        initial.stop()
        let restored = model()
        defer { restored.stop() }
        try await open(restored)
        #expect(restored.layout == .b5Single)
    }

    @Test("別ファイルの文書クラスを既定に使い、前置きだけを変えて読み直しても設定を保存しない", .timeLimit(.minutes(1)))
    func includedClassStyle() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let bytes = Data(#"\input{preamble}\begin{document}Body\end{document}"#.utf8)
        let main = try fixture.file(bytes, named: "main.tex")
        let preamble = try fixture.file(Data(#"\documentclass{ltjsarticle}"#.utf8), named: "preamble.tex")
        let page = pdf("Body", pages: 1)
        let renderer = DocumentRenderer(
            isSandboxed: { false }, paginate: { _ in try #require(PDFDocument(data: page)) })
        let model = DocumentViewModel(
            data: bytes, fileURL: main, format: .latex, preferences: fixture.preferences,
            library: fixture.library, renderer: renderer, settingsStore: fixture.store)
        defer { model.stop() }
        try await open(model)
        #expect(model.themeID == "latex-plain-ja")
        try Data(#"\documentclass{report}"#.utf8).write(to: preamble)
        model.reload()
        try await waitUntil { model.themeID == "latex-report" && !model.isRendering }
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        #expect(fixture.store.keys().isEmpty)
        #expect(fixture.preferences.recentThemeIDs.isEmpty)
    }

    @Test("LaTeX の既定の余白と柱は保存せず、明示した同じ数値と「なし」は開き直しても優先する", .timeLimit(.minutes(1)))
    func latexPageChoices() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        fixture.preferences.margin = 17
        let bytes = Data(
            #"\documentclass[a4paper]{article}\usepackage[margin=24mm]{geometry}\begin{document}Body\end{document}"#
                .utf8)
        let page = pdf("Body", pages: 1)
        func makeModel() -> DocumentViewModel {
            DocumentViewModel(
                data: bytes, fileURL: nil, format: .latex, preferences: fixture.preferences, library: fixture.library,
                renderer: DocumentRenderer(paginate: { _ in try #require(PDFDocument(data: page)) }),
                settingsStore: fixture.store)
        }

        let first = makeModel()
        try await open(first)
        #expect(first.usesDocumentMargins)
        #expect(first.usesDocumentFurniture)
        #expect(abs((first.result?.options.margins.top ?? 0) - 24) < 0.001)
        #expect(first.result?.furniture == .pageNumber)
        first.rememberedSettingsDidChange()
        first.flushPendingSettings()
        #expect(fixture.store.keys().isEmpty)

        first.selectTheme("standard")
        #expect(!first.usesDocumentMargins)
        #expect(!first.usesDocumentFurniture)
        first.selectTheme("latex-article")
        first.setMargins(17)
        first.chooseFurniture(.none)
        first.rememberedSettingsDidChange()
        first.flushPendingSettings()
        first.stop()

        let second = makeModel()
        defer { second.stop() }
        try await open(second)
        #expect(second.hasSavedSettings)
        #expect(!second.usesDocumentMargins)
        #expect(!second.usesDocumentFurniture)
        #expect(second.printOptions.margins == .uniform(17))
        #expect(second.printOptions.furniture.isEmpty)
        second.resetDocumentSettings()
        #expect(second.usesDocumentMargins)
        #expect(second.usesDocumentFurniture)
        #expect(fixture.store.keys().isEmpty)
        #expect(fixture.preferences.margin == 17)
    }

    @Test("前置きのフォルダーを許可すると余白とクラスが更新され、文書の設定は作られない", .timeLimit(.minutes(1)))
    func latexPageAfterFolderGrant() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let bytes = Data(#"\input{layout}\begin{document}Body\end{document}"#.utf8)
        let main = try fixture.file(bytes, named: "main.tex")
        _ = try fixture.file(
            // Same paper as the app prints on, so the document's margins apply exactly.
            Data(#"\documentclass[a4paper]{report}\usepackage[top=19mm,bottom=25mm]{geometry}"#.utf8),
            named: "layout.tex")
        let page = pdf("Body", pages: 1)
        let model = DocumentViewModel(
            data: bytes, fileURL: main, format: .latex, preferences: fixture.preferences, library: fixture.library,
            renderer: DocumentRenderer(isSandboxed: { true }, paginate: { _ in try #require(PDFDocument(data: page)) }),
            settingsStore: fixture.store)
        defer { model.stop() }
        try await open(model)
        #expect(model.themeID == "latex-article")
        model.useDocumentFolder(FolderAccess.Lease(url: fixture.directory, release: {}))
        model.render()
        try await waitUntil { !model.isRendering && model.themeID == "latex-report" }
        let margins = try #require(model.result?.options.margins)
        #expect(abs(margins.top - 19) < 0.001)
        #expect(abs(margins.bottom - 25) < 0.001)
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        #expect(fixture.store.keys().isEmpty)
    }

    @Test("設定セットは余白と柱を個別に切り替え、混合余白を文書指定と取り違えない")
    func latexPageSettingSet() throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let model = DocumentViewModel(
            data: Data(#"\documentclass{article}\begin{document}Body\end{document}"#.utf8), fileURL: nil,
            format: .latex, preferences: fixture.preferences, library: fixture.library, settingsStore: fixture.store)
        let documentSet = model.currentPrintSettingSet.keeping([.margins, .furniture])
        let raw = model.printOptions.margins
        model.setMargins(raw.top)
        model.chooseFurniture(.none)
        #expect(!model.matchesPrintSettingSet(documentSet))
        model.applyPrintSettingSet(documentSet.keeping([.furniture]))
        #expect(!model.usesDocumentMargins)
        #expect(model.usesDocumentFurniture)
        model.applyPrintSettingSet(documentSet)
        #expect(model.matchesPrintSettingSet(documentSet))
        #expect(MarginChoices(model: model, unit: .millimeters).selection == .document)

        var numeric = PrintOptions()
        numeric.margins = PageMargins(top: 10, left: 20, bottom: 30, right: 40)
        numeric.furniture = .name
        let set = PrintSettingSet(name: "Letterhead", settings: DocumentSettings(printOptions: numeric))
        model.applyPrintSettingSet(set)
        #expect(!model.usesDocumentMargins)
        #expect(!model.usesDocumentFurniture)
        #expect(model.printOptions.margins == numeric.margins)
        #expect(model.furnitureChoice == .name)
        #expect(MarginChoices(model: model, unit: .millimeters).selection == nil)
    }

    @Test("文書の指示は既定値とセットに重なり保存や最近使った記録を作らない", .timeLimit(.minutes(1)))
    func documentDirectivesDefaults() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        var options = PrintOptions()
        options.margins = .uniform(7)
        fixture.preferences.savePrintSettingSet(
            PrintSettingSet(
                name: "配布用",
                settings: DocumentSettings(
                    layoutID: PrintLayout.a4Single.id, textScale: 1.5, printOptions: options,
                    paperOrientation: .portrait)))
        let source = Data(
            "---\nsurimono:\n  set: 配布用\n  layout: A4BOOKLETA5\n  orientation: landscape\n  margins: 15mm\n  text-size: 115%\n---\n# Test"
                .utf8)
        let pageData = pdf("Test", pages: 1)
        let model = DocumentViewModel(
            data: source, fileURL: nil, format: .markdown, preferences: fixture.preferences,
            library: fixture.library, renderer: DocumentRenderer(paginate: { _ in PDFDocument(data: pageData)! }),
            settingsStore: fixture.store)
        defer { model.stop() }
        try await open(model)
        #expect(model.layoutID == "a4BookletA5")
        #expect(model.paperOrientation == .landscape)
        #expect(model.printOptions.margins == .uniform(15))
        #expect(model.textScale == 1.15)
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        #expect(fixture.store.keys().isEmpty)
        #expect(fixture.preferences.recentThemeIDs.isEmpty)
        model.setTextScale(1.75)
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        #expect(model.hasSavedSettings)
        model.resetDocumentSettings()
        #expect(model.textScale == 1.15)
        #expect(fixture.store.keys().isEmpty)
    }

    @Test("以前に 112.6% で保存したセットを前付けで当てた文書は、セットと一致し記録を作らない", .timeLimit(.minutes(1)))
    func oldFractionalSetThroughFrontMatter() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        fixture.preferences.savePrintSettingSet(
            PrintSettingSet(name: "Old", settings: DocumentSettings(textScale: 1.126)))
        let pageData = pdf("Old", pages: 1)
        let model = DocumentViewModel(
            data: Data("---\nsurimono:\n  set: Old\n---\n# Old set".utf8), fileURL: nil, format: .markdown,
            preferences: fixture.preferences, library: fixture.library,
            renderer: DocumentRenderer(paginate: { _ in PDFDocument(data: pageData)! }), settingsStore: fixture.store)
        defer { model.stop() }
        try await open(model)
        #expect(model.textScale == 1.13)
        #expect(model.activeSettingSet?.name == "Old")
        #expect(!model.isSettingSetChanged)
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        #expect(fixture.store.keys().isEmpty)
    }

    @Test("既定の 12.5 mm と 113% で開いた文書は、何も変えなければ保存しない", .timeLimit(.minutes(1)))
    func fineDefaultsAreNotAChange() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        fixture.preferences.margin = 12.5
        fixture.preferences.defaultTextScale = 1.13
        let pageData = pdf("Fine", pages: 1)
        let model = DocumentViewModel(
            data: Data("# Fine".utf8), fileURL: nil, format: .markdown, preferences: fixture.preferences,
            library: fixture.library, renderer: DocumentRenderer(paginate: { _ in PDFDocument(data: pageData)! }),
            settingsStore: fixture.store)
        defer { model.stop() }
        try await open(model)
        #expect(model.printOptions.margins == .uniform(12.5))
        #expect(model.textScale == 1.13)
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        #expect(fixture.store.keys().isEmpty)
    }

    @Test("文書に覚えた 12.5 mm と 113% は開き直しても同じ値で、戻すと既定に戻る", .timeLimit(.minutes(1)))
    func fineSettingsRoundTrip() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let source = Data("# Fine record".utf8)
        let pageData = pdf("Fine", pages: 1)
        func open() async throws -> DocumentViewModel {
            let model = DocumentViewModel(
                data: source, fileURL: nil, format: .markdown, preferences: fixture.preferences,
                library: fixture.library,
                renderer: DocumentRenderer(paginate: { _ in PDFDocument(data: pageData)! }),
                settingsStore: fixture.store)
            try await self.open(model)
            return model
        }
        let first = try await open()
        first.setMargins(12.5)
        first.setTextScale(1.13)
        first.rememberedSettingsDidChange()
        first.flushPendingSettings()
        first.stop()
        let record = try #require(fixture.store.record(for: ContentHash.of(source).hex))
        #expect(record.textScale == 1.13)
        #expect(record.printOptions?.margins == .uniform(12.5))

        let second = try await open()
        defer { second.stop() }
        #expect(second.printOptions.margins == .uniform(12.5))
        #expect(second.textScale == 1.13)
        #expect(second.hasSavedSettings)
        second.resetDocumentSettings()
        #expect(second.printOptions.margins == .uniform(15))
        #expect(second.textScale == 1)
    }

    @Test("文字の大きさは 1% 刻みのどの値も選べ、大きく・小さくは次の段階へ進む", .timeLimit(.minutes(1)))
    func textScaleBetweenSteps() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let model = DocumentViewModel(
            data: Data("# Steps".utf8), fileURL: nil, format: .markdown, preferences: fixture.preferences,
            library: fixture.library, settingsStore: fixture.store)
        defer { model.stop() }
        model.setTextScale(1.13)
        #expect(model.textScale == 1.13)
        model.increaseTextSize()
        #expect(model.textScale == 1.25)
        model.setTextScale(1.13)
        model.decreaseTextSize()
        #expect(model.textScale == 1.1)
        model.setTextScale(1.126)
        #expect(model.textScale == 1.13)
        model.setTextScale(2.5)
        #expect(model.textScale == 1.13)
    }

    @Test("保存済み設定は指示に優先し再読み込みでも利用者の変更を守る", .timeLimit(.minutes(1)))
    func documentDirectivesSaved() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let source = Data("---\nsurimono:\n  text-size: 115%\n---\n# Test".utf8)
        try fixture.store.save(DocumentSettings(textScale: 1.75), for: ContentHash.of(source).hex)
        let pageData = pdf("Test", pages: 1)
        let model = DocumentViewModel(
            data: source, fileURL: nil, format: .markdown, preferences: fixture.preferences,
            library: fixture.library, renderer: DocumentRenderer(paginate: { _ in PDFDocument(data: pageData)! }),
            settingsStore: fixture.store)
        defer { model.stop() }
        try await open(model)
        #expect(model.textScale == 1.75)
        model.replaceContent(Data("---\nsurimono:\n  text-size: 90%\n---\n# Changed".utf8), format: .markdown)
        #expect(model.textScale == 1.75)
    }

    @Test("操作していない文書だけ変更された指示を適用する", .timeLimit(.minutes(1)))
    func documentDirectivesReload() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let pageData = pdf("Test", pages: 1)
        let model = DocumentViewModel(
            data: Data("---\nsurimono:\n  text-size: 115%\n---\n# Test".utf8),
            fileURL: nil, format: .markdown, preferences: fixture.preferences,
            library: fixture.library, renderer: DocumentRenderer(paginate: { _ in PDFDocument(data: pageData)! }),
            settingsStore: fixture.store)
        defer { model.stop() }
        try await open(model)
        model.replaceContent(Data("---\nsurimono:\n  text-size: 90%\n---\n# Changed".utf8), format: .markdown)
        #expect(model.textScale == 0.9)
        try await waitUntil { !model.isRendering }
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        #expect(fixture.store.keys().isEmpty)
        model.setTextScale(1.5)
        model.replaceContent(Data("---\nsurimono:\n  text-size: 80%\n---\n# Changed again".utf8), format: .markdown)
        #expect(model.textScale == 1.5)
    }

    @Test("文書のスタイル指定はIDと英語名と日本語名を受け取り未知の値は飛ばす", arguments: ["ACADEMIC", "Academic", "論文"])
    func documentDirectiveStyle(_ style: String) throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let model = DocumentViewModel(
            data: Data("---\nsurimono:\n  style: \(style)\n  layout: unknown\n  set: absent\n---\n# Test".utf8),
            fileURL: nil, format: .markdown, preferences: fixture.preferences, library: fixture.library,
            settingsStore: fixture.store)
        defer { model.stop() }
        model.resetDocumentSettings()
        #expect(model.themeID == "academic")
        #expect(model.layoutID == fixture.preferences.layoutID)
        #expect(fixture.preferences.recentThemeIDs.isEmpty)
        #expect(fixture.store.keys().isEmpty)
    }

    @Test("文字サイズと用紙の向きの既定値は開くだけでは保存せず文書の操作を優先する", .timeLimit(.minutes(1)))
    func textAndOrientationDefaults() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        environment.preferences.defaultTextScale = 1.25
        environment.preferences.defaultPaperOrientation = .landscape
        let data = Data("# Viewer defaults".utf8)
        let pageData = pdf("Theme", pages: 1)
        func model() -> DocumentViewModel {
            DocumentViewModel(
                data: data, fileURL: nil, format: .markdown,
                preferences: environment.preferences, library: environment.library,
                renderer: DocumentRenderer(paginate: { _ in PDFDocument(data: pageData)! }),
                settingsStore: environment.store)
        }
        let first = model()
        defer { first.stop() }
        #expect(first.textScale == 1.25)
        #expect(first.paperOrientation == .landscape)
        environment.preferences.defaultTextScale = 1.5
        environment.preferences.defaultPaperOrientation = .portrait
        try await open(first)
        #expect(first.rememberedSettings.textScale == 1.25)
        #expect(first.rememberedSettings.paperOrientation == .landscape)
        first.rememberedSettingsDidChange()
        try await Task.sleep(for: .milliseconds(550))
        #expect(!first.hasSavedSettings)
        #expect(environment.store.keys().isEmpty)
        first.setTextScale(1.75)
        first.paperOrientation = .auto
        first.rememberedSettingsDidChange()
        try await waitUntil { first.hasSavedSettings }
        let reopened = model()
        defer { reopened.stop() }
        try await open(reopened)
        #expect(reopened.textScale == 1.75)
        #expect(reopened.paperOrientation == .auto)
        reopened.resetDocumentSettings()
        #expect(reopened.textScale == 1.5)
        #expect(reopened.paperOrientation == .portrait)
        reopened.rememberedSettingsDidChange()
        try await Task.sleep(for: .milliseconds(550))
        #expect(!reopened.hasSavedSettings)
        #expect(environment.store.keys().isEmpty)
    }

    @Test("新しい窓は最前面と帯の出し方の既定値を使い帯の場所を初期サイズに含める", .timeLimit(.minutes(1)))
    func openingWindowDefaults() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        environment.preferences.defaultAlwaysOnTop = true
        environment.preferences.defaultBandVisibility = .always
        let model = environment.model(pdf("Pinned"))
        defer { model.stop() }
        #expect(model.isAlwaysOnTop && model.isBandAlwaysVisible)
        #expect(model.loneCoverWidth == .onePage)
        let controller = MemoryDocumentWindowController(model: model, onClose: {})
        defer { controller.close() }
        let window = try #require(controller.window)
        try await open(model)
        model.sizeWindowToPaper(initialOnly: true)
        try await waitUntil { window.level == .floating }
        let unit = try #require(model.paperUnitSize)
        let paper = ViewerWindow.initialPaperSize(unit: unit, on: window.screen)
        let content = window.contentRect(forFrameRect: window.frame).size
        #expect(abs(content.height - paper.height - BandRoom.full(for: .split).total) <= 1)
        #expect(abs(content.width - paper.width) <= 1)
        environment.preferences.defaultAlwaysOnTop = false
        environment.preferences.defaultBandVisibility = .onHover
        #expect(model.isAlwaysOnTop && model.isBandAlwaysVisible)
        model.toggleAlwaysOnTop()
        model.rememberedSettingsDidChange()
        try await Task.sleep(for: .milliseconds(550))
        #expect(!model.hasSavedSettings)
        #expect(environment.store.keys().isEmpty)
    }

    @Test("表紙では窓を 1 ページ幅にし、めくると綴じ側の端を動かさずに見開きの幅へ広げ、自動の大きさは保存しない", .timeLimit(.minutes(1)))
    func coverWindowWidth() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let model = environment.model(pdf("Cover", pages: 6))
        defer { model.stop() }
        let controller = MemoryDocumentWindowController(model: model, onClose: {})
        defer { controller.close() }
        let window = try #require(controller.window)
        try await open(model)
        // A PDF of six portrait pages opens as a left-to-right book with its cover alone.
        #expect(model.viewOptions.layout == .spread && model.viewOptions.showsCoverAlone)
        model.sizeWindowToPaper(initialOnly: true)
        #expect(model.showsNarrowCover)
        func paperRatio() -> CGFloat {
            let content = window.contentRect(forFrameRect: window.frame).size
            return content.width / (content.height - BandRoom.full(for: .split).total)
        }
        let page: CGFloat = 595.0 / 842.0
        #expect(abs(paperRatio() - page) < 0.02)
        // Leave room on the left: a window at the edge of the screen is kept on it rather than at its right edge.
        // The window goes to the right edge of the screen, which leaves all the room there is: from the middle, a
        // small screen (some CI runners') had less than a page's width to the left, and the right edge moved.
        let visible = try #require(window.screen?.visibleFrame)
        window.setFrameTopLeftPoint(NSPoint(x: visible.maxX - window.frame.width, y: window.frame.maxY))
        let rightEdge = window.frame.maxX

        // Turn the paper itself, so that PDFKit's page change and the window's reaction to it are what move.
        try await waitUntil { model.paper.isConnected }
        model.paper.turnPage(forward: true)
        try await waitUntil { model.currentPageIndex == 1 && abs(paperRatio() - 2 * page) < 0.02 }
        #expect(!model.showsNarrowCover)
        #expect(abs(window.frame.maxX - rightEdge) <= 1)

        model.paper.turnPage(forward: false)
        try await waitUntil { model.currentPageIndex == 0 && abs(paperRatio() - page) < 0.02 }
        #expect(abs(window.frame.maxX - rightEdge) <= 1)
        try await Task.sleep(for: .milliseconds(550))
        #expect(!model.hasSavedSettings)
    }

    @Test("既定に戻すと現在の表示の既定値を使いウィンドウの固定状態は変えない", .timeLimit(.minutes(1)))
    func resetViewerDefaults() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let model = environment.model(pdf("Reset"))
        defer { model.stop() }
        try await open(model)
        environment.preferences.defaultReadingDirection = .rightToLeft
        environment.preferences.defaultScrollAxis = .vertical
        environment.preferences.defaultShowsCoverAlone = false
        model.isAlwaysOnTop = true
        model.bandVisibility = .always
        model.resetDocumentSettings()
        #expect(model.viewOptions.direction == .rightToLeft)
        #expect(model.viewOptions.scrollAxis == .vertical)
        #expect(!model.viewOptions.showsCoverAlone)
        #expect(model.isAlwaysOnTop && model.isBandAlwaysVisible)
        model.rememberedSettingsDidChange()
        try await Task.sleep(for: .milliseconds(550))
        #expect(environment.store.keys().isEmpty)
    }

    @Test("合本のHTMLを外で変更しても再読み込みまでは組版内容と保存の集合キーが一致する", .timeLimit(.minutes(1)))
    func binderHTMLSnapshot() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        try FileManager.default.createDirectory(at: environment.directory, withIntermediateDirectories: true)
        let htmlURL = environment.directory.appendingPathComponent("a.html")
        let pdfURL = environment.directory.appendingPathComponent("b.pdf")
        let before = "<p>Before</p>"
        let after = "<p>After</p>"
        let pdfData = pdf("PDF", pages: 1)
        try Data(before.utf8).write(to: htmlURL)
        try pdfData.write(to: pdfURL)
        var inputs: [String] = []
        let renderer = DocumentRenderer(paginate: { request in
            guard case .sandboxed(let html?, _, _) = request.source else {
                Issue.record("合本のHTMLは読み込み済み本文で組版する")
                return PDFDocument(data: pdfData)!
            }
            inputs.append(html)
            return PDFDocument(data: pdfData)!
        })
        let binder = BinderModel(urls: [htmlURL, pdfURL])
        let model = DocumentViewModel(
            data: Data(), fileURL: nil, format: .pdf,
            preferences: environment.preferences, library: environment.library, renderer: renderer,
            settingsStore: environment.store, binder: binder)
        defer { model.stop() }
        try await open(model)
        let originalKey = ContentHash.binderSet([.of(Data(before.utf8)), .of(pdfData)])
        let updatedKey = ContentHash.binderSet([.of(Data(after.utf8)), .of(pdfData)])
        #expect(model.contentHash == originalKey)
        #expect(inputs == [before])
        try Data(after.utf8).write(to: htmlURL)
        model.printOptions.marginsInMillimeters = 11
        model.render()
        try await waitUntil { !model.isRendering }
        model.rememberedSettingsDidChange()
        #expect(inputs == [before, before])
        #expect(model.contentHash == originalKey && binder.setHash == originalKey)
        try await waitUntil { environment.store.record(for: originalKey.hex)?.printOptions?.marginsInMillimeters == 11 }
        #expect(environment.store.record(for: updatedKey.hex) == nil)
        model.reload()
        try await waitUntil { !model.isRendering && model.contentHash == updatedKey }
        #expect(inputs == [before, before, after])
        #expect(binder.setHash == updatedKey)
        #expect(environment.store.record(for: updatedKey.hex)?.printOptions?.marginsInMillimeters == 11)
    }

    @Test("合本の並び順と表面開始を集合の鍵で保存し開き直して復元する", .timeLimit(.minutes(1)))
    func binderSettings() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let a = URL(fileURLWithPath: "/fixture/a.pdf")
        let b = URL(fileURLWithPath: "/fixture/b.pdf")
        let bytes = [a: pdf("A", pages: 1), b: pdf("B", pages: 2)]
        func makeModel() -> DocumentViewModel {
            DocumentViewModel(
                data: Data(), fileURL: nil, format: .pdf,
                preferences: environment.preferences, library: environment.library,
                settingsStore: environment.store,
                binder: BinderModel(urls: [a, b], read: { url, _ in bytes[url]! }))
        }
        let first = makeModel()
        defer { first.stop() }
        try await open(first)
        #expect(!first.hasSavedSettings)
        first.binder?.moveSelection(by: 1)
        first.binderStartsOnFront = true
        first.render()
        try await waitUntil { !first.isRendering }
        first.rememberedSettingsDidChange()
        first.stop()
        let key = try #require(first.contentHash)
        let saved = try #require(environment.store.record(for: key.hex))
        #expect(saved.binderOrder == [ContentHash.of(bytes[b]!).hex, ContentHash.of(bytes[a]!).hex])
        #expect(saved.binderStartsOnFront == true)
        let second = makeModel()
        defer { second.stop() }
        try await open(second)
        #expect(second.contentHash == key)
        #expect(second.binder?.urls == [b, a])
        #expect(second.binderStartsOnFront)
        #expect(second.renderSettings?.layout == .a4Single)
        // The fixture labels are PDF metadata; its pages intentionally contain no text.
        #expect(second.binder?.orderDigests == [ContentHash.of(bytes[b]!).hex, ContentHash.of(bytes[a]!).hex])
        #expect(second.result?.logicalDocument.pageCount == 3)
        second.resetDocumentSettings()
        #expect(second.binder?.urls == [a, b])
        #expect(!second.binderStartsOnFront)
        #expect(environment.store.keys().isEmpty)
    }

    @Test("冊子を覚えた文書を開き直すと、表示も刷り台も冊子のページで組む", .timeLimit(.minutes(1)))
    func rememberedBookletShowsOnScreenToo() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let data = pdf("Remembered booklet")
        let first = environment.model(data)
        try await open(first)
        first.layoutID = PrintLayout.a4BookletA5.id
        first.rememberedSettingsDidChange()
        first.stop()

        let reopened = environment.model(data)
        defer { reopened.stop() }
        try await open(reopened)
        #expect(reopened.mode == .view)
        #expect(reopened.layoutID == "a4BookletA5")
        #expect(reopened.renderSettings?.layout == .a4BookletA5)
        // The first pages are laid out before the record is read; DocumentContent lays them out again for the
        // restored settings, which this test does in its place.
        reopened.renderForChangedSettings()
        try await waitUntil { !reopened.isRendering }
        #expect(reopened.renderedSettings?.layout == .a4BookletA5)
        // The tray composes the same pages on first entry.
        reopened.enterPrintMode()
        #expect(reopened.renderSettings?.layout == .a4BookletA5)
        try await waitUntil { reopened.canOutput }
        #expect(reopened.printResult?.layout == .a4BookletA5)
    }

    @Test("新しい文書だけが表示の既定値を取り込み、保存した表示は優先する", .timeLimit(.minutes(1)))
    func newViewDefaults() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        environment.preferences.defaultViewLayout = .single
        environment.preferences.defaultPageTurn = .fade
        environment.preferences.defaultJoinsPages = false
        let data = pdf("View defaults")
        let first = environment.model(data)
        defer { first.stop() }
        // Defaults are captured at opening, even if pagination finishes after the preference changes.
        environment.preferences.defaultViewLayout = .spread
        environment.preferences.defaultPageTurn = .wipe
        environment.preferences.defaultJoinsPages = true
        try await open(first)
        #expect(first.viewOptions.layout == .single)
        #expect(first.viewOptions.transition == .fade)
        #expect(!first.viewOptions.joinsPages)
        #expect(!first.hasSavedSettings)
        first.setLayout(.spread)
        first.rememberedSettingsDidChange()
        try await waitUntil { first.hasSavedSettings }
        let reopened = environment.model(data)
        defer { reopened.stop() }
        try await open(reopened)
        #expect(reopened.viewOptions.layout == .spread)
        #expect(reopened.viewOptions.transition == .fade)
        #expect(!reopened.viewOptions.joinsPages)
        let fresh = environment.model(pdf("Fresh defaults"))
        defer { fresh.stop() }
        try await open(fresh)
        #expect(fresh.viewOptions.layout == .spread)
        #expect(fresh.viewOptions.transition == .wipe)
        #expect(fresh.viewOptions.joinsPages)
    }

    private func beamer(_ environment: Environment) -> DocumentViewModel {
        DocumentViewModel(
            data: Data(
                #"\documentclass{beamer}\begin{document}\frame{North gauge}\frame{South gauge}\end{document}"#.utf8),
            fileURL: nil, format: .latex, preferences: environment.preferences, library: environment.library,
            settingsStore: environment.store)
    }

    @Test("beamer のスライドを 1 枚ずつ見ている間は、帯に 1 枚・見開きの切り替えを出さない", .timeLimit(.minutes(1)))
    func beamerHidesSpreadToggle() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let model = beamer(environment)
        defer { model.stop() }
        model.start()
        try await waitUntil { model.result != nil && !model.isRendering }
        #expect(model.showsBeamerSlides)
        #expect(model.viewOptions.layout == .single)
        #expect(!BandLayout.Item.applicable(for: model).contains(.layout))
        // "…" still offers it: everything is there whatever the band shows.
        #expect(BandMenuContent(model: model).groups.flatMap(\.entries).contains { $0.id == .layout })
        // A spread chosen from the menu can still be undone from the band.
        model.setLayout(.spread)
        #expect(BandLayout.Item.applicable(for: model).contains(.layout))
    }

    @Test(
        "beamer の組版中に表示の型か読む向きだけを変えても、組版のあとの送り方はスライドのまま", .timeLimit(.minutes(1)),
        arguments: ["layout", "direction"])
    func beamerChangeDuringLayout(change: String) async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let model = beamer(environment)
        defer { model.stop() }
        model.start()
        // The first layout has started and cannot finish before this test yields the main actor.
        try #require(model.result == nil)
        if change == "layout" {
            model.setLayout(.spread)
        } else {
            model.updateViewOptions { $0.direction = .rightToLeft }
        }
        try await waitUntil { model.result != nil && !model.isRendering }
        try #require(model.slideDeck != nil)
        #expect(model.viewOptions.transition == .slide)
        if change == "layout" {
            #expect(model.viewOptions.layout == .spread)
        } else {
            #expect(model.viewOptions.direction == .rightToLeft)
        }
    }

    @Test("beamer でも文書に保存したスクロールで開く", .timeLimit(.minutes(1)))
    func beamerSavedScroll() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let first = beamer(environment)
        defer { first.stop() }
        try await open(first)
        #expect(first.viewOptions.transition == .slide)
        first.updateViewOptions { $0.transition = .scroll }
        first.rememberedSettingsDidChange()
        try await waitUntil { first.hasSavedSettings }
        let reopened = beamer(environment)
        defer { reopened.stop() }
        try await open(reopened)
        #expect(reopened.viewOptions.transition == .scroll)
    }

    @Test("beamer でもアプリの既定に選んだフェードで開く", .timeLimit(.minutes(1)))
    func beamerChosenDefault() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        environment.preferences.defaultPageTurn = .fade
        let model = beamer(environment)
        defer { model.stop() }
        #expect(model.viewOptions.transition == .fade)
        try await open(model)
        #expect(model.viewOptions.transition == .fade)
    }

    private func source(_ text: String, format: DocumentFormat, in environment: Environment) -> DocumentViewModel {
        DocumentViewModel(
            data: Data(text.utf8), fileURL: nil, format: format, preferences: environment.preferences,
            library: environment.library, settingsStore: environment.store)
    }

    @Test(
        "LaTeX の文書は組版の前からめくりで、組版中に表示の型か読む向きだけを変えても、組版のあとも開き直してもめくりで、変えた項目は残る",
        .timeLimit(.minutes(1)), arguments: ["layout", "direction"])
    func latexPageCurlDuringLayout(change: String) async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let text = #"\documentclass{article}\begin{document}\section{North}Gauge.\section{South}Gauge.\end{document}"#
        let model = source(text, format: .latex, in: environment)
        defer { model.stop() }
        #expect(model.viewOptions.transition == .pageCurl)
        model.start()
        // The first layout has started and cannot finish before this test yields the main actor.
        try #require(model.result == nil)
        if change == "layout" {
            model.setLayout(.spread)
        } else {
            model.updateViewOptions { $0.direction = .rightToLeft }
        }
        func keepsChange(_ options: ViewOptions?) -> Bool {
            change == "layout" ? options?.layout == .spread : options?.direction == .rightToLeft
        }
        try await waitUntil(pageTurnState(model, waitingFor: "the first layout and the hash")) {
            model.result != nil && !model.isRendering && model.contentHash != nil
        }
        try #require(model.slideDeck == nil)
        #expect(model.viewOptions.transition == .pageCurl)
        #expect(keepsChange(model.viewOptions))
        let hash = try #require(model.contentHash)
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        let record = try #require(environment.store.record(for: hash.hex))
        #expect(record.view?.transition == .pageCurl && record.transitionFollowsKind == .typeset)
        #expect(keepsChange(record.view))
        let reopened = source(text, format: .latex, in: environment)
        defer { reopened.stop() }
        try await open(reopened)
        #expect(reopened.viewOptions.transition == .pageCurl)
        #expect(keepsChange(reopened.viewOptions))
    }

    @Test("縦組みの文書クラスは右から左へ読み、めくりで開く", .timeLimit(.minutes(1)))
    func verticalLaTeXPageCurl() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let model = source(
            #"\documentclass{tarticle}\begin{document}\section{北}本文です。\end{document}"#, format: .latex,
            in: environment)
        defer { model.stop() }
        #expect(model.viewOptions.direction == .rightToLeft && model.viewOptions.transition == .pageCurl)
        try await open(model)
        #expect(model.viewOptions.direction == .rightToLeft && model.viewOptions.transition == .pageCurl)
    }

    /// What allowing the folder does after the panel (`allowFolderAccess`): the pages are made again from the files
    /// now readable, not from the ones laid out before.
    private func grantFolder(of model: DocumentViewModel, in environment: Environment) {
        model.useDocumentFolder(FolderAccess.Lease(url: environment.directory, release: {}))
        model.renderer.clearCache()
        model.render()
    }

    /// A deck whose class sits in an included file, which a sandboxed app reads only once the folder is allowed.
    private func deckBehindInput(_ environment: Environment, readable: Bool) throws -> DocumentViewModel {
        let bytes = Data(#"\input{deck}\begin{document}\frame{North}\frame{South}\end{document}"#.utf8)
        let main = try environment.file(bytes, named: "main.tex")
        _ = try environment.file(Data(#"\documentclass{beamer}"#.utf8), named: "deck.tex")
        // Real layout: a deck is laid out slide by slide, which a stand-in PDF of fixed pages cannot give.
        return DocumentViewModel(
            data: bytes, fileURL: main, format: .latex, preferences: environment.preferences,
            library: environment.library, renderer: DocumentRenderer(isSandboxed: { !readable }),
            settingsStore: environment.store)
    }

    @Test(
        "参照先のクラスがあとから読めて beamer と分かると、選んでいない送り方はスライドになり、変えた項目は開き直しても残る",
        .timeLimit(.minutes(1)), arguments: ["none", "layout", "direction"])
    func deckFoundLater(change: String) async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let model = try deckBehindInput(environment, readable: false)
        defer { model.stop() }
        #expect(model.viewOptions.transition == .pageCurl)
        model.start()
        try #require(model.result == nil)
        switch change {
        case "layout": model.setLayout(.spread)
        case "direction": model.updateViewOptions { $0.direction = .rightToLeft }
        default: break
        }
        func keepsChange(_ options: ViewOptions?) -> Bool {
            switch change {
            case "layout": options?.layout == .spread
            case "direction": options?.direction == .rightToLeft
            default: options?.layout == .single && options?.direction == .leftToRight
            }
        }
        try await waitUntil(pageTurnState(model, waitingFor: "the first layout and the hash")) {
            model.result != nil && !model.isRendering && model.contentHash != nil
        }
        // The class is not readable yet: an ordinary LaTeX document.
        #expect(model.viewOptions.transition == .pageCurl)
        grantFolder(of: model, in: environment)
        try await waitUntil(pageTurnState(model, waitingFor: "the deck's layout")) {
            !model.isRendering && model.slideDeck != nil
        }
        #expect(model.viewOptions.transition == .slide)
        #expect(keepsChange(model.viewOptions))
        let hash = try #require(model.contentHash)
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        let record = environment.store.record(for: hash.hex)
        if change == "none" {
            // Learning the class is no choice of the reader's: nothing is saved.
            #expect(record == nil)
        } else {
            #expect(record?.view?.transition == .slide && record?.transitionFollowsKind == .slides)
            #expect(keepsChange(record?.view))
        }
        let reopened = try deckBehindInput(environment, readable: true)
        defer { reopened.stop() }
        try await open(reopened)
        #expect(reopened.viewOptions.transition == .slide)
        #expect(keepsChange(reopened.viewOptions))
    }

    @Test("beamer と分かる前に表示の型だけを変えて保存し、前置きが読める状態で開き直すと、スライドになり表示の型は残る", .timeLimit(.minutes(1)))
    func savedBeforeDeckFoundReopensAsDeck() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let model = try deckBehindInput(environment, readable: false)
        defer { model.stop() }
        try await open(model)
        model.setLayout(.spread)
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        let hash = try #require(model.contentHash)
        let record = try #require(environment.store.record(for: hash.hex))
        #expect(record.view?.transition == .pageCurl && record.transitionFollowsKind == .typeset)
        let reopened = try deckBehindInput(environment, readable: true)
        defer { reopened.stop() }
        try await open(reopened)
        #expect(reopened.viewOptions.transition == .slide)
        #expect(reopened.viewOptions.layout == .spread)
    }

    @Test(
        "既定に戻したあと beamer と分かってから取り消すと、変えた項目は戻り、選んでいない送り方はスライド、選んだフェードはフェードのまま",
        .timeLimit(.minutes(1)), arguments: [false, true])
    func undoResetAfterDeckFound(choosesFade: Bool) async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let model = try deckBehindInput(environment, readable: false)
        defer { model.stop() }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 600), styleMask: [.titled], backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        model.window = window
        let undo = try #require(window.undoManager)
        undo.groupsByEvent = false
        try await open(model)
        model.setLayout(.spread)
        if choosesFade { model.updateViewOptions { $0.transition = .fade } }
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        let hash = try #require(model.contentHash)
        #expect(environment.store.record(for: hash.hex)?.transitionFollowsKind == (choosesFade ? nil : .typeset))
        undo.beginUndoGrouping()
        model.resetDocumentSettings()
        undo.endUndoGrouping()
        #expect(model.viewOptions.layout == .single && model.viewOptions.transition == .pageCurl)
        grantFolder(of: model, in: environment)
        try await waitUntil(pageTurnState(model, waitingFor: "the deck's layout")) {
            !model.isRendering && model.slideDeck != nil
        }
        #expect(model.viewOptions.transition == .slide)
        let restored: ViewOptions.Transition = choosesFade ? .fade : .slide
        undo.undo()
        #expect(model.viewOptions.layout == .spread && model.viewOptions.transition == restored)
        undo.redo()
        #expect(model.viewOptions.layout == .single && model.viewOptions.transition == .slide)
        undo.undo()
        #expect(model.viewOptions.layout == .spread && model.viewOptions.transition == restored)
        model.flushPendingSettings()
        let record = try #require(environment.store.record(for: hash.hex))
        #expect(record.view?.layout == .spread && record.view?.transition == restored)
        #expect(record.transitionFollowsKind == (choosesFade ? nil : .slides))
        let reopened = try deckBehindInput(environment, readable: true)
        defer { reopened.stop() }
        try await open(reopened)
        #expect(reopened.viewOptions.layout == .spread && reopened.viewOptions.transition == restored)
        withExtendedLifetime(window) {}
    }

    @Test("参照先のクラスがあとから読めても、自分で選んだ送り方は変わらず、開き直しても残る", .timeLimit(.minutes(1)))
    func chosenPageTurnSurvivesDeckFoundLater() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let model = try deckBehindInput(environment, readable: false)
        defer { model.stop() }
        model.start()
        try #require(model.result == nil)
        model.updateViewOptions { $0.transition = .fade }
        try await waitUntil(pageTurnState(model, waitingFor: "the first layout and the hash")) {
            model.result != nil && !model.isRendering && model.contentHash != nil
        }
        grantFolder(of: model, in: environment)
        try await waitUntil(pageTurnState(model, waitingFor: "the deck's layout")) {
            !model.isRendering && model.slideDeck != nil
        }
        #expect(model.viewOptions.transition == .fade)
        let hash = try #require(model.contentHash)
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        let record = try #require(environment.store.record(for: hash.hex))
        #expect(record.view?.transition == .fade && record.transitionFollowsKind == nil)
        let reopened = try deckBehindInput(environment, readable: true)
        defer { reopened.stop() }
        try await open(reopened)
        #expect(reopened.viewOptions.transition == .fade)
    }

    @Test("何も選んでいなければ LaTeX はめくり、beamer はスライド、Markdown はスクロールで開く", .timeLimit(.minutes(1)))
    func pageTurnByFormat() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let latex = source(
            #"\documentclass{article}\begin{document}\section{North}Gauge.\end{document}"#, format: .latex,
            in: environment)
        let deck = beamer(environment)
        let markdown = source("# North\n\nGauge.\n", format: .markdown, in: environment)
        defer {
            latex.stop()
            deck.stop()
            markdown.stop()
        }
        for model in [latex, deck, markdown] { try await open(model) }
        #expect(latex.viewOptions.transition == .pageCurl && latex.viewOptions.layout == .single)
        #expect(deck.viewOptions.transition == .slide)
        #expect(markdown.viewOptions.transition == .scroll)
    }

    @Test("用紙の向きは操作したときだけ保存して復元し既定に戻すと自動になる", .timeLimit(.minutes(1)))
    func paperOrientationPersistence() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let data = pdf("Orientation")
        let first = environment.model(data)
        defer { first.stop() }
        try await open(first)
        #expect(first.paperOrientation == .auto)
        first.rememberedSettingsDidChange()
        #expect(environment.store.keys().isEmpty)
        first.paperOrientation = .landscape
        first.enterPrintMode()
        first.render()
        try await waitUntil { !first.isRendering }
        #expect(first.canOutput)
        #expect(first.printTray?.layout.landscapeContent == true)
        first.rememberedSettingsDidChange()
        try await waitUntil { first.hasSavedSettings }
        first.stop()
        let reopened = environment.model(data)
        defer { reopened.stop() }
        try await open(reopened)
        #expect(reopened.paperOrientation == .landscape)
        reopened.resetDocumentSettings()
        #expect(reopened.paperOrientation == .auto)
        #expect(environment.store.keys().isEmpty)
    }

    @Test("書体を替えると組版と保存設定が変わり、最近使ったスタイルには加わらない", .timeLimit(.minutes(1)))
    func typefaceChange() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let data = Data("Typeface 本文".utf8)
        var embedded: [Bool] = []
        let model = DocumentViewModel(
            data: data, fileURL: nil, format: .markdown, preferences: fixture.preferences, library: fixture.library,
            renderer: DocumentRenderer(paginate: { request in
                if case .html(let html, _) = request.source { embedded.append(html.contains("data:font/otf;base64,")) }
                return PDFDocument(data: self.pdf("Page"))!
            }), settingsStore: fixture.store)
        defer { model.stop() }
        try await open(model)
        #expect(embedded.last == false)
        #expect(model.typeface == .style && !model.hasSavedSettings)
        model.setTypeface(.latex)
        model.renderForChangedSettings()
        model.rememberedSettingsDidChange()
        try await waitUntil { !model.isRendering && model.hasSavedSettings && embedded.last == true }
        try await waitUntil { fixture.store.record(for: ContentHash.of(data).hex)?.typeface == .latex }
        #expect(fixture.preferences.recentThemeIDs.isEmpty)
    }

    @Test("既定の書体は新しい文書に使い、書体を含まない古い記録はスタイルのまま開く")
    func legacyTypeface() throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        fixture.preferences.defaultTypeface = .latex
        let model = DocumentViewModel(
            data: Data(), fileURL: nil, format: .org, preferences: fixture.preferences,
            library: fixture.library, settingsStore: fixture.store)
        #expect(model.typeface == .latex)
        model.restoreClosedDocument(DocumentSettings(textScale: 1.25))
        #expect(model.typeface == .style)
        #expect(model.textScale == 1.25)
    }

    @Test("画面から決めた最初の紙幅は、整数に丸めた紙の高さで再組版しても変わらない")
    func initialPaperWidthAtFractionalScreenFit() {
        let size = ViewerWindow.initialPaperSize(
            unit: CGSize(width: 595, height: 842), visible: CGSize(width: 1440, height: 934))
        #expect(size == CGSize(width: 567, height: 803))
    }

    @Test("文字の大きさを内容ごとに保存して復元し、既定に戻すと消える", .timeLimit(.minutes(1)))
    func textScalePersistence() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let data = Data("# Text scale fixture".utf8)
        func model(_ content: Data) -> DocumentViewModel {
            DocumentViewModel(
                data: content, fileURL: nil, format: .markdown, preferences: environment.preferences,
                library: environment.library,
                renderer: DocumentRenderer(paginate: { _ in PDFDocument(data: self.pdf("Text"))! }),
                settingsStore: environment.store)
        }
        let first = model(data)
        try await open(first)
        #expect(first.textScale == 1)
        first.rememberedSettingsDidChange()
        #expect(environment.store.keys().isEmpty)
        let window = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 600, height: 848),
            styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        first.window = window
        first.sizeWindowToPaper()
        let originalFrame = window.frame
        first.setTextScale(1.5)
        first.render()
        try await waitUntil { !first.isRendering }
        first.sizeWindowToPaper()
        #expect(
            window.frame == originalFrame,
            "screen=\(String(describing: window.screen?.visibleFrame)), unit=\(String(describing: first.paperUnitSize)), band=\(first.bandInset)"
        )
        #expect(first.renderSettings?.textScale == 1.5)
        #expect(first.styleName.hasSuffix(" · 150%"))
        first.rememberedSettingsDidChange()
        try await waitUntil { first.hasSavedSettings }
        first.stop()
        #expect(environment.store.record(for: ContentHash.of(data).hex)?.textScale == 1.5)

        let reopened = model(data)
        try await open(reopened)
        #expect(reopened.textScale == 1.5)
        reopened.stop()
        let other = model(Data("Different content".utf8))
        try await open(other)
        #expect(other.textScale == 1)
        other.stop()
        reopened.resetDocumentSettings()
        #expect(reopened.textScale == 1)
        reopened.rememberedSettingsDidChange()
        reopened.stop()
        #expect(environment.store.keys().isEmpty)
    }

    @Test("テーマのない文書では文字の大きさの操作を無視する", .timeLimit(.minutes(1)))
    func textScaleIgnoresPDF() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let model = environment.model(pdf("PDF"))
        try await open(model)
        model.setTextScale(1.5)
        model.increaseTextSize()
        model.decreaseTextSize()
        model.resetTextSize()
        #expect(model.textScale == 1)
        #expect(model.rememberedSettings.textScale == nil)
        model.stop()
        #expect(environment.store.keys().isEmpty)
    }

    @Test("何も変えずに閉じた文書の設定は保存しない", .timeLimit(.minutes(1)))
    func untouchedDocumentIsNotSaved() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let model = environment.model(pdf("a"))
        try await open(model)
        model.rememberedSettingsDidChange()
        model.stop()
        #expect(environment.store.keys().isEmpty)
        #expect(!model.hasSavedSettings)
    }

    @Test("変えた設定は内容のハッシュで保存し、名前の違うコピーでも知らせずに戻す", .timeLimit(.minutes(1)))
    func restoresSettingsByContent() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let data = pdf("a")
        // Real files keep the missing-file notice from obscuring whether restoration stays silent.
        try FileManager.default.createDirectory(at: environment.directory, withIntermediateDirectories: true)
        let original = environment.directory.appending(path: "README.pdf")
        let renamed = environment.directory.appending(path: "README のコピー.pdf")
        try data.write(to: original)
        try data.write(to: renamed)
        let first = environment.model(data, url: original)
        try await open(first)
        first.setLayout(.single)
        first.viewOptions.direction = .rightToLeft
        first.layoutID = PrintLayout.a3BookletA4.id
        first.rememberedSettingsDidChange()
        first.stop()
        #expect(environment.store.keys() == [ContentHash.of(data).hex])

        let copy = environment.model(data, url: renamed)
        try await open(copy)
        #expect(copy.viewOptions.layout == .single)
        #expect(copy.viewOptions.direction == .rightToLeft)
        #expect(copy.layoutID == PrintLayout.a3BookletA4.id)
        #expect(copy.hasSavedSettings)
        #expect(copy.toast == nil)
        copy.stop()
    }

    @Test("閉じている間に編集したファイルは同じ場所から設定としおりを戻し、新しい内容の記録を作る", .timeLimit(.minutes(1)))
    func restoresSettingsByLocation() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let original = pdf("Before", pages: 4)
        let url = try environment.file(original, named: "draft.pdf")
        let first = environment.model(original, url: environment.directory.appendingPathComponent("./draft.pdf"))
        try await open(first)
        first.setLayout(.single)
        first.layoutID = PrintLayout.a4BookletA5.id
        first.toggleBookmark(page: 3, visiblePages: [3])
        first.rememberedSettingsDidChange()
        first.stop()

        let edited = pdf("After", pages: 2)
        try edited.write(to: url)
        let reopened = environment.model(edited, url: url)
        defer { reopened.stop() }
        try await open(reopened)
        #expect(reopened.hasSavedSettings)
        #expect(reopened.toast == nil)
        #expect(reopened.viewOptions.layout == .single)
        #expect(reopened.layoutID == PrintLayout.a4BookletA5.id)
        #expect(reopened.bookmarkPages == [1])
        let key = ContentHash.of(edited)
        let migrated = try #require(environment.store.record(for: key.hex))
        #expect(migrated == environment.store.record(for: ContentHash.of(original).hex))
        #expect(environment.locations.record(for: ContentHash.of(Data(url.standardizedFileURL.path.utf8)).hex) == key)
    }

    @Test("別の場所で内容も異なる同名ファイルには設定を引き継がない", .timeLimit(.minutes(1)))
    func unrelatedLocation() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let shared = try await sharedRecord(environment)
        shared.first.stop()
        let other = pdf("Other")
        let url = try environment.file(other, named: "elsewhere/doc.pdf")
        let model = environment.model(other, url: url)
        defer { model.stop() }
        try await open(model)
        #expect(!model.hasSavedSettings)
        #expect(model.viewOptions.layout == .spread)
        #expect(environment.locations.keys().count == 1)
    }

    @Test("別々の場所で共有した記録は片方を閉じて編集した後ももう片方の場所から戻る", .timeLimit(.minutes(1)))
    func sharedLocationsSurviveEditing() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let shared = try await sharedRecord(environment)
        shared.first.stop()
        let copy = environment.model(shared.data, url: shared.copyURL)
        try await open(copy)
        #expect(copy.hasSavedSettings)
        copy.stop()

        for (index, url) in [shared.firstURL, shared.copyURL].enumerated() {
            let edited = pdf("Edit \(index)")
            try edited.write(to: url)
            let reopened = environment.model(edited, url: url)
            try await open(reopened)
            #expect(reopened.hasSavedSettings)
            #expect(reopened.viewOptions.layout == .single)
            #expect(environment.store.record(for: ContentHash.of(edited).hex)?.view?.layout == .single)
            reopened.stop()
        }
    }

    @Test("内容の記録は場所の記録より先に使い、その場所を新しい内容へ向ける", .timeLimit(.minutes(1)))
    func contentTakesPrecedence() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let shared = try await sharedRecord(environment)
        shared.first.stop()
        let replacement = pdf("Replacement")
        let hash = ContentHash.of(replacement)
        try environment.store.save(DocumentSettings(zoom: 1.75), for: hash.hex)
        try replacement.write(to: shared.firstURL)
        let model = environment.model(replacement, url: shared.firstURL)
        defer { model.stop() }
        try await open(model)
        #expect(model.zoom == 1.75)
        let key = ContentHash.of(Data(shared.firstURL.standardizedFileURL.path.utf8)).hex
        #expect(environment.locations.record(for: key) == hash)
    }

    @Test("場所の索引と設定のファイル名・本文に元のパスを保存しない", .timeLimit(.minutes(1)))
    func storesOnlyHashedLocation() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let bytes = pdf("Document")
        let url = try environment.file(bytes, named: "private-folder/private-filename.pdf")
        let model = environment.model(bytes, url: url)
        try await open(model)
        model.zoom = 2
        model.rememberedSettingsDidChange()
        model.stop()

        let locations = environment.locations.directory
        let key = ContentHash.of(Data(url.standardizedFileURL.path.utf8)).hex
        let names = try FileManager.default.contentsOfDirectory(atPath: locations.path)
        #expect(names == [key + ".json"])
        let entry = try Data(contentsOf: locations.appendingPathComponent(key + ".json"))
        #expect(try JSONDecoder().decode(String.self, from: entry) == ContentHash.of(bytes).hex)
        for file in try FileManager.default.contentsOfDirectory(
            at: environment.store.directory, includingPropertiesForKeys: nil)
        {
            #expect(file.lastPathComponent == ContentHash.of(bytes).hex + ".json")
            let json = try String(contentsOf: file, encoding: .utf8)
            #expect(!json.contains("private-folder") && !json.contains("private-filename"))
        }
    }

    @Test("メモリ文書は場所を記録せず、異なる内容は知らせを出さずに既定値で開く", .timeLimit(.minutes(1)))
    func differentContentOpensWithDefaults() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let first = environment.model(pdf("a"))
        try await open(first)
        first.setLayout(.single)
        first.rememberedSettingsDidChange()
        first.stop()

        let edited = environment.model(pdf("b"))
        try await open(edited)
        #expect(edited.viewOptions.layout == .spread)
        #expect(!edited.hasSavedSettings)
        #expect(edited.toast == nil)
        edited.stop()
        #expect(environment.locations.keys().isEmpty)
    }

    @Test("既定に戻すと保存を消し、表示と印刷の設定を既定値にする", .timeLimit(.minutes(1)))
    func resetRemovesSavedSettings() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let data = pdf("a")
        let url = try environment.file(data, named: "reset.pdf")
        let model = environment.model(data, url: url)
        try await open(model)
        model.setLayout(.single)
        model.layoutID = PrintLayout.a4BookletA5.id
        model.printOptions.furniture = .pageNumber
        model.rememberedSettingsDidChange()
        try await waitUntil { model.hasSavedSettings }
        #expect(environment.locations.keys().count == 1)
        model.resetDocumentSettings()
        #expect(environment.locations.keys().isEmpty)
        #expect(environment.store.keys().isEmpty)
        #expect(model.viewOptions.layout == .spread)
        #expect(model.layoutID == PrintLayout.a4Single.id)
        #expect(!model.printOptions.showsPageNumbers)
        #expect(!model.hasSavedSettings)
        model.rememberedSettingsDidChange()
        model.stop()
        #expect(environment.store.keys().isEmpty)
    }

    @Test("設定を既定に戻してもしおりだけを同じ内容の記録に残す", .timeLimit(.minutes(1)))
    func resetKeepsOnlyBookmarks() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let data = pdf("Bookmarks")
        let url = try fixture.file(data, named: "bookmark.pdf")
        let model = fixture.model(data, url: url)
        defer { model.stop() }
        try await open(model)
        model.toggleBookmark(page: 1, visiblePages: [1])
        model.zoom = 1.75
        model.rememberedSettingsDidChange()
        model.flushPendingSettings()
        #expect(fixture.locations.keys().count == 1)

        model.resetDocumentSettings()

        let record = try #require(fixture.store.record(for: ContentHash.of(data).hex))
        #expect(fixture.locations.keys().isEmpty)
        #expect(model.bookmarkPages == [1])
        #expect(record == DocumentSettings(bookmarks: model.bookmarks))
    }

    @Test("開いている間にファイルが変わったら、表示中の設定を新しいハッシュへ引き継ぐ", .timeLimit(.minutes(1)))
    func carriesSettingsToEditedContent() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        try FileManager.default.createDirectory(at: environment.directory, withIntermediateDirectories: true)
        let url = environment.directory.appendingPathComponent("doc.pdf")
        let original = pdf("a")
        try original.write(to: url)
        let model = environment.model(original, url: url)
        try await open(model)
        model.setLayout(.single)
        model.rememberedSettingsDidChange()
        try await waitUntil { model.hasSavedSettings }

        let edited = pdf("b")
        try edited.write(to: url)
        model.reload()
        try await waitUntil { model.contentHash == ContentHash.of(edited) }
        try await waitUntil { environment.store.record(for: ContentHash.of(edited).hex) != nil }
        #expect(environment.store.record(for: ContentHash.of(edited).hex)?.view?.layout == .single)
        model.stop()
    }

    @Test("開いたまま 3 回書き換えた文書の記録は最新のハッシュの 1 件だけで、ほかの文書の記録には触れない", .timeLimit(.minutes(1)))
    func editedDocumentLeavesOneRecord() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        try FileManager.default.createDirectory(at: environment.directory, withIntermediateDirectories: true)
        let otherKey = ContentHash.of(pdf("other")).hex
        let other = DocumentSettings(textScale: 1.5)
        try environment.store.save(other, for: otherKey)
        let url = environment.directory.appendingPathComponent("doc.pdf")
        let original = pdf("a")
        try original.write(to: url)
        let model = environment.model(original, url: url)
        try await open(model)
        model.setLayout(.single)
        model.rememberedSettingsDidChange()
        try await waitUntil { model.hasSavedSettings }

        // The fixture's bytes differ from one call to the next, so each edit is made once and kept.
        let edits = [pdf("b"), pdf("c"), pdf("d")]
        for edited in edits {
            try edited.write(to: url)
            model.reload()
            try await waitUntil { model.contentHash == ContentHash.of(edited) }
            // Asked without reading the record: a read is a use by someone else, which makes the window keep it.
            try await waitUntil { environment.store.token(for: ContentHash.of(edited).hex) != nil }
        }
        model.stop()
        let newest = ContentHash.of(edits[2]).hex
        #expect(Set(environment.store.keys()) == [newest, otherKey])
        #expect(environment.store.record(for: newest)?.view?.layout == .single)
        #expect(environment.store.record(for: otherKey) == other)
    }

    /// Two files with the same content in different places; the first window creates their shared record.
    private func sharedRecord(_ environment: Environment) async throws -> (
        first: DocumentViewModel, firstURL: URL, copyURL: URL, data: Data
    ) {
        try FileManager.default.createDirectory(at: environment.directory, withIntermediateDirectories: true)
        let data = pdf("a")
        let firstURL = environment.directory.appendingPathComponent("doc.pdf")
        let copyURL = environment.directory.appendingPathComponent("copy.pdf")
        try data.write(to: firstURL)
        try data.write(to: copyURL)
        let first = environment.model(data, url: firstURL)
        try await open(first)
        first.setLayout(.single)
        first.rememberedSettingsDidChange()
        try await waitUntil { first.hasSavedSettings }
        return (first, firstURL, copyURL, data)
    }

    private func edit(_ model: DocumentViewModel, at url: URL, in environment: Environment) async throws -> String {
        let edited = pdf("b")
        try edited.write(to: url)
        model.reload()
        let key = ContentHash.of(edited).hex
        try await waitUntil { model.contentHash?.hex == key && environment.store.token(for: key) != nil }
        return key
    }

    @Test("同じ内容の別のファイルが記録を読んで開いたあとは、元の窓の文書が書き換えられてもその記録を消さない", .timeLimit(.minutes(1)))
    func recordRestoredByAnotherWindowSurvives() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let shared = try await sharedRecord(environment)
        let copy = environment.model(shared.data, url: shared.copyURL)
        try await open(copy)
        #expect(copy.viewOptions.layout == .single)
        copy.stop()

        let newKey = try await edit(shared.first, at: shared.firstURL, in: environment)
        shared.first.stop()
        let oldKey = ContentHash.of(shared.data).hex
        #expect(Set(environment.store.keys()) == [oldKey, newKey])
        #expect(environment.store.record(for: oldKey)?.view?.layout == .single)
    }

    @Test("同じ内容の別のファイルの窓が設定を変えて保存した記録は、元の窓の文書が書き換えられても消さない", .timeLimit(.minutes(1)))
    func recordSavedByAnotherWindowSurvives() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let shared = try await sharedRecord(environment)
        let copy = environment.model(shared.data, url: shared.copyURL)
        try await open(copy)
        copy.viewOptions.direction = .rightToLeft
        copy.rememberedSettingsDidChange()
        copy.stop()

        let newKey = try await edit(shared.first, at: shared.firstURL, in: environment)
        shared.first.stop()
        let oldKey = ContentHash.of(shared.data).hex
        #expect(Set(environment.store.keys()) == [oldKey, newKey])
        #expect(environment.store.record(for: oldKey)?.view?.direction == .rightToLeft)
        #expect(environment.store.record(for: newKey)?.view?.direction == .leftToRight)
    }

    @Test("容量整理の後に作り直した内容の記録も別の場所から参照されていれば残す", .timeLimit(.minutes(1)))
    func recreatedRecordStillHasAnotherLocation() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let shared = try await sharedRecord(environment)
        shared.first.stop()
        let key = ContentHash.of(shared.data).hex
        try environment.store.removeRecord(for: key)
        let copy = environment.model(shared.data, url: shared.copyURL)
        defer { copy.stop() }
        try await open(copy)
        #expect(!copy.hasSavedSettings)
        copy.zoom = 1.75
        copy.rememberedSettingsDidChange()
        copy.flushPendingSettings()
        _ = try await edit(copy, at: shared.copyURL, in: environment)
        #expect(environment.store.record(for: key)?.zoom == 1.75)
    }

    @Test("別の窓が既定に戻してから保存し直した記録は、元の窓の文書が書き換えられても消さない", .timeLimit(.minutes(1)))
    func recordResetAndSavedByAnotherWindowSurvives() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let shared = try await sharedRecord(environment)
        let copy = environment.model(shared.data, url: shared.copyURL)
        try await open(copy)
        copy.resetDocumentSettings()
        let oldKey = ContentHash.of(shared.data).hex
        #expect(environment.store.record(for: oldKey) == nil)
        copy.viewOptions.direction = .rightToLeft
        copy.rememberedSettingsDidChange()
        copy.stop()
        // Not read here: reading the record would itself take the first window's claim away.

        let newKey = try await edit(shared.first, at: shared.firstURL, in: environment)
        shared.first.stop()
        #expect(Set(environment.store.keys()) == [oldKey, newKey])
        #expect(environment.store.record(for: oldKey)?.view?.direction == .rightToLeft)
    }

    @Test("設定を変えていない文書は、開いたまま書き換えられても何も保存しない", .timeLimit(.minutes(1)))
    func untouchedEditedDocumentIsNotSaved() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        try FileManager.default.createDirectory(at: environment.directory, withIntermediateDirectories: true)
        let url = environment.directory.appendingPathComponent("doc.pdf")
        let original = pdf("a")
        try original.write(to: url)
        let model = environment.model(original, url: url)
        try await open(model)
        for edited in [pdf("b"), pdf("c"), pdf("d")] {
            try edited.write(to: url)
            model.reload()
            try await waitUntil { model.contentHash == ContentHash.of(edited) && !model.isRendering }
        }
        model.stop()
        #expect(environment.store.keys().isEmpty)
        #expect(!model.hasSavedSettings)
    }

    @Test("窓を開く前からあった記録は、開いたまま書き換えられても消さない", .timeLimit(.minutes(1)))
    func recordFromBeforeTheWindowSurvivesEditing() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        try FileManager.default.createDirectory(at: environment.directory, withIntermediateDirectories: true)
        let url = environment.directory.appendingPathComponent("doc.pdf")
        let original = pdf("a")
        try original.write(to: url)
        let first = environment.model(original, url: url)
        try await open(first)
        first.setLayout(.single)
        first.rememberedSettingsDidChange()
        first.stop()

        // A copy of the file elsewhere may still have this content, so only this window's own records go away.
        let model = environment.model(original, url: url)
        try await open(model)
        let edits = [pdf("b"), pdf("c")]
        for edited in edits {
            try edited.write(to: url)
            model.reload()
            try await waitUntil { model.contentHash == ContentHash.of(edited) }
            // Asked without reading the record: a read is a use by someone else, which makes the window keep it.
            try await waitUntil { environment.store.token(for: ContentHash.of(edited).hex) != nil }
        }
        model.stop()
        #expect(Set(environment.store.keys()) == [ContentHash.of(original).hex, ContentHash.of(edits[1]).hex])
        #expect(environment.store.record(for: ContentHash.of(edits[1]).hex)?.view?.layout == .single)
    }

    @Test("遅延保存を待たずに窓を閉じても、最後に選んだ値だけを保存する", .timeLimit(.minutes(1)))
    func closingFlushesLatestSettings() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let data = pdf("Close")
        let model = fixture.model(data)
        defer { model.stop() }
        try await open(model)
        model.zoom = 1.25
        model.rememberedSettingsDidChange()
        model.zoom = 1.75
        model.rememberedSettingsDidChange()
        #expect(fixture.store.keys().isEmpty)

        model.stop()

        let key = ContentHash.of(data).hex
        #expect(fixture.store.keys() == [key])
        #expect(fixture.store.record(for: key)?.zoom == 1.75)
    }

    @Test("未保存の拡大率を元に戻してから窓を閉じた場合は記録を作らない", .timeLimit(.minutes(1)))
    func closingDoesNotSaveRevertedZoom() async throws {
        let fixture = try environment()
        defer { fixture.cleanUp() }
        let model = fixture.model(pdf("Revert"))
        defer { model.stop() }
        try await open(model)
        let openingZoom = model.zoom
        model.zoom = 1.75
        model.rememberedSettingsDidChange()
        model.zoom = openingZoom
        model.rememberedSettingsDidChange()

        model.stop()

        #expect(fixture.store.keys().isEmpty)
    }

    @Test("設定を変えた直後にアプリを終了しても、待っていた保存を終了の前に書き込む", .timeLimit(.minutes(1)))
    func terminationFlushesPendingSave() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let data = pdf("a")
        let model = environment.model(data)
        let controller = MemoryDocumentWindowController(model: model, onClose: {})
        defer { controller.close() }
        try await open(model)
        model.setLayout(.single)
        model.rememberedSettingsDidChange()
        #expect(environment.store.keys().isEmpty)
        // The host keeps running after the simulated quit. Restore the services the real delegate started at launch.
        defer {
            if let preferences = ClipboardWindows.shared.preferences {
                GlobalHotKeys.shared.start()
                ShortcutController.shared.start(preferences: preferences)
            }
            ShortcutDispatcher.shared.start()
        }
        AppDelegate().applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        #expect(environment.store.record(for: ContentHash.of(data).hex)?.view?.layout == .single)
    }

    @Test("最初の描画を待つ間に選んだ表示の型は、描画後の既定値で上書きしない", .timeLimit(.minutes(1)))
    func userChoiceDuringFirstRenderSurvives() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let pages = pdf("pages", pages: 3)
        let renderer = DocumentRenderer(paginate: { _ in
            try await Task.sleep(for: .milliseconds(400))
            return PDFDocument(data: pages) ?? PDFDocument()
        })
        let model = DocumentViewModel(
            data: Data("# 見出し".utf8), fileURL: nil, format: .markdown, preferences: environment.preferences,
            library: environment.library, renderer: renderer, settingsStore: environment.store)
        model.start()
        model.setLayout(.spread)
        model.rememberedSettingsDidChange()
        try await waitUntil { model.result != nil && !model.isRendering }
        #expect(model.viewOptions.layout == .spread)
        model.stop()
        let key = try #require(model.contentHash).hex
        #expect(environment.store.record(for: key)?.view?.layout == .spread)

        let reopened = DocumentViewModel(
            data: Data("# 見出し".utf8), fileURL: nil, format: .markdown, preferences: environment.preferences,
            library: environment.library, renderer: renderer, settingsStore: environment.store)
        try await open(reopened)
        #expect(reopened.viewOptions.layout == .spread)
        reopened.stop()
    }

    @Test("最初の描画が終わる前に閉じても、その間に選んだ表示の型を保存して次に戻す", .timeLimit(.minutes(1)))
    func choiceBeforeFirstRenderIsSavedOnEarlyClose() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let pages = pdf("pages", pages: 3)
        let slow = DocumentRenderer(paginate: { _ in
            try await Task.sleep(for: .seconds(5))
            return PDFDocument(data: pages) ?? PDFDocument()
        })
        let data = Data("# 見出し".utf8)
        let model = DocumentViewModel(
            data: data, fileURL: nil, format: .markdown, preferences: environment.preferences,
            library: environment.library, renderer: slow, settingsStore: environment.store)
        model.start()
        model.setLayout(.spread)
        model.rememberedSettingsDidChange()
        try await waitUntil { model.contentHash != nil }
        #expect(model.isRendering)
        model.stop()
        #expect(environment.store.record(for: ContentHash.of(data).hex)?.view?.layout == .spread)

        let fast = DocumentRenderer(paginate: { _ in PDFDocument(data: pages) ?? PDFDocument() })
        let reopened = DocumentViewModel(
            data: data, fileURL: nil, format: .markdown, preferences: environment.preferences,
            library: environment.library, renderer: fast, settingsStore: environment.store)
        try await open(reopened)
        #expect(reopened.viewOptions.layout == .spread)
        reopened.stop()
    }

    @Test("最初の描画が終わる前に設定を変えても、紙に合わせる前の窓の大きさは保存しない", .timeLimit(.minutes(1)))
    func unsizedWindowIsNotRemembered() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let pages = pdf("pages", pages: 3)
        let slow = DocumentRenderer(paginate: { _ in
            try await Task.sleep(for: .seconds(5))
            return PDFDocument(data: pages) ?? PDFDocument()
        })
        let data = Data("# 見出し".utf8)
        let model = DocumentViewModel(
            data: data, fileURL: nil, format: .markdown, preferences: environment.preferences,
            library: environment.library, renderer: slow, settingsStore: environment.store)
        // The window as it opens, before the first pages fit it to the paper.
        let window = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 900, height: 450),
            styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        model.window = window
        model.start()
        model.setLayout(.spread)
        model.rememberedSettingsDidChange()
        let key = ContentHash.of(data).hex
        // The save shortly after the change, while the pages are still being laid out.
        try await waitUntil { environment.store.record(for: key) != nil }
        #expect(model.isRendering)
        #expect(environment.store.record(for: key)?.windowSize == nil)
        // And the save as the window closes.
        model.stop()
        let saved = try #require(environment.store.record(for: key))
        #expect(saved.view?.layout == .spread)
        #expect(saved.windowSize == nil)
        withExtendedLifetime(window) {}
    }

    @Test("同じ場所の ZIP を作り直したときは画像の内容がそろう場合だけ並び順を引き継ぐ", .timeLimit(.minutes(1)), arguments: [false, true])
    func editedArchiveOrder(replacesImage: Bool) async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let a = TestFixtures.png(red: 0.1)
        let b = TestFixtures.png(red: 0.6)
        let original = TestFixtures.storedZip([("a.png", a), ("b.png", b)])
        let url = try environment.file(original, named: "photos.zip")
        func model(_ bytes: Data) throws -> DocumentViewModel {
            let archive = try ZipArchive(data: bytes)
            let bundle = ImageBundleModel(
                archive: archive, selection: ZipImageSelection(archive: archive), archiveURL: url)
            return DocumentViewModel(
                data: bytes, fileURL: url, format: .zipArchive, preferences: environment.preferences,
                library: environment.library, imageBundle: bundle, settingsStore: environment.store)
        }
        let first = try model(original)
        try await open(first)
        first.imageBundle?.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        first.zoom = 1.75
        first.rememberedSettingsDidChange()
        first.stop()

        let edited = TestFixtures.storedZip([("a.png", a), ("c.png", replacesImage ? TestFixtures.png(red: 0.9) : b)])
        try edited.write(to: url)
        let reopened = try model(edited)
        defer { reopened.stop() }
        try await open(reopened)
        #expect(reopened.zoom == 1.75)
        #expect(reopened.imageBundle?.items.first?.name == (replacesImage ? "a.png" : "c.png"))
        let record = try #require(environment.store.record(for: ContentHash.of(edited).hex))
        #expect(record.imageOrder == (replacesImage ? nil : [ContentHash.of(b).hex, ContentHash.of(a).hex]))
    }

    @Test("場所から復元した HTML は再検出できた部分だけをスマート削除の残す一覧に引き継ぐ", .timeLimit(.minutes(1)))
    func editedHTMLKeepList() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let original = Data("<p>Before</p>".utf8)
        let url = try environment.file(original, named: "article.html")
        let pages = pdf("Article")
        func model(_ bytes: Data) -> DocumentViewModel {
            let renderer = DocumentRenderer(paginateWithResult: { _ in
                WebPaginator.Result(
                    document: PDFDocument(data: pages)!,
                    preparationResult: ##"[{"id":"#nav","category":"relatedLinks","excerpt":"Links","reason":"nav"}]"##)
            })
            return DocumentViewModel(
                data: bytes, fileURL: url, format: .html, preferences: environment.preferences,
                library: environment.library, renderer: renderer, settingsStore: environment.store)
        }
        let first = model(original)
        try await open(first)
        first.setSmartRemoval(enabled: true)
        first.toggleKeep("#nav")
        first.toggleKeep("#old")
        first.rememberedSettingsDidChange()
        first.stop()

        let edited = Data("<p>After</p>".utf8)
        try edited.write(to: url)
        let reopened = model(edited)
        defer { reopened.stop() }
        try await open(reopened)
        reopened.render()
        try await waitUntil { !reopened.isRendering }
        #expect(reopened.isSmartRemovalEnabled)
        #expect(reopened.smartRemovalKeptIDs == ["#nav"])
        #expect(environment.store.record(for: ContentHash.of(edited).hex)?.smartRemoval?.keptIDs == ["#nav"])
    }

    @Test("保存した並び順の ZIP は、開いて閉じるだけでは設定を書き換えない", .timeLimit(.minutes(1)))
    func restoringZipOrderDoesNotSave() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let zip = TestFixtures.storedZip([
            ("1.png", TestFixtures.png(red: 0.1)), ("2.png", TestFixtures.png(red: 0.5)),
            ("3.png", TestFixtures.png(red: 0.9)),
        ])
        func openZip() throws -> DocumentViewModel {
            let archive = try ZipArchive(data: zip)
            let bundle = ImageBundleModel(
                archive: archive, selection: ZipImageSelection(archive: archive),
                archiveURL: URL(fileURLWithPath: "/fixtures/写真.zip"))
            return DocumentViewModel(
                data: zip, fileURL: nil, format: .zipArchive, preferences: environment.preferences,
                library: environment.library, imageBundle: bundle, settingsStore: environment.store)
        }
        let first = try openZip()
        try await open(first)
        first.imageBundle?.move(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        first.rememberedSettingsDidChange()
        first.stop()
        let key = ContentHash.of(zip).hex
        let saved = try #require(environment.store.record(for: key))
        #expect(saved.imageOrder?.count == 3)

        let second = try openZip()
        try await open(second)
        try await waitUntil { second.imageBundle?.urls.first?.lastPathComponent == "3.png" && !second.isRendering }
        // A sentinel survives only if opening wrote nothing.
        var sentinel = saved
        sentinel.zoom = 1.23
        try environment.store.save(sentinel, for: key)
        second.rememberedSettingsDidChange()
        try await Task.sleep(for: .milliseconds(700))
        second.stop()
        #expect(environment.store.record(for: key)?.zoom == 1.23)
    }

    @Test("画像の束を読み直している間に、保存した並び順を欠けた状態で上書きしない", .timeLimit(.minutes(1)))
    func reloadingBundleKeepsSavedOrder() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let source = SlowImages(["a.png": TestFixtures.png(red: 0.1), "b.png": TestFixtures.png(red: 0.6)])
        let urls = ["a.png", "b.png"].map { URL(fileURLWithPath: "/fixtures/" + $0) }
        let bundle = ImageBundleModel(urls: urls, readImage: { try source.read($0) })
        let model = DocumentViewModel(
            data: Data(), fileURL: nil, format: .image, preferences: environment.preferences,
            library: environment.library, imageBundle: bundle, settingsStore: environment.store)
        try await open(model)
        bundle.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        model.rememberedSettingsDidChange()
        try await waitUntil { model.hasSavedSettings }
        let key = try #require(model.contentHash).hex
        let order = try #require(environment.store.record(for: key)?.imageOrder)

        source.delay = .milliseconds(800)
        model.reload()
        model.rememberedSettingsDidChange()
        try await Task.sleep(for: .milliseconds(600))
        #expect(environment.store.record(for: key)?.imageOrder == order)
        try await waitUntil { !model.isRendering }
        #expect(environment.store.record(for: key)?.imageOrder == order)
        model.stop()
    }

    @Test("開いたあとに画像が編集されたら、描き直す前にハッシュを取り直して新しい組として扱う", .timeLimit(.minutes(1)))
    func editedImageIsRehashedBeforeDrawing() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let source = SlowImages(["a.png": TestFixtures.png(red: 0.1), "b.png": TestFixtures.png(red: 0.6)])
        let urls = ["a.png", "b.png"].map { URL(fileURLWithPath: "/fixtures/" + $0) }
        let bundle = ImageBundleModel(urls: urls, readImage: { try source.read($0) })
        let model = DocumentViewModel(
            data: Data(), fileURL: nil, format: .image, preferences: environment.preferences,
            library: environment.library, imageBundle: bundle, settingsStore: environment.store)
        try await open(model)
        let before = try #require(model.contentHash)

        // Edited outside the app; a print option change then needs the pages drawn again.
        source.replace("b.png", with: TestFixtures.png(red: 0.9))
        model.printOptions.marginsInMillimeters = 20
        model.render()
        try await waitUntil { !model.isRendering && model.contentHash != before }
        #expect(model.error == nil)
        #expect(model.contentHash == bundle.setHash)
        #expect(model.renderedSettings?.options.marginsInMillimeters == 20)
        model.stop()
    }

    @Test("中身の変わった画像の束を読み直すと、並び順とキーを同時に切り替え、前からあった記録は書き換えない", .timeLimit(.minutes(1)))
    func reloadingChangedBundleSwitchesKeyWithDigests() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let source = SlowImages(["a.png": TestFixtures.png(red: 0.1), "b.png": TestFixtures.png(red: 0.6)])
        let urls = ["a.png", "b.png"].map { URL(fileURLWithPath: "/fixtures/" + $0) }
        func makeModel(_ bundle: ImageBundleModel) -> DocumentViewModel {
            DocumentViewModel(
                data: Data(), fileURL: nil, format: .image, preferences: environment.preferences,
                library: environment.library, imageBundle: bundle, settingsStore: environment.store)
        }
        // The record of an earlier window: this window must neither rewrite it nor take it away.
        let earlierBundle = ImageBundleModel(urls: urls, readImage: { try source.read($0) })
        let earlier = makeModel(earlierBundle)
        try await open(earlier)
        earlierBundle.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        earlier.rememberedSettingsDidChange()
        try await waitUntil { earlier.hasSavedSettings }
        earlier.stop()

        let bundle = ImageBundleModel(urls: urls, readImage: { try source.read($0) })
        let model = makeModel(bundle)
        try await open(model)
        let oldKey = try #require(model.contentHash).hex
        let oldRecord = try #require(environment.store.record(for: oldKey))
        let oldDigests = try #require(bundle.orderDigests)

        source.replace("b.png", with: TestFixtures.png(red: 0.9))
        model.reload()
        // Whenever the new digests are visible, the key must already be the new set's.
        for _ in 0..<1000 where bundle.orderDigests == oldDigests {
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(bundle.orderDigests != oldDigests)
        #expect(model.contentHash == bundle.setHash)
        model.rememberedSettingsDidChange()
        try await waitUntil { !model.isRendering }
        model.stop()
        #expect(environment.store.record(for: oldKey) == oldRecord)
        let newKey = try #require(model.contentHash).hex
        #expect(newKey != oldKey)
        #expect(environment.store.record(for: newKey)?.imageOrder == bundle.orderDigests)
    }

    @Test("この窓で並べ替えた画像の束は、画像が書き換えられると新しい組の記録だけを残す", .timeLimit(.minutes(1)))
    func editedBundleLeavesOneRecord() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let source = SlowImages(["a.png": TestFixtures.png(red: 0.1), "b.png": TestFixtures.png(red: 0.6)])
        let urls = ["a.png", "b.png"].map { URL(fileURLWithPath: "/fixtures/" + $0) }
        let bundle = ImageBundleModel(urls: urls, readImage: { try source.read($0) })
        let model = DocumentViewModel(
            data: Data(), fileURL: nil, format: .image, preferences: environment.preferences,
            library: environment.library, imageBundle: bundle, settingsStore: environment.store)
        try await open(model)
        bundle.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        model.rememberedSettingsDidChange()
        try await waitUntil { model.hasSavedSettings }
        let oldKey = try #require(model.contentHash).hex

        source.replace("b.png", with: TestFixtures.png(red: 0.9))
        model.reload()
        try await waitUntil { model.contentHash?.hex != oldKey && !model.isRendering }
        model.stop()
        let newKey = try #require(model.contentHash).hex
        #expect(environment.store.keys() == [newKey])
        #expect(environment.store.record(for: newKey)?.imageOrder == bundle.orderDigests)
    }

    @Test("印刷モードで設定を変えて閉じても、表示モードの窓の大きさを覚えておく", .timeLimit(.minutes(1)))
    func printModeKeepsViewWindowSize() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let data = pdf("a")
        let model = environment.model(data)
        let window = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 600, height: 848),
            styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        model.window = window
        try await open(model)
        model.sizeWindowToPaper()
        let paper = try #require(model.currentPaperSize)
        model.enterPrintMode()
        #expect(model.currentPaperSize == nil)
        model.printOptions.furniture = .pageNumber
        model.rememberedSettingsDidChange()
        model.stop()
        let saved = try #require(environment.store.record(for: ContentHash.of(data).hex))
        #expect(saved.windowSize == paper)
        #expect(saved.printOptions?.showsPageNumbers == true)
        withExtendedLifetime(window) {}
    }
}
/// Image data for a bundle whose reads can be slowed down, as when files sit on a slow disk.
private final class SlowImages: @unchecked Sendable {
    // Only the test sets these, before the reads it slows down start; the lock keeps reads from other threads safe.
    private let lock = NSLock()
    private var images: [String: Data]
    private var _delay: Duration = .zero
    var delay: Duration {
        get { lock.withLock { _delay } }
        set { lock.withLock { _delay = newValue } }
    }

    init(_ images: [String: Data]) { self.images = images }

    func replace(_ name: String, with data: Data) { lock.withLock { images[name] = data } }

    func read(_ url: URL) throws -> Data {
        let delay = delay
        if delay > .zero {
            Thread.sleep(
                forTimeInterval: Double(delay.components.seconds) + Double(delay.components.attoseconds) / 1e18)
        }
        guard let data = lock.withLock({ images[url.lastPathComponent] }) else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        return data
    }
}
