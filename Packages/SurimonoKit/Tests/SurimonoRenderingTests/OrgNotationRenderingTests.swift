import AppKit
import PDFKit
import SurimonoCore
import Testing
import WebKit

@testable import SurimonoRendering

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct OrgNotationRenderingTests {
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
        _ = NSApplication.shared
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == themeID })
        let html = HTMLDocumentBuilder.build(
            fragment: HTMLFragment(body: baseline + changed), format: .org, theme: theme)
        let size = PaperSize.a4.size
        let view = WKWebView(frame: CGRect(origin: .zero, size: size))
        let navigation = NavigationTracker()
        view.navigationDelegate = navigation
        view.loadHTMLString(html, baseURL: nil)
        try await WebPaginator.waitUntil(timeout: .seconds(10)) { navigation.state != .loading }
        try #require(navigation.state == .finished)
        if theme.flow == .vertical {
            _ = try await VerticalPaginator.pages(
                in: view, pageSize: size, margins: .uniform(millimeters: 15), timeout: .seconds(10))
        }
        let differences = try await view.evaluateForPrinting(script, until: .now + .seconds(10)) as? String
        #expect(differences == "[]")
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
