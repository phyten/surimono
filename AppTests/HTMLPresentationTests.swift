import AppKit
import Foundation
import PDFKit
import SurimonoCore
import SurimonoRendering
import SwiftUI
import Testing

@testable import Surimono

@MainActor
struct HTMLPresentationTests {
    private struct Environment {
        let preferences: AppPreferences
        let library: UserLibrary
        let store: DocumentSettingsStore
        let directory: URL
        let suite: TestDefaultsSuite

        func cleanUp() {
            try? FileManager.default.removeItem(at: directory)
            suite.remove()
        }
    }

    private func environment() throws -> Environment {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let suite = TestDefaultsSuite()
        return Environment(
            preferences: AppPreferences(defaults: suite.defaults),
            library: UserLibrary(root: directory.appendingPathComponent("Library")),
            store: DocumentSettingsStore(directory: directory.appendingPathComponent("Settings")),
            directory: directory, suite: suite)
    }

    private func model(
        _ environment: Environment, format: DocumentFormat = .html, hasFile: Bool = true,
        contents: String = "<p>Presentation fixture</p>"
    ) throws -> DocumentViewModel {
        let data = Data(contents.utf8)
        var url: URL?
        if hasFile {
            let file = environment.directory.appendingPathComponent("page.html")
            try data.write(to: file)
            url = file
        }
        let pages = TestFixtures.pdf("html", pages: 2)
        return DocumentViewModel(
            data: data, fileURL: url, format: format, preferences: environment.preferences,
            library: environment.library,
            renderer: DocumentRenderer(paginate: { _ in PDFDocument(data: pages) ?? PDFDocument() }),
            settingsStore: environment.store)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(condition())
    }

    @Test("ウェブと紙面の切り替えは HTML ファイルを表示できるときだけメニューで選べる")
    func presentationMenuAvailability() throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let html = try model(environment)
        defer { html.stop() }
        for (document, enabled): (DocumentViewModel?, Bool) in [(nil, false), (html, true)] {
            let snapshot = MenuSnapshot(
                version: 1, content: .init(model: document, preferences: environment.preferences))
            let row = try #require(
                DocumentMenuDescriptor.rows(for: .view, in: snapshot).first { $0.operation == .viewHtmlPresentation })
            #expect(row.isEnabled == enabled)
        }
    }

    @Test("ライブHTMLも全体設定とプリセットの両方が許すときだけJavaScriptを許可する")
    func liveJavaScriptPolicy() throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let model = try model(environment)
        environment.preferences.allowsJavaScript = true
        model.presetID = "none"
        #expect(model.allowsLiveJavaScript)
        model.presetID = "clean"
        #expect(!model.allowsLiveJavaScript)
        model.presetID = "none"
        #expect(model.allowsLiveJavaScript)
        environment.preferences.allowsJavaScript = false
        #expect(!model.allowsLiveJavaScript)
        model.presetID = "print"
        #expect(!model.allowsLiveJavaScript)
    }

    @Test("紙面のHTMLはページ余白ゼロでもアプリの余白で内容を切り取らない", .timeLimit(.minutes(1)))
    func htmlMarginsAreNotKnownBlank() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        // Pagination is stubbed: this tests the model's conservative policy, not WebKit's CSS parsing.
        let model = try model(
            environment, hasFile: false,
            contents: "<style>@page { margin: 0 }</style><p>Edge content</p>")
        model.start()
        try await waitUntil { model.result != nil && !model.isRendering }
        #expect(!model.isWebPresentation)
        #expect(model.renderedSettings != nil)
        #expect(model.viewLogicalMargin == nil)
        let source = try #require(model.paperDocument)
        let options = ViewOptions(layout: .single, scrollAxis: .vertical, transition: .scroll, showsCoverAlone: false)
        let plan = ViewPageLayout(
            pageCount: source.pageCount, options: options,
            hasLogicalMargins: model.viewLogicalMargin != nil, showsNumbers: false)
        #expect(!plan.cropsMargins)
        let copy = try #require(ViewPageDocument.make(source, plan: plan, margin: 42))
        for index in 0..<source.pageCount {
            #expect(copy.page(at: index)?.bounds(for: .cropBox) == source.page(at: index)?.bounds(for: .cropBox))
        }
    }

    @Test("HTML はウェブで開き、変えなければ何も保存しない", .timeLimit(.minutes(1)))
    func opensOnTheWeb() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let model = try model(environment)
        model.start()
        try await waitUntil { model.contentHash != nil && model.result != nil && !model.isRendering }
        #expect(model.htmlPresentation == .web)
        #expect(model.showsWeb)
        model.rememberedSettingsDidChange()
        model.stop()
        #expect(environment.store.keys().isEmpty)
    }

    @Test("ウェブ表示でもノイズ除去を帯と「…」から選べ、選ぶと紙の表示に切り替わる", .timeLimit(.minutes(1)))
    func presetFromTheWeb() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let model = try model(environment)
        defer { model.stop() }
        model.start()
        try await waitUntil { model.contentHash != nil && model.result != nil && !model.isRendering }
        #expect(model.showsWeb)
        #expect(BandLayout.Item.applicable(for: model).contains(.style))
        #expect(BandMenuContent(model: model).groups.flatMap(\.entries).contains { $0.id == .style })
        model.choosePreset("clean")
        #expect(model.presetID == "clean")
        #expect(!model.showsWeb)
    }

    @Test("スマート削除の確かめるパネルは項目の分の高さにとどまり、窓の下まで伸びない")
    func smartRemovalPanelHugsItsRows() throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let model = try model(environment)
        defer { model.stop() }
        let host = NSHostingController(rootView: SmartRemovalPanel(model: model))
        let height = host.sizeThatFits(in: CGSize(width: 340, height: 2000)).height
        #expect(height < 400, "\(height)")
    }

    @Test("ウェブ表示でスマート削除をオンにしても、紙面に切り替えずに確認する", .timeLimit(.minutes(1)))
    func smartRemovalFromTheWeb() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let model = try model(environment)
        defer { model.stop() }
        model.start()
        try await waitUntil { model.contentHash != nil && model.result != nil && !model.isRendering }
        #expect(model.showsWeb)
        model.setSmartRemoval(enabled: true)
        #expect(model.showsWeb)
        #expect(model.isReviewingWebRemoval)
        #expect(!model.isReviewingSmartRemoval)
        let originalPreset = model.presetID
        let scriptPolicy = model.allowsLiveJavaScript
        model.choosePreset("clean")
        #expect(model.showsWeb)
        #expect(model.presetID == originalPreset)
        #expect(model.allowsLiveJavaScript == scriptPolicy)
        model.setSmartRemoval(enabled: false)
        #expect(model.isReviewingWebRemoval)
        #expect(model.webRemovalReviewSettings?.preset.id == "clean")
        #expect(model.webRemovalReviewSettings?.smartRemoval == nil)
        model.endWebRemovalReview()
        #expect(model.presetID == originalPreset)
        model.reviewSmartRemoval()
        model.choosePreset("clean")
        model.openReviewedPaper()
        #expect(!model.isReviewingWebRemoval)
        #expect(!model.showsWeb)
        #expect(model.presetID == "clean")
    }

    @Test("ライブの要素はレビュー中も書き換えられず、消える場所の座標と原稿が一致する")
    func liveRemovalDoesNotAlterDocument() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let html = """
            <!doctype html><meta charset="utf-8">
            <aside id="navigation">Navigation item</aside>
            <article><p>Article content</p><div aria-label="Advertisement">Advertisement block</div></article>
            """
        let model = try model(environment, contents: html)
        defer { model.stop() }
        let url = try #require(model.fileURL)
        model.web.container.frame = NSRect(x: 0, y: 0, width: 800, height: 650)
        model.web.show(url, allowsJavaScript: false)
        try await waitUntil { model.web.state == .live }
        guard case .captured(let before) = await model.web.snapshot() else {
            Issue.record("Initial snapshot failed")
            return
        }
        let marker = UUID()
        guard case .captured(let copy) = await model.web.snapshot(reviewMarker: marker) else {
            Issue.record("Marked snapshot failed")
            return
        }
        let attribute = HTMLRemovalReviewScript.attribute(marker)
        #expect(copy.html.contains(attribute))
        guard case .captured(let after) = await model.web.snapshot() else {
            Issue.record("Final snapshot failed")
            return
        }
        #expect(before == after)
        #expect(try String(contentsOf: url, encoding: .utf8) == html)
        let settings = try #require(model.webRemovalReviewSettings)
        let marked = DocumentSource.liveSnapshot(copy.html, of: url)
        var removal = settings
        removal.smartRemoval = SmartRemovalRequest()
        let review = try await model.renderer.reviewHTMLRemoval(marked, settings: removal, marker: marker)
        #expect(review.candidates.count == 1)
        let geometry = try #require(try await model.web.removalGeometry(marker: attribute, slots: review.removedSlots))
        #expect(geometry.rects.count == 1)
        #expect(geometry.rects.first?.h ?? 0 > 0)
        _ = try await model.web.webView?.evaluateJavaScript(
            "document.body.append(document.createElement('div')); true;")
        #expect(try await model.web.removalGeometry(marker: attribute, slots: review.removedSlots) == nil)
        model.web.clearRemovalGeometry(marker: attribute)
    }

    @Test("紙面にすると内容のハッシュで覚え、次に開くと紙面で開き、既定に戻すとウェブになる", .timeLimit(.minutes(1)))
    func remembersPaper() async throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let first = try model(environment)
        first.start()
        try await waitUntil { first.contentHash != nil && first.result != nil && !first.isRendering }
        first.setHTMLPresentation(.paper)
        first.rememberedSettingsDidChange()
        try await waitUntil { first.hasSavedSettings }
        first.stop()
        let key = try #require(first.contentHash?.hex)
        #expect(environment.store.record(for: key)?.htmlPresentation == .paper)

        let reopened = try model(environment)
        reopened.start()
        try await waitUntil { reopened.contentHash != nil && reopened.result != nil && !reopened.isRendering }
        #expect(reopened.htmlPresentation == .paper)
        #expect(reopened.hasSavedSettings)
        #expect(reopened.toast == nil)
        #expect(!reopened.showsWeb)
        reopened.resetDocumentSettings()
        #expect(reopened.htmlPresentation == .web)
        reopened.stop()
    }

    @Test("ウェブの帯から読み方とノイズ除去を選べ、紙面に切り替えると紙専用の操作も使える")
    func bandOnTheWeb() throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let model = try model(environment)
        #expect(
            BandLayout.Item.applicable(for: model) == [
                .formatBadge, .presentation, .style, .floatOnTop, .showOnAllSpaces, .print,
                .alwaysShowToolbar, .margins, .printSettings, .viewOptions, .keysAndGestures, .readingSettings,
            ])
        model.setHTMLPresentation(.paper)
        let paper = BandLayout.Item.applicable(for: model)
        #expect(paper.contains(.presentation))
        #expect(paper.contains(.style))
        #expect(paper.contains(.layout))
        #expect(paper.contains(.transition))
        #expect(BandLayout.Item.applicable(for: model).contains(.selectText))
    }

    @Test("HTML 以外と、ファイルのない HTML は紙面だけで見せる", arguments: [(DocumentFormat.markdown, true), (.html, false)])
    func paperOnly(format: DocumentFormat, hasFile: Bool) throws {
        let environment = try environment()
        defer { environment.cleanUp() }
        let model = try model(environment, format: format, hasFile: hasFile)
        #expect(!model.usesHTMLPresentation)
        #expect(!model.showsWeb)
        model.setHTMLPresentation(.web)
        #expect(!BandLayout.Item.applicable(for: model).contains(.presentation))
        #expect(model.rememberedSettings.htmlPresentation == nil)
    }
}

/// A live page whose copy arrives only when the test says so.
@MainActor
private final class DelayedSnapshots {
    private var waiting: [CheckedContinuation<WebPageController.Snapshot, Never>] = []
    private(set) var requestCount = 0

    func take() async -> WebPageController.Snapshot {
        requestCount += 1
        return await withCheckedContinuation { waiting.append($0) }
    }

    func resolve(_ snapshot: WebPageController.Snapshot) {
        guard !waiting.isEmpty else { return }
        waiting.removeFirst().resume(returning: snapshot)
    }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct WebCaptureTests {
    @MainActor private struct Fixture {
        let model: DocumentViewModel
        let snapshots: DelayedSnapshots
        let window: NSWindow
        let directory: URL
        let suite: TestDefaultsSuite
        /// The HTML of every copy the renderer was asked to lay out.
        let laidOut: () -> [String]
        /// Every layout the renderer was asked for, in order.
        let requests: () -> [PaginationRequest]

        func close() {
            model.stop()
            window.close()
            try? FileManager.default.removeItem(at: directory)
            suite.remove()
        }
    }

    /// - Parameter html: Written before the document opens; rewriting the file later would reach the file watcher at
    ///   an unpredictable moment and reload the document in the middle of a test.
    private func fixture(html: String = "<p>File</p>") async throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("page.html")
        let data = Data(html.utf8)
        try data.write(to: file)
        let suite = TestDefaultsSuite()
        let pages = TestFixtures.pdf("html", pages: 2)
        final class Log {
            var html: [String] = []
            var requests: [PaginationRequest] = []
        }
        let log = Log()
        let model = DocumentViewModel(
            data: data, fileURL: file, format: .html, preferences: AppPreferences(defaults: suite.defaults),
            library: UserLibrary(root: directory.appendingPathComponent("Library")),
            renderer: DocumentRenderer(paginate: { request in
                log.requests.append(request)
                if case .snapshot(let html, _) = request.source { log.html.append(html) }
                return PDFDocument(data: pages) ?? PDFDocument()
            }))
        let snapshots = DelayedSnapshots()
        model.snapshotSource = { await snapshots.take() }
        let window = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 600, height: 848),
            styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        model.window = window
        let fixture = Fixture(
            model: model, snapshots: snapshots, window: window, directory: directory, suite: suite,
            laidOut: { log.html }, requests: { log.requests })
        model.start()
        do {
            try await waitUntil { model.result != nil && !model.isRendering }
        } catch {
            fixture.close()
            throw error
        }
        return fixture
    }

    private func waitUntil(seconds: Int = 5, _ condition: () -> Bool) async throws {
        for _ in 0..<(seconds * 100) where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(condition())
    }

    @Test("紙面にすると写しを待つ間は出力できず、写しから組み終えてから出力できる")
    func outputWaitsForTheCopy() async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.setHTMLPresentation(.paper)
        #expect(model.isCapturingWeb)
        #expect(!model.canOutput)
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        fixture.snapshots.resolve(.captured(HTMLSnapshot(html: "<p>Now</p>")))
        try await waitUntil { !model.isCapturingWeb && model.result != nil && !model.isRendering }
        #expect(fixture.laidOut() == ["<p>Now</p>"])
        model.enterPrintMode()
        try await waitUntil { model.canOutput }
    }

    @Test("写しの途中でファイルが変わったら、届いた古い写しは使わない")
    func reloadDiscardsTheCopyInFlight() async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.setHTMLPresentation(.paper)
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        model.reload()
        #expect(!model.isCapturingWeb)
        fixture.snapshots.resolve(.captured(HTMLSnapshot(html: "<p>Old</p>")))
        try await waitUntil { model.result != nil && !model.isRendering }
        try await Task.sleep(for: .milliseconds(100))
        #expect(fixture.laidOut().isEmpty)
    }

    @Test(
        "出力要求の写しを取得中に再読み込みすると要求が消え、後から刷り台を開いても出力しない",
        arguments: [DocumentViewModel.Output.exportPDF, .print(quick: false), .print(quick: true)])
    func reloadCancelsOutputWaitingForCapture(output: DocumentViewModel.Output) async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.window = nil
        model.layoutID = PrintLayout.a4BookletA5.id
        var outputs: [(DocumentViewModel.Output, RenderResult)] = []
        model.outputOverride = { outputs.append(($0, $1)) }
        TestFixtures.confirmPrintOutputs(in: model)
        switch output {
        case .exportPDF: model.exportPDF()
        case .exportReadingPDF: model.exportReadingPDF()
        case .additional(let kind): model.exportReading(kind)
        case .print(let quick): model.printDocument(quick: quick)
        case .manualDuplex: model.printDocument(intent: .manualDuplex)
        }
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        #expect(model.outputAfterReview == output)
        #expect(outputs.isEmpty)

        model.reload()
        #expect(!model.isCapturingWeb)
        #expect(model.outputAfterReview == nil)
        fixture.snapshots.resolve(.captured(HTMLSnapshot(html: "<p>Cancelled copy</p>")))
        try await waitUntil { model.isUpToDate }
        #expect(model.mode == .view)
        #expect(outputs.isEmpty)
        #expect(fixture.laidOut().isEmpty)

        // Opening the tray later is a preview request, not permission to resume the cancelled output.
        model.enterPrintMode()
        try await waitUntil { fixture.snapshots.requestCount == 2 }
        fixture.snapshots.resolve(.captured(HTMLSnapshot(html: "<p>New copy</p>")))
        try await waitUntil { model.mode == .print && !model.isCapturingWeb }
        model.render()
        try await waitUntil { model.canOutput }
        #expect(model.printResult?.layout == .a4BookletA5)
        #expect(model.outputAfterReview == nil)
        #expect(outputs.isEmpty)
    }

    @Test(
        "監視時の同じバイトはHTMLの出力要求を保留し、新しい写しを待って一度だけ出力する",
        .timeLimit(.minutes(1)), arguments: [false, true], [false, true])
    func unchangedWatcherReadResumesOutputWaitingForCapture(requestDuringCheck: Bool, initialCheck: Bool) async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.window = nil
        model.preferences.reloadsChangedFiles = true
        let (reads, readStarted) = AsyncStream<Void>.makeStream()
        let (bytes, release) = AsyncStream<Data>.makeStream()
        defer { release.finish() }
        model.readReloadData = { _, _ in
            readStarted.yield(())
            for await value in bytes { return value }
            throw CancellationError()
        }
        var outputs: [DocumentViewModel.Output] = []
        model.outputOverride = { output, _ in outputs.append(output) }
        if !requestDuringCheck {
            model.exportPDF()
            try await waitUntil { fixture.snapshots.requestCount == 1 }
        }
        model.handleFileEvent(initialCheck ? .check : .changed)
        var notifications = reads.makeAsyncIterator()
        _ = await notifications.next()
        if requestDuringCheck {
            model.exportPDF()
            #expect(fixture.snapshots.requestCount == 0)
        } else {
            fixture.snapshots.resolve(.captured(HTMLSnapshot(html: "<p>Unverified</p>")))
        }
        #expect(model.isCheckingSourceForOutput)
        #expect(model.canRequestSheetOutput)
        #expect(!model.canOutput)
        #expect(!model.canExportReadingPDF)
        #expect(model.outputAfterReview == .exportPDF)
        #expect(outputs.isEmpty)

        release.yield(model.data)
        try await waitUntil { fixture.snapshots.requestCount == (requestDuringCheck ? 1 : 2) }
        fixture.snapshots.resolve(.captured(HTMLSnapshot(html: "<p>Ready</p>")))
        try await waitUntil { model.canOutput && outputs.count == 1 }
        #expect(model.mode == .print)
        #expect(fixture.laidOut() == ["<p>Ready</p>"])
        #expect(outputs == [.exportPDF])
        model.render()
        try await waitUntil { model.canOutput }
        #expect(outputs == [.exportPDF])
    }

    @Test(
        "同じ内容の明示再読み込み中に頼んだ出力は再読み込み後に一度だけ実行する",
        .timeLimit(.minutes(1)), arguments: [false, true], [false, true])
    func unchangedExplicitReloadResumesNewOutput(library: Bool, watcherResamples: Bool) async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.window = nil
        model.web.startNavigation = { _, _, _ in NSObject() }
        model.web.show(fixture.directory.appendingPathComponent("page.html"), allowsJavaScript: false)
        var pageRestarts = 0
        let onRestart = model.web.onRestart
        model.web.onRestart = {
            pageRestarts += 1
            onRestart?()
        }
        let (reads, started) = AsyncStream<Void>.makeStream()
        model.preferences.reloadsChangedFiles = true
        let (firstBytes, firstRelease) = AsyncStream<Data>.makeStream()
        let (nextBytes, nextRelease) = AsyncStream<Data>.makeStream()
        actor Reads {
            var count = 0
            func next() -> Int {
                count += 1
                return count
            }
        }
        let calls = Reads()
        defer {
            firstRelease.finish()
            nextRelease.finish()
            started.finish()
        }
        model.readReloadData = { _, _ in
            let bytes = await calls.next() == 1 ? firstBytes : nextBytes
            started.yield(())
            for await value in bytes { return value }
            throw CancellationError()
        }
        var outputs: [DocumentViewModel.Output] = []
        model.outputOverride = { output, _ in outputs.append(output) }
        if library { model.reloadLibrary() } else { model.reload() }
        var read = reads.makeAsyncIterator()
        _ = await read.next()
        model.exportPDF()
        #expect(model.isCheckingSourceForOutput)
        #expect(fixture.snapshots.requestCount == 0)
        #expect(outputs.isEmpty)

        if watcherResamples {
            model.handleFileEvent(.changed)
            _ = await read.next()
            nextRelease.yield(model.data)
        } else {
            firstRelease.yield(model.data)
        }
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        fixture.snapshots.resolve(.captured(HTMLSnapshot(html: "<p>Current</p>")))
        try await waitUntil { model.canOutput && outputs == [.exportPDF] }
        #expect(fixture.laidOut().last == "<p>Current</p>")
        #expect(pageRestarts == (library ? 0 : 1))
    }

    @Test(
        "ライブラリの再読み込みは監視比較で保留中のHTMLの出力を取り消す", .timeLimit(.minutes(1)),
        arguments: [false, true], [false, true])
    func libraryReloadDiscardsCapturePausedByWatcher(keepsScreenCapture: Bool, watcherWasRunning: Bool) async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.window = nil
        model.preferences.reloadsChangedFiles = true
        let (reads, started) = AsyncStream<Void>.makeStream()
        let (watchBytes, releaseWatch) = AsyncStream<Data>.makeStream()
        let (bytes, release) = AsyncStream<Data>.makeStream()
        actor ReadPhase {
            var count = 0
            func isFirst() -> Bool {
                count += 1
                return count == 1
            }
        }
        let phase = ReadPhase()
        defer {
            releaseWatch.finish()
            release.finish()
            started.finish()
        }
        model.readReloadData = { _, _ in
            let first = await phase.isFirst()
            let stream = watcherWasRunning && first ? watchBytes : bytes
            started.yield(())
            for await value in stream { return value }
            throw CancellationError()
        }
        var outputs: [DocumentViewModel.Output] = []
        model.outputOverride = { output, _ in outputs.append(output) }
        var screenCaptures: [DocumentViewModel.CaptureOutcome] = []
        if keepsScreenCapture { model.captureWeb { screenCaptures.append($0) } }
        model.exportPDF()
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        var read = reads.makeAsyncIterator()
        if watcherWasRunning {
            model.handleFileEvent(.check)
            _ = await read.next()
        }
        #expect(model.isCapturingWeb)
        model.reloadLibrary()
        #expect(model.isCapturingWeb == keepsScreenCapture)
        #expect(model.outputAfterReview == nil)
        _ = await read.next()
        release.yield(model.data)
        fixture.snapshots.resolve(.captured(HTMLSnapshot(html: "<p>Screen</p>")))
        if keepsScreenCapture {
            if watcherWasRunning {
                try await waitUntil { fixture.snapshots.requestCount == 2 }
                fixture.snapshots.resolve(.captured(HTMLSnapshot(html: "<p>Screen</p>")))
            }
            try await waitUntil { screenCaptures.count == 1 }
        }
        try await waitUntil { !model.isCheckingSourceForOutput && !model.isRendering }
        #expect(!model.isCapturingWeb)
        #expect(model.outputAfterReview == nil)
        #expect(outputs.isEmpty)
    }

    @Test("監視の読取り失敗は書き出しだけ止めて紙面表示用の取り込みは続ける", .timeLimit(.minutes(1)))
    func failedWatcherKeepsScreenCapture() async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.window = nil
        model.preferences.reloadsChangedFiles = true
        let (reads, started) = AsyncStream<Void>.makeStream()
        let (responses, release) = AsyncStream<Void>.makeStream()
        model.readReloadData = { _, _ in
            started.yield(())
            for await _ in responses {}
            throw CocoaError(.fileReadUnknown)
        }
        var captured: [DocumentViewModel.CaptureOutcome] = []
        var outputs: [DocumentViewModel.Output] = []
        model.outputOverride = {
            outputs.append($0)
            _ = $1
        }
        model.captureWeb { captured.append($0) }
        model.exportPDF()
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        model.handleFileEvent(.check)
        var iterator = reads.makeAsyncIterator()
        _ = await iterator.next()
        release.finish()
        fixture.snapshots.resolve(.captured(HTMLSnapshot(html: "<p>Old</p>")))
        try await waitUntil { fixture.snapshots.requestCount == 2 }
        fixture.snapshots.resolve(.captured(HTMLSnapshot(html: "<p>Screen</p>")))
        try await waitUntil { captured.count == 1 && !model.isCapturingWeb }
        #expect(outputs.isEmpty)
        #expect(model.toast?.systemImage == "doc.badge.exclamationmark")
    }

    @Test("写しの途中の出力は同じ写しを待ち、写しに失敗したら知らせて出力しない")
    func failedCopyStopsTheOutput() async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        var outcomes: [DocumentViewModel.CaptureOutcome] = []
        model.captureWeb { outcomes.append($0) }
        model.exportPDF()
        model.captureWeb { outcomes.append($0) }
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        #expect(model.isCapturingWeb)
        fixture.snapshots.resolve(.failed)
        try await Task.sleep(for: .milliseconds(50))
        #expect(fixture.snapshots.requestCount == 1)
        try await waitUntil { outcomes.count == 2 }
        #expect(outcomes == [.failed, .failed])
        #expect(!model.isExporting)
        #expect(model.outputAfterReview == nil)
        #expect(model.toast?.systemImage == "exclamationmark.triangle")
        #expect(fixture.laidOut().isEmpty)
    }

    @Test(
        "ウェブからの出力は写しを一度だけ取り、刷り台の冊子ができてから一度だけ出力する",
        arguments: [DocumentViewModel.Output.exportPDF, .print(quick: false), .print(quick: true)])
    func capturedOutputUsesPrintLayout(output: DocumentViewModel.Output) async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.window = nil
        var outputs: [(DocumentViewModel.Output, RenderResult)] = []
        model.outputOverride = { outputs.append(($0, $1)) }
        TestFixtures.confirmPrintOutputs(in: model)
        model.layoutID = PrintLayout.a4BookletA5.id
        let requestsBefore = fixture.requests().count
        switch output {
        case .exportPDF: model.exportPDF()
        case .exportReadingPDF: model.exportReadingPDF()
        case .additional(let kind): model.exportReading(kind)
        case .print(let quick): model.printDocument(quick: quick)
        case .manualDuplex: model.printDocument(intent: .manualDuplex)
        }
        #expect(model.outputAfterReview == output)
        #expect(outputs.isEmpty)
        #expect(!model.canOutput)
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        fixture.snapshots.resolve(.captured(HTMLSnapshot(html: "<p>Booklet copy</p>")))
        // The tray lays out the same pages as the view mode, so the copy is laid out once, already as the booklet's
        // pages, and the output follows that one render.
        try await waitUntil { model.mode == .print && !model.isRendering && !model.isCapturingWeb }
        #expect(fixture.snapshots.requestCount == 1)
        #expect(fixture.requests().count == requestsBefore + 1)
        #expect(model.renderedSettings?.layout == .a4BookletA5)
        #expect(model.printResult?.layout == .a4BookletA5)
        #expect(model.outputAfterReview == nil)
        #expect(model.canOutput)
        #expect(!model.isExporting)
        #expect(outputs.count == 1)
        let (executed, result) = try #require(outputs.first)
        #expect(executed == output)
        #expect(result.layout == .a4BookletA5)
        #expect(result.id == model.printResult?.id)

        // Another completed render must not execute the consumed request again.
        model.render()
        try await waitUntil { !model.isRendering }
        #expect(outputs.count == 1)
    }

    @Test("ウェブや紙面の写しと A4 片面の用紙が変わらなければ出力を組版待ちに残さない", arguments: [false, true])
    func unchangedCaptureResumesOutput(fromPaper: Bool) async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.window = nil
        var outputs: [(DocumentViewModel.Output, RenderResult)] = []
        model.outputOverride = { outputs.append(($0, $1)) }
        let snapshot = HTMLSnapshot(html: "<p>Same copy</p>")
        model.captureWeb { _ in }
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        fixture.snapshots.resolve(.captured(snapshot))
        try await waitUntil { !model.isRendering && !model.isCapturingWeb }
        let requestsBefore = fixture.requests().count
        if fromPaper {
            model.setHTMLPresentation(.paper)
            model.captureWeb { _ in }
        }
        model.exportPDF()
        #expect(outputs.isEmpty)
        try await waitUntil { fixture.snapshots.requestCount == 2 }
        fixture.snapshots.resolve(.captured(snapshot))
        try await waitUntil { model.mode == .print && !model.isCapturingWeb && model.canOutput }
        #expect(model.outputAfterReview == nil)
        #expect(fixture.requests().count == requestsBefore)
        #expect(model.canOutput)
        #expect(!model.isExporting)
        #expect(outputs.count == 1)
        #expect(outputs.first?.0 == .exportPDF)
        #expect(outputs.first?.1.layout == .a4Single)
    }

    @Test("写しに失敗したら紙面のまま出力を止め、出力を頼むと写し直し、写し直せたら出力できる")
    func failedCopyBlocksOutputUntilRecaptured() async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.setHTMLPresentation(.paper)
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        fixture.snapshots.resolve(.failed)
        try await waitUntil { !model.isCapturingWeb }
        #expect(model.htmlPresentation == .paper)
        #expect(model.webCaptureFailed)
        #expect(!model.canOutput)
        #expect(model.toast?.action == .retryWebCapture)

        // A library/theme refresh does not replace the live page or repair its failed capture.
        model.reloadLibrary()
        try await waitUntil { !model.isCheckingSourceForOutput && !model.isRendering }
        #expect(model.webCaptureFailed)
        #expect(!model.canOutput)

        model.exportPDF()
        try await waitUntil { fixture.snapshots.requestCount == 2 }
        fixture.snapshots.resolve(.failed)
        try await waitUntil { !model.isCapturingWeb }
        #expect(!model.isExporting)
        #expect(!model.canOutput)

        model.retryWebCapture()
        try await waitUntil { fixture.snapshots.requestCount == 3 }
        fixture.snapshots.resolve(.captured(HTMLSnapshot(html: "<p>Retry</p>")))
        try await waitUntil { !model.isCapturingWeb && model.result != nil && !model.isRendering }
        #expect(!model.webCaptureFailed)
        #expect(model.canExportReadingPDF)
        #expect(fixture.laidOut() == ["<p>Retry</p>"])
    }

    @Test("確認したプリセットがWebのスクリプトを止めても、現在の原稿の写しから紙を作る")
    func applyingReviewedPresetKeepsTheLiveCopy() async throws {
        let fixture = try await fixture(html: "<!doctype html><body><p>File text</p></body>")
        defer { fixture.close() }
        let model = fixture.model
        model.preferences.allowsJavaScript = true
        model.presetID = "none"
        let file = try #require(model.fileURL)
        fixture.window.contentView = model.web.container
        model.web.show(file, allowsJavaScript: true)
        try await waitUntil(seconds: 20) { model.web.state == .live }
        #expect(model.web.allowsJavaScript == true)
        model.reviewSmartRemoval()
        model.choosePreset("clean")
        model.openReviewedPaper()
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        #expect(model.presetID == "none")
        #expect(model.showsWeb)
        let html = "<p>Edited in live page</p>"
        fixture.snapshots.resolve(.captured(HTMLSnapshot(html: html)))
        try await waitUntil { !model.showsWeb && !model.isCapturingWeb && !model.isRendering }
        #expect(model.presetID == "clean")
        #expect(model.web.webView == nil)
        #expect(fixture.laidOut().last == html)
        #expect(model.rendersSnapshot)
    }

    @Test("紙面を見ている間に JavaScript を止めると、残しておいたページも止めて、次は止めた設定で開く")
    func javaScriptSettingReachesTheKeptPage() async throws {
        let fixture = try await fixture(html: "<!doctype html><body><script>window.ran = true</script></body>")
        defer { fixture.close() }
        let model = fixture.model
        let file = try #require(model.fileURL)
        // As in the app, the page first loads on screen (Web), then leaves the window while paper shows.
        model.web.container.frame = NSRect(x: 0, y: 0, width: 600, height: 800)
        fixture.window.contentView = model.web.container
        fixture.window.orderFrontRegardless()
        model.web.show(file, allowsJavaScript: true)
        // A web content process may start slowly on a busy machine.
        try await waitUntil(seconds: 20) { model.web.webView?.url != nil && model.web.webView?.isLoading == false }
        let ranBefore = try await model.web.webView?.evaluateJavaScript("typeof window.ran") as? String
        #expect(ranBefore == "boolean")
        model.setHTMLPresentation(.paper)
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        fixture.snapshots.resolve(.notLoaded)
        try await waitUntil { !model.isCapturingWeb }
        fixture.window.contentView = nil

        model.preferences.allowsJavaScript = false
        model.javaScriptSettingDidChange()
        #expect(model.web.webView == nil)

        fixture.window.contentView = model.web.container
        model.web.show(file, allowsJavaScript: model.preferences.allowsJavaScript)
        try await waitUntil(seconds: 20) { model.web.webView?.url != nil && model.web.webView?.isLoading == false }
        let ran = try await model.web.webView?.evaluateJavaScript("typeof window.ran") as? String
        #expect(ran == "undefined")
    }

    private func isFile(_ request: PaginationRequest?) -> Bool {
        if case .file? = request?.source { return true }
        return false
    }

    @Test("ウェブから刷り台に入ると今の状態を刷り、最初の状態に切り替えるとファイルから組み、戻ると今の状態に戻る")
    func originalOrCurrentState() async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        #expect(!model.offersOriginalPage)
        model.enterPrintMode()
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        fixture.snapshots.resolve(.captured(HTMLSnapshot(html: "<p>Now</p>")))
        try await waitUntil { model.mode == .print && model.canOutput }
        #expect(model.offersOriginalPage)
        #expect(model.rendersSnapshot)
        #expect(fixture.laidOut() == ["<p>Now</p>"])

        model.setPrintsOriginalPage(true)
        #expect(!model.canOutput)
        try await waitUntil { model.canOutput }
        #expect(!model.rendersSnapshot)
        #expect(isFile(fixture.requests().last))

        model.exitPrintMode()
        #expect(!model.printsOriginalPage)
        try await waitUntil { model.mode == .view && model.isUpToDate }
        #expect(model.rendersSnapshot)
        #expect(fixture.laidOut() == ["<p>Now</p>", "<p>Now</p>"])
    }

    @Test("写しに閉じた折りたたみがあると数を知らせ、開いて刷ると写しの組版だけで開き、刷り台を出ると閉じたままに戻る")
    func openClosedDetails() async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.setHTMLPresentation(.paper)
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        fixture.snapshots.resolve(
            .captured(HTMLSnapshot(html: "<details><summary>Q</summary>A</details>", closedDetailsCount: 3)))
        try await waitUntil { !model.isCapturingWeb && model.isUpToDate }
        #expect(model.closedDetailsCount == 3)
        model.enterPrintMode()
        try await waitUntil { model.mode == .print }
        let before = fixture.requests().count

        model.setOpensClosedDetails(true)
        #expect(model.renderSettings?.opensDetails == true)
        #expect(!model.isUpToDate)
        model.render()
        try await waitUntil { model.canOutput }
        let request = try #require(fixture.requests().last)
        #expect(fixture.requests().count == before + 1)
        let preparation = try #require(request.preparationScript)
        let openingDetails = try #require(preparation.range(of: HTMLSnapshotScript.openDetailsJavaScript))
        let checkingImages = try #require(preparation.range(of: "for (const el of document.querySelectorAll('img'))"))
        // Preparation may be wrapped, but hidden content must be opened before checking its images.
        #expect(openingDetails.upperBound <= checkingImages.lowerBound)
        if case .snapshot = request.source {} else { Issue.record("開くのは写しの組版") }

        // The original page has its own details; the count is that of the copy.
        model.setPrintsOriginalPage(true)
        #expect(model.closedDetailsCount == 0)
        #expect(model.renderSettings?.opensDetails == false)
        model.setPrintsOriginalPage(false)

        model.exitPrintMode()
        #expect(!model.opensClosedDetails)
        #expect(model.renderSettings?.opensDetails == false)
    }

    @Test("ウェブで文書が印刷を頼むと刷り台を開き、紙面のときは何もしない")
    func pagePrintRequest() async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.windowActiveOverride = true
        model.setHTMLPresentation(.paper)
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        fixture.snapshots.resolve(.notLoaded)
        try await waitUntil { !model.isCapturingWeb }
        model.pageDidRequestPrint()
        #expect(model.mode == .view)
        #expect(fixture.snapshots.requestCount == 1)

        model.setHTMLPresentation(.web)
        model.pageDidRequestPrint()
        try await waitUntil { fixture.snapshots.requestCount == 2 }
        fixture.snapshots.resolve(.notLoaded)
        try await waitUntil { model.mode == .print }
        #expect(model.mode == .print)
    }

    @Test("後ろの窓の文書が印刷を頼んでも刷り台を開かない")
    func backgroundWindowCannotPrint() async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.windowActiveOverride = false
        model.pageDidRequestPrint()
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.mode == .view)
        #expect(!model.isCapturingWeb)
        #expect(fixture.snapshots.requestCount == 0)
    }

    @Test("写しの途中と刷り台での印刷の依頼は重ねず、刷り台は 1 回だけ開く")
    func repeatedRequestsDuringCapture() async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.windowActiveOverride = true
        for _ in 0..<5 { model.pageDidRequestPrint() }
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        var outcomes: [DocumentViewModel.CaptureOutcome] = []
        model.captureWeb { outcomes.append($0) }
        fixture.snapshots.resolve(.notLoaded)
        try await waitUntil { model.mode == .print }
        // Only the tray's own wait and this one were queued for the copy.
        #expect(outcomes == [.ready])
        for _ in 0..<5 { model.pageDidRequestPrint() }
        try await Task.sleep(for: .milliseconds(100))
        #expect(fixture.snapshots.requestCount == 1)
        #expect(model.mode == .print)
    }

    @Test("写し直しを待つ間にページが印刷を頼んだら、その写しに合流して刷り台を 1 回だけ開く")
    func requestDuringRetryJoinsTheCopy() async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.windowActiveOverride = true
        model.pageDidRequestPrint()
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        fixture.snapshots.resolve(.failed)
        try await waitUntil { !model.isCapturingWeb }
        #expect(model.mode == .view && model.webCaptureFailed)
        model.retryWebCapture()
        try await waitUntil { fixture.snapshots.requestCount == 2 }
        // The copy in flight is the retry's, which opens no tray by itself.
        for _ in 0..<3 { model.pageDidRequestPrint() }
        try await Task.sleep(for: .milliseconds(100))
        #expect(fixture.snapshots.requestCount == 2)
        #expect(model.mode == .view)
        fixture.snapshots.resolve(.captured(HTMLSnapshot(html: "<p>Retry</p>")))
        try await waitUntil { model.mode == .print }
        #expect(fixture.snapshots.requestCount == 2)
    }

    @Test("ライブ表示の読み取りの拒否はその読み込みにだけ付き、読み込み直すと許可の入口が消える")
    func liveRefusalBelongsToItsLoad() async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.web.startNavigation = { _, _, _ in NSObject() }
        model.web.show(fixture.directory.appendingPathComponent("page.html"), allowsJavaScript: false)
        defer { model.web.close() }
        model.web.onFolderAccessRequired?(fixture.directory)
        #expect(model.needsFolderAccess)
        #expect(model.toast?.action == .allowFolderAccess)
        model.web.reload()
        #expect(!model.needsFolderAccess)
        // Nothing is refused any more, so the notice asks for no folder either.
        #expect(model.toast?.action != .allowFolderAccess)
    }

    @Test("プロセスが終わったページは、失敗の通知の「もう一度試す」で一度だけ読み込み直す")
    func retryReloadsAnEndedPage() async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.web.startNavigation = { _, _, _ in NSObject() }
        model.web.show(fixture.directory.appendingPathComponent("page.html"), allowsJavaScript: false)
        defer { model.web.close() }
        model.web.webViewWebContentProcessDidTerminate(try #require(model.web.webView))
        model.setHTMLPresentation(.paper)
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        fixture.snapshots.resolve(.failed)
        try await waitUntil { !model.isCapturingWeb }
        // Asking for output copies again without loading the page.
        model.exportPDF()
        try await waitUntil { fixture.snapshots.requestCount == 2 }
        fixture.snapshots.resolve(.failed)
        try await waitUntil { !model.isCapturingWeb }
        #expect(model.web.state == .ended && model.web.loadCount == 1)
        model.retryWebCapture()
        #expect(model.web.state == .reloading && model.web.loadCount == 2)
        try await waitUntil { fixture.snapshots.requestCount == 3 }
        fixture.snapshots.resolve(.failed)
        try await waitUntil { !model.isCapturingWeb }
    }

    @Test("印刷を頼んだあと、写しを待つ間に削除箇所の確認を選んだら、写しが届いても刷り台を開かない")
    func reviewWithdrawsTheTray() async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.windowActiveOverride = true
        model.setSmartRemoval(enabled: true)
        try await waitUntil { model.result != nil && !model.isRendering }
        model.enterPrintMode()
        // A second request while the first waits adds nothing.
        model.enterPrintMode()
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        model.reviewSmartRemoval()
        fixture.snapshots.resolve(.captured(HTMLSnapshot(html: "<p>Review</p>")))
        try await waitUntil { !model.isCapturingWeb && model.result != nil && !model.isRendering }
        try await Task.sleep(for: .milliseconds(100))
        #expect(model.mode == .view)
        #expect(model.showsWeb)
        #expect(model.isReviewingWebRemoval)
        #expect(fixture.snapshots.requestCount == 1)
    }

    @Test("横長のスライドだったページのプロセスが終わり、ふつうの HTML として読み込み直すと、スライドの寸法は印刷に残らない")
    func recoveryForgetsTheSlides() async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        // The sandboxed page takes a new web view when it is loaded again; the load itself is held.
        model.web.isSandboxed = { true }
        model.web.startNavigation = { _, _, _ in NSObject() }
        model.web.show(fixture.directory.appendingPathComponent("page.html"), allowsJavaScript: false)
        defer { model.web.close() }
        model.web.slideFactsDidArrive(
            """
            {"viewportWidth":1280,"viewportHeight":720,"groups":[{"members":[
            {"width":1280,"height":720,"fixed":true,"visible":0,"x":0,"y":0,"boxWidth":0,"boxHeight":0},
            {"width":1280,"height":720,"fixed":true,"visible":1,"x":0,"y":0,"boxWidth":1280,"boxHeight":720}]}]}
            """)
        try #require(model.slideDeck?.size == CGSize(width: 1280, height: 720))
        try #require(model.renderSettings?.slides != nil)
        var restarts = 0
        let restart = model.web.onRestart
        model.web.onRestart = {
            restarts += 1
            restart?()
        }
        model.web.webViewWebContentProcessDidTerminate(try #require(model.web.webView))
        #expect(model.slideDeck != nil)
        model.web.reloadEndedPage()
        // The page loaded next is an ordinary one and reports no slides of its own.
        #expect(model.web.state == .reloading)
        #expect(model.slideDeck == nil)
        #expect(model.renderSettings?.slides == nil)
        #expect(restarts == 0)
    }

    @Test("刷り台を閉じている途中に文書が印刷を頼んでも、刷り台へ戻さない")
    func requestRightAfterReturning() async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.windowActiveOverride = true
        model.enterPrintMode()
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        fixture.snapshots.resolve(.notLoaded)
        try await waitUntil { model.mode == .print }
        model.exitPrintMode()
        // While the tray is closing, the page cannot send the reader back.
        model.pageDidRequestPrint()
        #expect(fixture.snapshots.requestCount == 1)
        try await waitUntil { model.mode == .view }
        #expect(model.mode == .view)
    }

    @Test("⌃⌘P はウェブと紙面を入れ替え、刷り台では何もしない")
    func toggleShortcut() async throws {
        let fixture = try await fixture()
        defer { fixture.close() }
        let model = fixture.model
        model.toggleHTMLPresentation()
        #expect(model.htmlPresentation == .paper)
        try await waitUntil { fixture.snapshots.requestCount == 1 }
        fixture.snapshots.resolve(.notLoaded)
        try await waitUntil { !model.isCapturingWeb }
        model.toggleHTMLPresentation()
        #expect(model.htmlPresentation == .web)
        model.toggleHTMLPresentation()
        try await waitUntil { fixture.snapshots.requestCount == 2 }
        fixture.snapshots.resolve(.notLoaded)
        try await waitUntil { !model.isCapturingWeb }
        model.enterPrintMode()
        try await waitUntil { model.mode == .print }
        model.toggleHTMLPresentation()
        #expect(model.htmlPresentation == .paper)
    }
}

@MainActor
struct HTMLPresentationMenuTests {
    @Test("表示メニューに ⌃⌘P のウェブ / 紙面の切り替えが 1 つある")
    func menuItem() throws {
        let items = (NSApp.mainMenu?.items ?? []).flatMap { $0.submenu?.items ?? [] }
        let toggles = items.filter { $0.keyEquivalent == "p" && $0.keyEquivalentModifierMask == [.control, .command] }
        #expect(toggles.count == 1)
        let item = try #require(toggles.first)
        let title = String(localized: "Show as Paper")
        #expect(items.filter { $0.title == title }.count == 1)
        #expect(item.title == title)
        #expect(item.menu === NSApp.mainMenu?.item(at: 3)?.submenu)
    }
}
