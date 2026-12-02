import AppKit
import PDFKit
import SurimonoCore
import Testing
import WebKit

@testable import SurimonoRendering

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct OrgNotationRenderingTests {
    private func load(body: String, themeID: String) async throws -> (WKWebView, PrintTheme) {
        _ = NSApplication.shared
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == themeID })
        let html = HTMLDocumentBuilder.build(
            fragment: HTMLFragment(body: body), format: .org, theme: theme)
        let size = PaperSize.a4.size
        let view = WKWebView(frame: CGRect(origin: .zero, size: size))
        let navigation = NavigationTracker()
        view.navigationDelegate = navigation
        view.loadHTMLString(html, baseURL: nil)
        try await WebPaginator.waitUntil(timeout: .seconds(10)) { navigation.state != .loading }
        try #require(navigation.state == .finished)
        return (view, theme)
    }

    @Test(
        "状態語を通常にしても、残した印のインク・罫線・書体・縦中横は変わらない",
        arguments: ["standard", "manual", "nishoku", "journal", "rainbow", "tategaki"])
    func siblingMarksKeepTheirStyle(themeID: String) async throws {
        let source = """
            #+OPTIONS: pri:t
            ** NEXT [#2] 草案 [2/3] :校正:
            ** DONE [#A] 完成 [100%] :print:
            """
        var plain = OrgReadingDefaults.surimono
        plain.styleTodo = false
        let baseline = OrgConverter.convert(source).body
        let changed = OrgConverter.convert(source, defaults: plain).body
        let script = """
            const [active, done, plainActive, plainDone] = document.querySelectorAll('h2');
            const diffs = [];
            const props = ['color', 'webkitTextFillColor', 'backgroundColor', 'borderTop', 'fontFamily',
                           'fontSize', 'fontWeight', 'fontVariantNumeric', 'textCombineUpright', 'textOrientation'];
            for (const [before, after] of [[active,plainActive], [done,plainDone]]) {
              for (const selector of ['.org-cookie', '.org-tag', '.org-priority']) {
                const a = getComputedStyle(before.querySelector(selector));
                const b = getComputedStyle(after.querySelector(selector));
                for (const p of props) {
                  if (a[p] !== b[p]) diffs.push(selector + ' ' + p + ': ' + a[p] + ' -> ' + b[p]);
                }
              }
            }
            if (plainActive.querySelector('.org-todo') || plainDone.querySelector('.org-done')) diffs.push('status badge');
            if (getComputedStyle(plainActive.querySelector('.org-cookie')).fontWeight !== '600') diffs.push('active weight');
            if (\(themeID == "tategaki") && (getComputedStyle(plainActive).writingMode !== 'vertical-rl' ||
                getComputedStyle(plainActive.querySelector('.org-priority')).textOrientation !== 'sideways')) {
              diffs.push('vertical priority');
            }
            return JSON.stringify(diffs);
            """
        let (view, theme) = try await load(body: baseline + changed, themeID: themeID)
        if theme.flow == .vertical {
            _ = try await VerticalPaginator.pages(
                in: view, pageSize: PaperSize.a4.size, margins: .uniform(millimeters: 15), timeout: .seconds(10))
        }
        let differences = try await view.evaluateForPrinting(script, until: .now + .seconds(10)) as? String
        #expect(differences == "[]")
    }

    @Test("通常にした状態語と見出しは、同じ位置の一般見出しと同じ書体で表示・印刷する", arguments: ["standard", "crisp"])
    func plainHeadingType(themeID: String) async throws {
        for allPlain in [false, true] {
            var reading = OrgReadingDefaults.surimono
            reading.styleTodo = false
            reading.styleTags = !allPlain
            reading.styleDates = !allPlain
            reading.stylePriority = !allPlain
            reading.styleProgress = !allPlain

            func typography(of word: String) async throws -> (css: [String], fonts: [String], positions: [CGFloat]) {
                let source = """
                    #+TITLE: 試し刷り
                    #+TODO: TODO NEXT | DONE CANCELED
                    * \(word) 校正 [1/2] :print:
                    """
                let (view, theme) = try await load(
                    body: OrgConverter.convert(source, defaults: reading).body, themeID: themeID)
                let script = """
                    const heading = document.querySelector('h2');
                    const mark = heading.firstChild.nodeType === Node.TEXT_NODE ? heading : heading.firstChild;
                    return [mark, heading].map(e => {
                      const s = getComputedStyle(e);
                      return [s.fontFamily, s.fontWeight, s.fontStyle].join(' ');
                    });
                    """
                let css = try #require(
                    try await view.evaluateForPrinting(script, until: .now + .seconds(10)) as? [String])
                var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None"))
                settings.orgReading.defaults = reading
                let result = try await DocumentRenderer().prepare(
                    DocumentSource(data: Data(source.utf8), format: .org), settings: settings)
                let page = try #require(result.logicalDocument.page(at: 0))
                let runs = try [word, "校正"].map { text in
                    let selection = try #require(result.logicalDocument.findString(text, withOptions: []).first)
                    let run = try #require(selection.attributedString)
                    let font = try #require(run.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
                    return (font.fontName, selection.bounds(for: page).minY)
                }
                return (css, runs.map(\.0), runs.map(\.1))
            }

            let ordinary = try await typography(of: "NOTE")
            for word in ["TODO", "NEXT", "DONE", "CANCELED"] {
                let task = try await typography(of: word)
                #expect(task.css == ordinary.css, "\(word), allPlain=\(allPlain)")
                #expect(task.fonts == ordinary.fonts, "\(word), allPlain=\(allPlain)")
                #expect(task.positions == ordinary.positions, "\(word), allPlain=\(allPlain)")
            }
        }
    }

    @Test("通常文字の計画行は本文と同じ書体と余白で始まり、通常の節の飾り頭文字は残る", arguments: ["story", "magazine"])
    func plainPlanningFirstLetter(themeID: String) async throws {
        var defaults = OrgReadingDefaults.surimono
        defaults.styleDates = false
        let source = """
            #+OPTIONS: p:t
            ** Schedule
            SCHEDULED: <2026-12-04 Fri>
            Body text.
            ** History
            CLOSED: [2026-12-03 Thu]
            ** Article
            Opening paragraph.
            """
        let (view, _) = try await load(body: OrgConverter.convert(source, defaults: defaults).body, themeID: themeID)
        let script = """
            const [scheduled, closed, opening] = document.querySelectorAll('h2 + p');
            const body = getComputedStyle(scheduled.nextElementSibling);
            const differences = [];
            for (const p of [scheduled, closed]) {
              const letter = getComputedStyle(p, '::first-letter');
              if (letter.cssFloat !== 'none') differences.push(p.textContent + ': float ' + letter.cssFloat);
              for (const key of ['fontSize', 'fontFamily', 'fontWeight', 'color']) {
                if (letter[key] !== body[key]) differences.push(key + ': ' + letter[key] + ' / ' + body[key]);
              }
              const style = getComputedStyle(p);
              if (style.margin !== body.margin) differences.push('paragraph margin: ' + style.margin);
            }
            if (getComputedStyle(opening, '::first-letter').cssFloat === 'none') differences.push('missing drop cap');
            return JSON.stringify(differences);
            """
        let differences = try await view.evaluateForPrinting(script, until: .now + .seconds(10)) as? String
        #expect(differences == "[]")
    }

    @Test("頁末で折り返す通常文字の計画行は、見出しと本文の先頭を同じ頁へ送る")
    func plainPlanningKeepsBody() async throws {
        var defaults = OrgReadingDefaults.surimono
        defaults.styleDates = false
        let source = """
            #+OPTIONS: p:t
            ** Proofreading
            SCHEDULED: <2026-12-04 Fri> CLOSED: [2026-12-03 Thu]
            Opening text for the following section continues over several lines.
            """
        // The first page has room for the heading and both planning lines, but not the opening of the paragraph.
        let html = """
            <!doctype html><style>
            * { margin: 0; padding: 0; font: 16px/20px monospace }
            .preface { height: 310px; display: flex; align-items: flex-end }
            p { width: 28ch; orphans: 2; widows: 2 }
            </style><div class="preface">Preface</div>
            \(OrgConverter.convert(source, defaults: defaults).body)
            """
        let paginator = WebPaginator()
        let result = try await paginator.paginateWithResult(
            .html(html, baseURL: nil), pageSize: CGSize(width: 320, height: 300), margins: .uniform(millimeters: 0),
            allowsJavaScript: false, keepsHeadingsWithText: true)
        #expect(paginator.headingKeepReports.last?.initial?.separated == 1)
        let pages = (0..<result.document.pageCount).compactMap { result.document.page(at: $0)?.string }
        let page = try #require(pages.first { $0.contains("Proofreading") })
        #expect(pages.first?.contains("Preface") == true && !page.contains("Preface"))
        for word in ["SCHEDULED:", "CLOSED:", "Opening"] { #expect(page.contains(word)) }
    }

    @Test(
        "見出しや段落に大文字を使う紙面でも通常にした表記は原稿の綴りで刷る",
        arguments: ["blueprint", "journal", "novel", "telegram", "typewriter"])
    func literalNotationOnPaper(themeID: String) async throws {
        _ = NSApplication.shared
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == themeID })
        var settings = RenderSettings(
            layout: .a4Single, theme: theme, preset: HTMLCleanupPreset(id: "none", name: "None"))
        settings.orgReading.defaults.styleTodo = false
        settings.orgReading.defaults.styleTags = false
        settings.orgReading.defaults.styleDates = false
        settings.orgReading.defaults.stylePriority = false
        settings.orgReading.defaults.styleProgress = false
        // PDFKit repeats overprinted CJK fallback glyphs in the monospace themes. Use Latin tags for the case check.
        let source = """
            #+TODO: Plan | Filed
            #+OPTIONS: pri:t p:t
            ** Plan [#A] Proof [2/3] :Proof:print:
            SCHEDULED: <2026-12-04 Fri> DEADLINE: <2026-12-07 Mon -1d>
            ** Filed Copy
            参照 <2026-12-09 Wed>
            - [x] 甲
            - [-] 続
            - [ ] 丙
            """
        let result = try await DocumentRenderer().render(
            DocumentSource(data: Data(source.utf8), format: .org), settings: settings)
        let text = try #require(result.logicalDocument.string).filter { !$0.isWhitespace }
        for word in [
            "Plan", "Filed", "[#A]", "[2/3]", ":Proof:print:", "PROOF", "SCHEDULED:<2026-12-04Fri>",
            "DEADLINE:<2026-12-07Mon-1d>", "<2026-12-09Wed>", "[x]甲", "[-]続", "[]丙",
        ] {
            #expect(text.contains(word), "欠落した原稿表記 \(word): \(text)")
        }
    }
}
