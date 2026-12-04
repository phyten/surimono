import AppKit
import PDFKit
import SurimonoCore
import SurimonoRendering
import Testing

@testable import Surimono

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct SourcePaperCopyTests {
    private func paper(
        _ text: String, name: String = "example.swift", renderer: DocumentRenderer = DocumentRenderer(), url: URL? = nil
    ) async throws -> (PaperPDFView, PDFDocument, PDFDocument) {
        let settings = RenderSettings(
            layout: .a4Single, theme: try #require(PrintThemeLibrary.load().first { $0.id == "standard" }),
            preset: HTMLCleanupPreset(id: "none", name: "None"))
        let file = DocumentSource(data: Data(text.utf8), fileURL: url, format: .plainText).named(name)
        let prepared = try await renderer.prepare(file, settings: settings)
        // Give PDFKit a viewport before it installs a selection, as in a document window.
        let view = PaperPDFView(frame: NSRect(x: 0, y: 0, width: 420, height: 594))
        view.configure(
            prepared.viewDocument, at: 0,
            options: ViewOptions(layout: .single, scrollAxis: .vertical, transition: .instant, showsCoverAlone: false),
            logicalMargin: nil, showsPageNumbers: true)
        view.layoutSubtreeIfNeeded()
        let document = try #require(view.document)
        return (view, document, prepared.viewDocument)
    }

    private func copied(_ selection: PDFSelection, on view: PaperPDFView, logical: PDFDocument, source: String) throws
        -> String
    {
        view.setCurrentSelection(selection, animate: false)
        let board = NSPasteboard(name: .init("SurimonoTests.source.\(UUID())"))
        defer { board.releaseGlobally() }
        var usedFallback = false
        view.copySelection(view.currentSelection, to: board) { usedFallback = true }
        if usedFallback {
            let detail = selectionDiagnostic(selection, on: view, logical: logical, source: source)
            try #require(!usedFallback, "原文と一致する選択で通常のコピーが呼ばれた \(detail)")
        }
        return try #require(board.string(forType: .string))
    }

    private func selectionDiagnostic(
        _ selection: PDFSelection, on view: PaperPDFView, logical: PDFDocument, source: String
    )
        -> String
    {
        func excerpt(_ text: String) -> String {
            let scalars = text.unicodeScalars
            let start = scalars.prefix(24).map { $0.escaped(asASCII: true) }.joined()
            let end = scalars.count > 24 ? "…" + scalars.suffix(20).map { $0.escaped(asASCII: true) }.joined() : ""
            return start + end
        }
        // The mapper consumes ASCII whitespace separately. Locate the first other differing UTF-16 unit,
        // even if it is far beyond the abbreviated prefix and suffix printed by xcresult.
        func ink(_ text: String) -> [UInt16] { text.utf16.filter { $0 != 32 && !(9...13).contains($0) } }
        let original = ink(source)
        func extraction(_ page: PDFPage?) -> String {
            guard let page, let text = page.string else { return "nil" }
            let units = ink(text)
            let offset = zip(units, original).prefix { $0 == $1 }.count
            let window = offset..<min(offset + 4, units.count)
            let expected = offset..<min(offset + 4, original.count)
            return
                "chars=\(page.numberOfCharacters)/\(text.utf16.count) ink[\(offset)]=\(units[window])/src\(original[expected]) \(excerpt(text))"
        }
        let page = selection.pages.first
        let index = page.flatMap { view.document?.index(for: $0) }
        let originalPage = logical.page(at: index ?? 0)
        func ranges(_ selection: PDFSelection?) -> [NSRange] {
            guard let selection, let first = selection.pages.first else { return [] }
            return (0..<min(6, selection.numberOfTextRanges(on: first))).map { selection.range(at: $0, on: first) }
        }
        var fonts = Set<String>()
        if let text = page?.attributedString {
            text.enumerateAttribute(.font, in: NSRange(location: 0, length: text.length)) { value, _, _ in
                if let font = value as? NSFont { fonts.insert(font.fontName) }
            }
        }
        let mapped = view.currentSelection.flatMap { current in
            SourcePaperText.selected(current, in: logical, logicalIndex: { view.document?.index(for: $0) })
        }
        let wholeLogicalPage = originalPage.flatMap { page in
            page.selection(for: NSRange(location: 0, length: page.numberOfCharacters))
        }.flatMap { SourcePaperText.selected($0, in: logical, logicalIndex: { logical.index(for: $0) }) }
        return
            "page=\(index ?? -1) ranges=\(ranges(selection))/\(ranges(view.currentSelection)) selected=\(excerpt(selection.string ?? "nil")) "
            + "current=\(excerpt(view.currentSelection?.string ?? "nil")) mapped=\(excerpt(mapped ?? "nil")) wholeLogical=\(excerpt(wholeLogicalPage ?? "nil")) source=\(excerpt(source)) "
            + "logical=\(extraction(originalPage)) shown=\(extraction(page ?? view.document?.page(at: 0))) "
            + "selectionPages=\(selection.pages.count)/\(view.currentSelection?.pages.count ?? 0) displayedPages=\(view.document?.pageCount ?? 0) "
            + "fonts=\(fonts.sorted()) scale=\(NSScreen.main?.backingScaleFactor ?? 0) locale=\(Locale.current.identifier)"
    }

    @Test("レンダリング済みJSONの選択位置とパスを対応させ、通常のコピーはそのまま")
    func copiesJSONPath() async throws {
        let text = #"{"items":[{"name":"alpha"},{"name":"second"}]}"#
        let (view, display, logical) = try await paper(text, name: "items.json")
        let selection = try #require(display.findString("second").first)
        view.selectsText = true
        view.setCurrentSelection(selection, animate: false)
        let menu = try #require(view.sourceLocationCopyMenu(NSMenu()))
        let action = try #require(menu.items.first { $0.identifier?.rawValue == "surimono.source.copyJSONPath" })
        let board = NSPasteboard(name: .init("SurimonoTests.source.json-path.\(UUID())"))
        defer { board.releaseGlobally() }
        #expect(view.copySourceWithLocation(from: action, to: board))
        #expect(board.string(forType: .string) == "$.items[1].name")
        #expect(try copied(selection, on: view, logical: logical, source: text) == "second")
        view.setCurrentSelection(try #require(display.findString("alpha").first), animate: false)
        #expect(!view.copySourceWithLocation(from: action, to: board))
    }

    @Test("JSONLとログは有効なJSONの行だけからパスをコピーする", arguments: ["queue.jsonl", "queue.log"])
    func copiesJSONRecordPath(name: String) async throws {
        let source = "startup\r\n\t{\"note\":\"メモ\",\"records\":[{\"job\":\"first\"},{\"job\":\"second\"}]}\r\n"
        let (view, display, _) = try await paper(source, name: name)
        view.selectsText = true
        for (word, expectedPath) in [("startup", nil), ("second", "$.records[1].job")] as [(String, String?)] {
            view.setCurrentSelection(try #require(display.findString(word).first), animate: false)
            let menu = view.sourceLocationCopyMenu(NSMenu())
            let item = menu?.items.first { $0.identifier?.rawValue == "surimono.source.copyJSONPath" }
            if name.hasSuffix(".log") {
                #expect(menu?.items.contains { $0.identifier?.rawValue == "surimono.source.copyLocation" } != true)
            }
            if let expectedPath {
                let action = try #require(item)
                let board = NSPasteboard(name: .init("SurimonoTests.source.json-record.\(UUID())"))
                defer { board.releaseGlobally() }
                #expect(view.copySourceWithLocation(from: action, to: board))
                #expect(board.string(forType: .string) == expectedPath)
            } else {
                #expect(item == nil)
            }
        }
    }

    @Test("コードの同じ識別子だけを一時強調し、検索・選択解除・印刷とは混ぜない")
    func occurrencesForSelectedCode() async throws {
        let source = "let item = item_count\nlet other = item + Item + _item\nprint(item)\n"
        let (view, display, logical) = try await paper(source)
        view.selectsText = true
        let hit = try #require(display.findString("item").first)
        view.setCurrentSelection(hit, animate: false)
        let before = try #require(logical.dataRepresentation())
        view.refreshSelectedCodeMatches()
        #expect(view.highlightedSelections?.map(\.string) == ["item", "item"])
        let after = try #require(logical.dataRepresentation())
        let beforePage = try #require(PDFDocument(data: before)?.page(at: 0))
        let afterPage = try #require(PDFDocument(data: after)?.page(at: 0))
        #expect(beforePage.annotations.count == afterPage.annotations.count)
        #expect(beforePage.string == afterPage.string)
        view.find("other")
        for _ in 0..<40 where view.findHits.isEmpty { try await Task.sleep(for: .milliseconds(25)) }
        #expect(view.findHits.count == 1)
        view.refreshSelectedCodeMatches()
        #expect(view.selectedCodeMatches.isEmpty)
        #expect(view.highlightedSelections?.map(\.string) == ["other"])
        view.find("")
        view.clearSelection()
        view.refreshSelectedCodeMatches()
        #expect(view.highlightedSelections?.isEmpty != false)
    }

    @Test("閲覧PDFから原文行を名前付きペーストボードにコピーし、別紙面の操作は無視する")
    func fileAndLineCopy() async throws {
        let source = "let first = 42\r\nlet second = \"Surimono\"\r\n"
        let (view, display, logical) = try await paper(source)
        view.selectsText = true
        let selection = try #require(display.findString("second").first)
        view.setCurrentSelection(selection, animate: false)
        let menu = NSMenu()
        menu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "")
        let cited = try #require(view.sourceLocationCopyMenu(menu))
        #expect(menu.items.count == 1)
        let item = try #require(cited.items.dropFirst().first)
        let board = NSPasteboard(name: .init("SurimonoTests.source.location.\(UUID())"))
        defer { board.releaseGlobally() }
        #expect(view.copySourceWithLocation(from: item, to: board))
        #expect(board.string(forType: .string) == "example.swift:2\nsecond")
        view.setCurrentSelection(try #require(display.findString("first").first), animate: false)
        #expect(!view.copySourceWithLocation(from: item, to: board))
        view.configure(
            logical, at: 0,
            options: .init(
                layout: .single, scrollAxis: .vertical,
                transition: .instant, showsCoverAlone: false),
            logicalMargin: 30, showsPageNumbers: true)
        let newDisplay = try #require(view.document)
        #expect(newDisplay !== display)
        view.setCurrentSelection(try #require(newDisplay.findString("second").first), animate: false)
        #expect(!view.copySourceWithLocation(from: item, to: board))
        #expect(board.string(forType: .string) == "example.swift:2\nsecond")
    }

    @Test("絶対パスやGitルート相対のコピーは、原文の存在場所が分かるときに別項目で出す")
    func qualifiedLocationCopy() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Sources", isDirectory: true)
        let git = root.appendingPathComponent(".git", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: git, withIntermediateDirectories: true)
        try Data("ref: refs/heads/main\n".utf8).write(to: git.appendingPathComponent("HEAD"))
        let url = folder.appendingPathComponent("example.swift")
        let source = "let first = 42\nlet second = true"
        try Data(source.utf8).write(to: url)
        let (view, display, _) = try await paper(source, url: url)
        view.selectsText = true
        view.setCurrentSelection(try #require(display.findString("second").first), animate: false)
        let menu = try #require(view.sourceLocationCopyMenu(nil))
        let board = NSPasteboard(name: .init("SurimonoTests.source.paths.\(UUID())"))
        defer { board.releaseGlobally() }
        for (identifier, path) in [
            ("surimono.source.copyLocation", "example.swift"),
            ("surimono.source.copyAbsoluteLocation", url.path),
            ("surimono.source.copyGitLocation", "Sources/example.swift"),
        ] {
            let item = try #require(menu.items.first { $0.identifier?.rawValue == identifier })
            #expect(item.keyEquivalent.isEmpty)
            let copied =
                identifier == "surimono.source.copyGitLocation"
                ? await view.copySourceWithGitLocation(from: item, to: board)
                : view.copySourceWithLocation(from: item, to: board)
            #expect(copied)
            #expect(board.string(forType: .string) == "\(path):2\nsecond")
        }
        let earlierGit = try #require(
            menu.items.first {
                $0.identifier?.rawValue == "surimono.source.copyGitLocation"
            })
        let earlierCount = board.changeCount
        board.clearContents()
        board.setString("newer copy", forType: .string)
        #expect(!(await view.copySourceWithGitLocation(from: earlierGit, to: board, expectedChangeCount: earlierCount)))
        #expect(board.string(forType: .string) == "newer copy")
        try FileManager.default.removeItem(at: git)
        let (outside, outsideDisplay, _) = try await paper(source, url: url)
        outside.selectsText = true
        outside.setCurrentSelection(try #require(outsideDisplay.findString("second").first), animate: false)
        let noGit = try #require(outside.sourceLocationCopyMenu(nil))
        let gitAction = try #require(noGit.items.first { $0.identifier?.rawValue == "surimono.source.copyGitLocation" })
        let preserved = board.string(forType: .string)
        #expect(!(await outside.copySourceWithGitLocation(from: gitAction, to: board)))
        #expect(board.string(forType: .string) == preserved)
        #expect(noGit.items.contains { $0.identifier?.rawValue == "surimono.source.copyAbsoluteLocation" })
    }

    @Test("Git相対パスは一番近いworktreeを選び、不正なgitfileに従わない")
    func worktreePath() throws {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let outer = temporary.appendingPathComponent(".git", isDirectory: true)
        let inner = temporary.appendingPathComponent("Workshop", isDirectory: true)
        try FileManager.default.createDirectory(at: outer, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        try Data("ref: refs/heads/main".utf8).write(to: outer.appendingPathComponent("HEAD"))
        let marker = inner.appendingPathComponent(".git")
        let source = inner.appendingPathComponent("example.swift")
        try Data("not a worktree".utf8).write(to: marker)
        #expect(SourceLocationPath.gitRelative(source) == "Workshop/example.swift")
        try Data("gitdir: ../.git/worktrees/Workshop\n".utf8).write(to: marker)
        #expect(SourceLocationPath.gitRelative(source) == "example.swift")
        #expect(SourceLocationPath.absolute(inner.appendingPathComponent("newline\n.swift")) == nil)
        #expect(SourceLocationPath.absolute(URL(string: "https://example.invalid/file.swift")!) == nil)
    }

    @Test("原文と照合できない選択は通常のコピーに渡し、紙に見えている文字を取得できる")
    func fallback() async throws {
        let renderer = DocumentRenderer(paginate: { _ in
            try #require(PDFDocument(data: TestFixtures.textPDF(["visible"])))
        })
        let (view, document, _) = try await paper("different source", renderer: renderer)
        let selection = try #require(document.findString("visible").first)
        view.setCurrentSelection(selection, animate: false)
        let board = NSPasteboard(name: .init("SurimonoTests.source.\(UUID())"))
        defer { board.releaseGlobally() }
        var called = false
        // Stand in for PDFView.copy so the test never changes the user's clipboard.
        view.selectsText = true
        #expect(view.sourceLocationCopyMenu(nil) == nil)
        view.copySelection(view.currentSelection, to: board) {
            called = true
            if let visible = view.currentSelection?.string { board.setString(visible, forType: .string) }
        }
        #expect(called)
        #expect(board.string(forType: .string) == "visible")
    }

    @Test("紙一枚を選ぶと行番号も折り返しも入らず、タブ・空行・末尾の改行まで戻る")
    func fullPage() async throws {
        let text = "\tlet title = \"日本語\"\r\n\r\n\t// " + String(repeating: "abcd ", count: 48) + "終わり\r\n"
        let (view, document, logical) = try await paper(text)
        #expect(document.pageCount == 1)
        let page = try #require(document.page(at: 0))
        let selection = try #require(page.selection(for: NSRange(location: 0, length: page.numberOfCharacters)))
        #expect(try copied(selection, on: view, logical: logical, source: text) == text)
        #expect(document.findString("1", withOptions: []).isEmpty)
    }

    @Test("折り返しをまたぐ選択と、色の境目・タブ・和文をまたぐ選択はそれぞれ原文の部分列になる")
    func partial() async throws {
        let wrapped = "START" + String(repeating: "abcdefghij", count: 24) + "END"
        let text = "let first = \"\(wrapped)\"\nvar\tname = \"摺物\" // 和文コメント\n"
        let (view, document, logical) = try await paper(text)
        let page = try #require(document.page(at: 0))
        let printed = try #require(page.string) as NSString
        func selection(from head: String, through tail: String) throws -> PDFSelection {
            let first = printed.range(of: head)
            let last = printed.range(of: tail)
            try #require(first.location != NSNotFound && last.location != NSNotFound)
            return try #require(page.selection(for: NSUnionRange(first, last)))
        }
        let across = try selection(from: "START", through: "END")
        #expect(across.selectionsByLine().count >= 2)
        #expect(try copied(across, on: view, logical: logical, source: text) == wrapped)
        #expect(
            try copied(selection(from: "var", through: "コメント"), on: view, logical: logical, source: text)
                == "var\tname = \"摺物\" // 和文コメント")
    }

    @Test("複数ページをまたぐ選択で行の抜け・重複がなく、80桁を折らない")
    func pageBoundary() async throws {
        let eighty = String(repeating: "w", count: 80)
        let text = eighty + "\n" + (1...120).map { "// 行 \($0)" }.joined(separator: "\n")
        let (view, document, logical) = try await paper(text)
        #expect(document.pageCount > 1)
        let first = try #require(document.findString(eighty, withOptions: []).first)
        #expect(first.selectionsByLine().count == 1)
        let all = PDFSelection(document: document)
        for i in 0..<document.pageCount {
            let page = try #require(document.page(at: i))
            all.add(try #require(page.selection(for: NSRange(location: 0, length: page.numberOfCharacters))))
        }
        #expect(try copied(all, on: view, logical: logical, source: text) == text)
    }
}
