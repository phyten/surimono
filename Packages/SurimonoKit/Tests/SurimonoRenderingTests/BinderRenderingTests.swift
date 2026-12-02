import AppKit
import ImageIO
import PDFKit
import SurimonoCore
import SurimonoRendering
import Testing

@MainActor
struct BinderRenderingTests {
    private var settings: RenderSettings {
        RenderSettings(
            layout: .a4Single, theme: PrintTheme(id: "test", name: "Test", css: ""),
            preset: HTMLCleanupPreset(id: "none", name: "None"))
    }

    private func children() throws -> [DocumentSource] {
        [
            DocumentSource(
                data: Data("# First".utf8), fileURL: URL(fileURLWithPath: "/fixture/a.md"), format: .markdown),
            DocumentSource(
                data: try #require(RenderingFixtures.pdf(count: 2).dataRepresentation()),
                fileURL: URL(fileURLWithPath: "/fixture/b.pdf"), format: .pdf),
            DocumentSource(
                data: try RenderingFixtures.image(), fileURL: URL(fileURLWithPath: "/fixture/c.tiff"), format: .image),
        ]
    }

    @Test("合本の並べ替えでは子を再利用し、外してから戻した子だけを組み直す")
    func binderChildCacheFollowsMembership() async throws {
        let renderer = DocumentRenderer(paginate: { try RenderingFixtures.pdf(size: $0.pageSize) })
        let a = DocumentSource(data: Data("Alpha".utf8), format: .plainText)
        let b = DocumentSource(data: Data("Bravo".utf8), format: .plainText)
        let c = DocumentSource(data: Data("Charlie".utf8), format: .plainText)
        _ = try await renderer.prepare(.binder([a, b, c]), settings: settings)
        #expect(renderer.binderChildRenderCount == 3)
        _ = try await renderer.prepare(.binder([c, b, a]), settings: settings)
        #expect(renderer.binderChildRenderCount == 3)
        _ = try await renderer.prepare(.binder([a, c]), settings: settings)
        #expect(renderer.binderChildRenderCount == 3)
        _ = try await renderer.prepare(.binder([a, b, c]), settings: settings)
        #expect(renderer.binderChildRenderCount == 4)
    }

    @Test("縦長の画像を含む合本は、画像を分けるかを切り替えると組み直す", .timeLimit(.minutes(1)))
    func binderFollowsTallImageChoice() async throws {
        let context = try #require(
            CGContext(
                data: nil, width: 300, height: 3000, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 0.3, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 300, height: 3000))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        let binder = DocumentSource.binder([
            DocumentSource(
                data: try #require(RenderingFixtures.pdf(count: 1).dataRepresentation()),
                fileURL: URL(fileURLWithPath: "/fixture/a.pdf"), format: .pdf),
            DocumentSource(data: data as Data, fileURL: URL(fileURLWithPath: "/fixture/tall.png"), format: .image),
        ])
        let renderer = DocumentRenderer()
        var settings = settings
        let split = try await renderer.prepare(binder, settings: settings).logicalDocument.pageCount
        settings.splitsTallImages = false
        let fitted = try await renderer.prepare(binder, settings: settings).logicalDocument.pageCount
        #expect(split > 2)
        #expect(fitted == 2)
    }

    @Test("合本の子は親の目次設定を引き継がず、その形式の既定を変えた子だけ組み直す")
    func childContents() async throws {
        let wiki = DocumentSource(
            data: Data("__FORCETOC__\n== Alpha ==\n__TOC__\n== Bravo ==".utf8), format: .mediawiki)
        let md = DocumentSource(data: Data("# First\n\n# Last".utf8), format: .markdown)
        var lists: [Int] = []
        let renderer = DocumentRenderer(paginate: { request in
            if case .html(let html, _) = request.source {
                lists.append(html.components(separatedBy: "<nav class=\"toc\"").count - 1)
                #expect(!html.contains("nav.toc { display: none"))
            }
            return try RenderingFixtures.pdf(size: request.pageSize)
        })
        var settings = settings
        settings.finish.legacyPresetContents.mode = .front
        settings.formatReading.set(.outline(present: true, depth: .all), for: .tableOfContents, format: .mediawiki)
        let binder = DocumentSource.binder([wiki, md])
        _ = try await renderer.prepare(binder, settings: settings)
        #expect(lists == [1, 0])
        settings.formatReadingDefaults.set(
            .outline(present: true, depth: .all), for: .tableOfContents, format: .quarto)
        _ = try await renderer.prepare(binder, settings: settings)
        #expect(renderer.logicalRenderCount == 1 && lists == [1, 0])
        settings.formatReadingDefaults.set(
            .outline(present: true, depth: .all), for: .tableOfContents, format: .markdown)
        let result = try await renderer.prepare(binder, settings: settings)
        #expect(renderer.logicalRenderCount == 2 && lists == [1, 0, 1])
        #expect(result.logicalDocument.pageCount == 2 && result.addedContentsPages == 0)
    }

    @Test("同形式の自由な章だけ再組版し、原稿サイズを指定した章と別形式のPDFは同じ紙面を再利用する")
    func memberScopeAndFileInstructions() async throws {
        let renderer = DocumentRenderer()
        let freeURL = URL(fileURLWithPath: "/fixture/free.md")
        let fixedURL = URL(fileURLWithPath: "/fixture/fixed.md")
        let pdfURL = URL(fileURLWithPath: "/fixture/fixed.pdf")
        let body = "# Lighthouse\n\nA lantern above the sea."
        let free = DocumentSource(data: Data(body.utf8), fileURL: freeURL, format: .markdown)
        let fixed = DocumentSource(
            data: Data(("---\nsurimono:\n  text-size: 100%\n---\n" + body).utf8),
            fileURL: fixedURL, format: .markdown)
        let pdf = DocumentSource(
            data: try #require(RenderingFixtures.pdf().dataRepresentation()), fileURL: pdfURL, format: .pdf)
        var settings = settings
        let source = DocumentSource.binder([free, pdf, fixed])
        let before = try await renderer.prepare(source, settings: settings)
        let original = try #require(before.binderDocuments[freeURL]?.findString("lantern", withOptions: []).first)
        let oldWidth = try #require(original.pages.first.map { original.bounds(for: $0).width })
        let originalCount = renderer.binderChildRenderCount
        settings.memberOpening[.markdown, default: .init()].textScale = 1.7
        let after = try await renderer.prepare(source, settings: settings)
        #expect(renderer.binderChildRenderCount == originalCount + 1)
        let enlarged = try #require(after.binderDocuments[freeURL]?.findString("lantern", withOptions: []).first)
        #expect(try #require(enlarged.pages.first.map { enlarged.bounds(for: $0).width }) > oldWidth * 1.3)
        #expect(before.binderDocuments[fixedURL] === after.binderDocuments[fixedURL])
        #expect(before.binderDocuments[pdfURL] === after.binderDocuments[pdfURL])
        #expect(after.memberInstructions[fixedURL]?.hasTextSize == true)
        #expect(after.memberInstructions[freeURL]?.count == 0)
    }

    @Test("同じ合本でもソース文書は指定した行だけに番号を描く")
    func sourceNumberedLines() async throws {
        var html = ""
        let renderer = DocumentRenderer(paginate: { request in
            if case .html(let page, _) = request.source { html = page }
            return try RenderingFixtures.pdf(size: request.pageSize)
        })
        let source = DocumentSource(
            data: Data((1...7).map { "let item\($0) = \($0)" }.joined(separator: "\n").utf8),
            fileURL: URL(fileURLWithPath: "/fixture/sample.swift"), format: .plainText)
        var settings = settings
        settings.code.block.lineNumbers = .none
        settings.memberOpening[.plainText, default: .init()].sourceNumbers = .everyFive
        _ = try await renderer.prepare(.binder([source]), settings: settings)
        let numbers = html.components(separatedBy: "class=\"source-no\"").count - 1
        #expect(numbers == 1)
        #expect(html.contains("<use href=\"#sd5\"/>"))
    }

    @Test("入れ子の合本でも孫の形式に必要な既定と上書きを残す")
    func nestedMemberSettings() throws {
        let leaf = DocumentSource(data: Data("one\ntwo".utf8), format: .markdown)
        let group = DocumentSource.binder([leaf])
        var settings = settings
        settings.memberOpening[.markdown, default: .init()].textScale = 1.6
        settings.memberOpening[.csv, default: .init()].keepTables = true
        settings.memberReading.set(.toggle(true), for: .preserveBreaks, format: .markdown)
        let nested = settings.settingsForBinderChild(group)
        #expect(nested.memberReading == settings.memberReading && nested.memberOpening[.csv] == nil)
        let page = nested.settingsForBinderChild(leaf)
        #expect(page.textScale == 1.6 && page.formatReading == settings.memberReading)
    }

    @Test("合本の先頭位置は文書間の白紙を含みキャッシュでも残る")
    func pageStarts() async throws {
        let renderer = DocumentRenderer()
        let a = URL(fileURLWithPath: "/fixture/a.pdf")
        let b = URL(fileURLWithPath: "/fixture/b.pdf")
        let data = try #require(RenderingFixtures.pdf().dataRepresentation())
        let source = DocumentSource.binder([a, b].map { DocumentSource(data: data, fileURL: $0, format: .pdf) })
        var settings = settings
        settings.binderStartsOnFront = true
        for _ in 0..<2 {
            let prepared = try await renderer.prepare(source, settings: settings)
            #expect(prepared.binderPageStarts == [a: 0, b: 2])
            #expect(prepared.blankPages == [1])
        }
    }

    @Test("合本のHTML本文は外部更新から独立し隣の画像とスクリプトを読み込める", .timeLimit(.minutes(1)))
    func htmlSnapshotWebKit() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("article.html")
        let html = "<p>Before</p><img src='image.tiff'><script src='script.js'></script>"
        try Data(html.utf8).write(to: file)
        try RenderingFixtures.image().write(to: directory.appendingPathComponent("image.tiff"))
        try Data("document.body.append('ScriptLoaded');".utf8).write(to: directory.appendingPathComponent("script.js"))
        var child = DocumentSource(data: Data(html.utf8), fileURL: file, format: .html)
        child.allowedResourceFolders = [directory]
        let source = DocumentSource.binder([child])
        let renderer = DocumentRenderer(isSandboxed: { true })
        var settings = settings
        settings.allowsJavaScriptInHTML = true
        let first = try await renderer.prepare(source, settings: settings)
        #expect(first.logicalDocument.string?.contains("Before") == true)
        #expect(first.logicalDocument.string?.contains("ScriptLoaded") == true)
        #expect(first.issues.isEmpty && first.requiredFolderAccess == nil)
        try Data("<p>After</p>".utf8).write(to: file)
        settings.options.marginsInMillimeters = 11
        let changed = try await renderer.prepare(source, settings: settings)
        #expect(changed.logicalDocument.string?.contains("Before") == true)
        #expect(changed.logicalDocument.string?.contains("After") == false)
        #expect(changed.logicalDocument.string?.contains("ScriptLoaded") == true)
        #expect(changed.issues.isEmpty && changed.requiredFolderAccess == nil)
        var refreshed = DocumentSource(data: try Data(contentsOf: file), fileURL: file, format: .html)
        refreshed.allowedResourceFolders = [directory]
        let reloaded = try await renderer.prepare(.binder([refreshed]), settings: settings)
        #expect(reloaded.logicalDocument.string?.contains("After") == true)
        #expect(reloaded.logicalDocument.string?.contains("Before") == false)
    }

    @Test("合本の自動方向は子のページの多数決で両面と2アップへ反映する", arguments: [PrintLayout.a4Duplex, .a3TwoUp])
    func automaticOrientation(layout: PrintLayout) async throws {
        for (portraitCount, landscapeCount, expected) in [
            (0, 2, PaperOrientation.landscape), (2, 4, .landscape), (4, 2, .portrait), (2, 2, .portrait),
        ] {
            var children: [DocumentSource] = []
            for (count, size) in [
                (portraitCount, CGSize(width: 200, height: 400)),
                (landscapeCount, CGSize(width: 400, height: 200)),
            ] {
                for pages in count == 2 ? [1, 1] : (count == 0 ? [] : [count]) {
                    let pdf = try RenderingFixtures.pdf(count: pages, size: size)
                    children.append(DocumentSource(data: try #require(pdf.dataRepresentation()), format: .pdf))
                }
            }
            var settings = settings
            settings.layout = layout
            let renderer = DocumentRenderer()
            let source = DocumentSource.binder(children)
            let result = try await renderer.render(source, settings: settings)
            #expect(result.resolvedOrientation == expected)
            let sheetOrientation: PaperOrientation =
                layout == .a4Duplex
                ? expected : (expected == .landscape ? .portrait : .landscape)
            #expect(result.sheetOrientations.allSatisfy { $0 == sheetOrientation })
            let childCount = renderer.binderChildRenderCount
            settings.binderStartsOnFront = true
            let padded = try await renderer.render(source, settings: settings)
            #expect(padded.resolvedOrientation == expected)
            #expect(renderer.binderChildRenderCount == childCount)
            settings.paperOrientation = .portrait
            #expect(try await renderer.prepare(source, settings: settings).resolvedOrientation == .portrait)
            settings.paperOrientation = .landscape
            #expect(try await renderer.prepare(source, settings: settings).resolvedOrientation == .landscape)
            settings.layout = .a4BookletA5
            let booklet = try await renderer.render(source, settings: settings)
            #expect(booklet.resolvedOrientation == .portrait)
            #expect(booklet.sheetOrientations.allSatisfy { $0 == .landscape })
        }
    }

    @Test("合本の自動方向は子のCropBoxと回転を反映する")
    func croppedOrientation() async throws {
        let pdf = try RenderingFixtures.pdf(count: 2, size: CGSize(width: 400, height: 400))
        pdf.page(at: 0)?.setBounds(CGRect(x: 20, y: 30, width: 300, height: 100), for: .cropBox)
        pdf.page(at: 1)?.setBounds(CGRect(x: 20, y: 30, width: 100, height: 300), for: .cropBox)
        pdf.page(at: 1)?.rotation = 90
        let source = DocumentSource.binder([DocumentSource(data: try #require(pdf.dataRepresentation()), format: .pdf)])
        var settings = settings
        settings.layout = .a4Duplex
        let result = try await DocumentRenderer().render(source, settings: settings)
        #expect(result.resolvedOrientation == .landscape)
        #expect(result.sheetOrientations == [.landscape, .landscape])
    }

    @Test("合本のHTMLは読み込み済み本文を使い相対リソースの許可とJavaScript設定を保つ", arguments: [false, true])
    func loadedHTML(sandboxed: Bool) async throws {
        var requests: [PaginationRequest] = []
        let renderer = DocumentRenderer(
            isSandboxed: { sandboxed },
            paginate: { request in
                requests.append(request)
                return try RenderingFixtures.pdf()
            })
        let file = URL(fileURLWithPath: "/fixture/article.html")
        let folder = URL(fileURLWithPath: "/fixture/assets")
        let html = "<p>Loaded</p><img src='assets/image.png'>"
        var child = DocumentSource(data: Data(html.utf8), fileURL: file, format: .html)
        child.allowedResourceFolders = [folder]
        var settings = settings
        settings.allowsJavaScriptInHTML = true
        _ = try await renderer.prepare(.binder([child]), settings: settings)
        settings.preset = HTMLCleanupPreset(id: "no-script", name: "No script", disablesJavaScript: true)
        _ = try await renderer.prepare(.binder([child]), settings: settings)
        #expect(requests.map(\.allowsJavaScript) == [true, false])
        for request in requests {
            guard case .sandboxed(let loaded, let access, _) = request.source else {
                Issue.record("HTMLをファイルから再取得している")
                return
            }
            #expect(loaded == html)
            #expect(access.documentURL == file)
            #expect(access.folders == (sandboxed ? [folder] : [file.deletingLastPathComponent()]))
        }
    }

    @Test("MarkdownとPDFと画像を順に結合し白紙は文書間だけに入る", .timeLimit(.minutes(1)))
    func mixed() async throws {
        let children = try children()
        let renderer = DocumentRenderer()
        var settings = settings
        let result = try await renderer.render(.binder(children), settings: settings)
        #expect(result.logicalDocument.pageCount == 4)
        #expect(result.logicalDocument.page(at: 0)?.string?.contains("First") == true)
        let child = try #require(PDFDocument(data: children[1].data))
        for index in 1...2 {
            let text = try #require(result.logicalDocument.page(at: index)?.string)
            let original = try #require(child.page(at: index - 1)?.string)
            if #available(macOS 26, *) {
                #expect(text == original)
            } else {
                #expect(text == original || text + "\n" == original)
            }
        }
        settings.binderStartsOnFront = true
        let front = try await renderer.render(.binder(children), settings: settings)
        #expect(front.logicalDocument.pageCount == 5)
        #expect((front.logicalDocument.page(at: 1)?.string ?? "").isEmpty)
        #expect(front.logicalDocument.page(at: 2)?.string == result.logicalDocument.page(at: 1)?.string)
    }

    @Test("文字を持つPDFは合本の論理ページと書き出した用紙でも文字を選択できる", arguments: [PrintLayout.a4Single, .a4BookletA5])
    func preservesText(layout: PrintLayout) async throws {
        let original = try RenderingFixtures.pdf(count: 2)
        let data = try #require(original.dataRepresentation())
        let source = DocumentSource.binder([
            DocumentSource(data: data, fileURL: URL(fileURLWithPath: "/fixture/text.pdf"), format: .pdf)
        ])
        var settings = settings
        settings.layout = layout
        let result = try await DocumentRenderer().render(source, settings: settings)
        let logicalData = try #require(result.logicalDocument.dataRepresentation())
        let sheetData = try #require(result.sheetDocument.dataRepresentation())
        let logicalCopy = try #require(PDFDocument(data: logicalData))
        let exported = try #require(PDFDocument(data: sheetData))
        for (stage, document) in [
            ("original", original), ("binder", result.logicalDocument), ("reopened", logicalCopy),
            ("exported", exported),
        ] {
            #expect(document.pageCount == 2)
            for (index, expected) in ["PAGE-1", "PAGE-2"].enumerated() {
                let page = try #require(document.page(at: index))
                let text = try #require(page.string)
                #expect(text.contains(expected))
                // Check the text layer, not glyph coordinates or visible placement on the sheet.
                let selection = try #require(
                    page.selection(for: NSRange(location: 0, length: page.numberOfCharacters)))
                #expect(
                    selection.string?.contains(expected) == true,
                    "\(stage) page=\(index) characters=\(page.numberOfCharacters) utf16=\(text.utf16.count) selectionPages=\(selection.pages.count)"
                )
            }
        }
    }

    @Test("並べ替えと取り除きと表面開始では子を組版し直さず読めない子は除く")
    func cache() async throws {
        var calls = 0
        let renderer = DocumentRenderer(paginate: { _ in
            calls += 1
            return try RenderingFixtures.pdf()
        })
        let children = try children()
        let broken = DocumentSource(data: Data(), fileURL: URL(fileURLWithPath: "/fixture/broken.pdf"), format: .pdf)
        let result = try await renderer.prepare(.binder(children + [broken]), settings: settings)
        #expect(result.logicalDocument.pageCount == 4)
        #expect(result.unreadableDocumentURLs == [broken.fileURL!])
        let count = renderer.binderChildRenderCount
        let reordered = try await renderer.prepare(.binder(children.reversed()), settings: settings)
        #expect(reordered.logicalDocument.page(at: 3)?.string == result.logicalDocument.page(at: 0)?.string)
        _ = try await renderer.prepare(.binder([children[0], children[2]]), settings: settings)
        var front = settings
        front.binderStartsOnFront = true
        _ = try await renderer.prepare(.binder([children[0], children[2]]), settings: front)
        #expect(renderer.binderChildRenderCount == count)
        #expect(calls == 1)
        let changed = DocumentSource(data: Data("# Changed".utf8), fileURL: children[0].fileURL, format: .markdown)
        _ = try await renderer.prepare(.binder([changed, children[2]]), settings: front)
        #expect(calls == 2)
    }

    @Test("合本の初回組版を取り消して子を外しても、組版済みの子を組み直さない", .timeLimit(.minutes(1)))
    func reuseFinishedChildDuringCancellation() async throws {
        let (started, announce) = AsyncStream<Void>.makeStream()
        let (waiting, release) = AsyncStream<Void>.makeStream()
        var firstCalls = 0
        let renderer = DocumentRenderer(paginate: { request in
            if case .html(let html, _) = request.source, html.contains("FIRST-MANUSCRIPT") {
                firstCalls += 1
            } else {
                announce.finish()
                for await _ in waiting {}
            }
            return try RenderingFixtures.pdf()
        })
        let first = DocumentSource(data: Data("# FIRST-MANUSCRIPT".utf8), format: .markdown)
        let slow = DocumentSource(data: Data("# SECOND-MANUSCRIPT".utf8), format: .markdown)
        let initial = Task { try await renderer.prepare(.binder([first, slow]), settings: settings) }
        defer {
            initial.cancel()
            release.finish()
        }
        for await _ in started {}
        initial.cancel()
        let next = try await renderer.prepare(.binder([first]), settings: settings)
        #expect(firstCalls == 1)
        #expect(next.logicalDocument.pageCount == 1)
        release.finish()
        await #expect(throws: CancellationError.self) { _ = try await initial.value }
    }

    @Test("確定済みの合本に戻ると、取り消した追加分の仮キャッシュを解放する", .timeLimit(.minutes(1)))
    func cacheHitDropsSupersededChildren() async throws {
        let (started, announce) = AsyncStream<Void>.makeStream()
        let (waiting, release) = AsyncStream<Void>.makeStream()
        var extraCalls = 0
        let renderer = DocumentRenderer(paginate: { request in
            if case .html(let html, _) = request.source {
                if html.contains("EXTRA-MANUSCRIPT") { extraCalls += 1 }
                if html.contains("SLOW-MANUSCRIPT") {
                    announce.finish()
                    for await _ in waiting {}
                }
            }
            return try RenderingFixtures.pdf()
        })
        let first = DocumentSource(data: Data("# FIRST-MANUSCRIPT".utf8), format: .markdown)
        let extra = DocumentSource(data: Data("# EXTRA-MANUSCRIPT".utf8), format: .markdown)
        let slow = DocumentSource(data: Data("# SLOW-MANUSCRIPT".utf8), format: .markdown)
        let original = DocumentSource.binder([first])
        _ = try await renderer.prepare(original, settings: settings)
        let initial = Task { try await renderer.prepare(.binder([first, extra, slow]), settings: settings) }
        defer {
            initial.cancel()
            release.finish()
        }
        for await _ in started {}
        initial.cancel()
        _ = try await renderer.prepare(original, settings: settings)
        let next = try await renderer.prepare(.binder([first, extra]), settings: settings)
        #expect(extraCalls == 2)
        #expect(next.logicalDocument.pageCount == 2)
        release.finish()
        await #expect(throws: CancellationError.self) { _ = try await initial.value }
    }

    @Test("残った原稿を読めず合本が失敗しても、外した子の組版は再追加時に作り直す")
    func discardRemovedChildOnFailure() async throws {
        var calls = 0
        let renderer = DocumentRenderer(paginate: { _ in
            calls += 1
            return try RenderingFixtures.pdf()
        })
        let first = DocumentSource(data: Data("# FIRST-MANUSCRIPT".utf8), format: .markdown)
        let broken = DocumentSource(data: Data(), fileURL: URL(fileURLWithPath: "/fixture/broken.pdf"), format: .pdf)
        _ = try await renderer.prepare(.binder([first, broken]), settings: settings)
        await #expect(throws: DocumentRenderer.RenderingError.self) {
            _ = try await renderer.prepare(.binder([broken]), settings: settings)
        }
        let result = try await renderer.prepare(.binder([broken, first]), settings: settings)
        #expect(result.logicalDocument.pageCount == 1)
        #expect(calls == 2)
    }

    @Test("組版の入口で不正な余白が拒否された場合も、外した原稿の仮保持は復活しない")
    func discardRemovedChildBeforeReading() async throws {
        var calls = 0
        let renderer = DocumentRenderer(paginate: { _ in
            calls += 1
            return try RenderingFixtures.pdf()
        })
        let first = DocumentSource(data: Data("# FIRST-MANUSCRIPT".utf8), format: .markdown)
        let second = DocumentSource(data: Data("# SECOND-MANUSCRIPT".utf8), format: .markdown)
        _ = try await renderer.prepare(.binder([first, second]), settings: settings)
        var invalid = settings
        invalid.options.margins = PageMargins(top: 2000, left: 2000, bottom: 2000, right: 2000)
        await #expect(throws: DocumentRenderer.RenderingError.invalidMargins) {
            _ = try await renderer.prepare(.binder([second]), settings: invalid)
        }
        let result = try await renderer.prepare(.binder([second, first]), settings: settings)
        #expect(result.logicalDocument.pageCount == 2)
        #expect(calls == 3)
    }

    @Test("確定済みの合本に戻っても、その合本に属する組版済みの子を使い回す", .timeLimit(.minutes(1)))
    func cacheHitKeepsNewlyPreparedRequestedChild() async throws {
        let (started, announce) = AsyncStream<Void>.makeStream()
        let (waiting, release) = AsyncStream<Void>.makeStream()
        var firstCalls = 0
        let renderer = DocumentRenderer(paginate: { request in
            if case .html(let html, _) = request.source {
                if html.contains("FIRST-MANUSCRIPT") { firstCalls += 1 }
                if html.contains("SLOW-MANUSCRIPT") {
                    announce.finish()
                    for await _ in waiting {}
                }
            }
            return try RenderingFixtures.pdf()
        })
        let first = DocumentSource(data: Data("# FIRST-MANUSCRIPT".utf8), format: .markdown)
        let second = DocumentSource(data: Data("# SECOND-MANUSCRIPT".utf8), format: .markdown)
        let slow = DocumentSource(data: Data("# SLOW-MANUSCRIPT".utf8), format: .markdown)
        let original = DocumentSource.binder([first, second])
        _ = try await renderer.prepare(original, settings: settings)
        var invalid = settings
        invalid.options.margins = PageMargins(top: 2000, left: 2000, bottom: 2000, right: 2000)
        await #expect(throws: DocumentRenderer.RenderingError.invalidMargins) {
            _ = try await renderer.prepare(.binder([second]), settings: invalid)
        }
        let initial = Task { try await renderer.prepare(.binder([first, second, slow]), settings: settings) }
        defer {
            initial.cancel()
            release.finish()
        }
        for await _ in started {}
        initial.cancel()
        _ = try await renderer.prepare(original, settings: settings)
        _ = try await renderer.prepare(.binder([second, first]), settings: settings)
        #expect(firstCalls == 2)
        release.finish()
        await #expect(throws: CancellationError.self) { _ = try await initial.value }
    }

    @Test("子の問題は白紙を含む通しページと文書ごとの位置の鍵になる")
    func issues() async throws {
        let renderer = DocumentRenderer(paginateWithResult: { _ in
            let pdf = try RenderingFixtures.pdf()
            let annotation = PDFAnnotation(
                bounds: CGRect(x: 10, y: 10, width: 10, height: 10), forType: .link, withProperties: nil)
            annotation.url = URL(string: "surimono-issue:0")
            pdf.page(at: 0)?.addAnnotation(annotation)
            return WebPaginator.Result(
                document: pdf,
                preparationResult:
                    #"{"previous":"","issues":[{"id":"0","kind":"math","detail":"bad","locationKey":"math:0"}]}"#)
        })
        let children = try children()
        var settings = settings
        settings.binderStartsOnFront = true
        let output = try await renderer.prepare(.binder([children[1], children[0], children[0]]), settings: settings)
        #expect(output.issues.map(\.pageNumber) == [3, 5])
        #expect(Set(output.issues.map(\.id)).count == 2)
        #expect(Set(output.issues.compactMap(\.locationKey)).count == 2)
    }
    @Test("テーマとHTMLプリセットは対応する子だけを再組版しMermaidも子の経路へ渡す")
    func childSettings() async throws {
        var requests: [PaginationRequest] = []
        let renderer = DocumentRenderer(paginate: { request in
            requests.append(request)
            return try RenderingFixtures.pdf()
        })
        let markdown = DocumentSource(data: Data("```mermaid\ngraph LR; A-->B\n```".utf8), format: .markdown)
        let html = DocumentSource(data: Data("<p>HTML</p>".utf8), format: .html)
        let source = DocumentSource.binder([markdown, html])
        var settings = settings
        settings.allowsJavaScriptInHTML = true
        _ = try await renderer.prepare(source, settings: settings)
        #expect(requests.count == 2)
        #expect(requests[0].rendersMermaid)
        #expect(!requests[0].allowsJavaScript)
        #expect(requests[1].allowsJavaScript)
        settings.theme = PrintTheme(id: "other", name: "Other", css: "body { color: navy; }")
        settings.textScale = 1.5
        _ = try await renderer.prepare(source, settings: settings)
        #expect(requests.count == 3)
        #expect(requests.last?.rendersMermaid == true)
        settings.preset = HTMLCleanupPreset(id: "other", name: "Other", extraCSS: ".noise { display: none; }")
        _ = try await renderer.prepare(source, settings: settings)
        #expect(requests.count == 4)
        #expect(requests.last?.preparationScript?.contains(".noise") == true)
    }

    @Test("子の組版のキャンセルは読めない文書として握りつぶさない")
    func cancellation() async throws {
        let renderer = DocumentRenderer(paginate: { _ in throw CancellationError() })
        await #expect(throws: CancellationError.self) {
            try await renderer.prepare(
                .binder([DocumentSource(data: Data("text".utf8), format: .plainText)]), settings: settings)
        }
    }

}
