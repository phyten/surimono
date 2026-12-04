import CryptoKit
import Foundation
import SurimonoCore
import Testing

struct PrintThemeMenuTests {
    private let categories = [
        PrintThemeCategory(id: "everyday", name: "Everyday"), PrintThemeCategory(id: "pop", name: "Pop"),
        PrintThemeCategory(id: "empty", name: "Empty"),
    ]

    private let themes = [
        PrintTheme(id: "standard", name: "Standard", css: "", isBuiltIn: true, category: "everyday", featuredRank: 0),
        PrintTheme(id: "compact", name: "Compact", css: "", isBuiltIn: true, category: "everyday"),
        PrintTheme(id: "confetti", name: "Confetti", css: "", isBuiltIn: true, category: "pop", featuredRank: 1),
        PrintTheme(id: "neon", name: "Neon", css: "", isBuiltIn: true, category: "pop"),
        PrintTheme(id: "user:Mine.css", name: "Mine", css: ""),
    ]

    private func ids(_ menu: PrintThemeMenu, _ kind: PrintThemeMenu.Kind) -> [String]? {
        menu.sections.first { $0.kind == kind }.map { $0.themes.map(\.id) }
    }

    @Test("パレットの一続きの一覧は上段からカテゴリーと自分のスタイルまで同じ順を保つ")
    func paletteList() {
        let menu = PrintThemeMenu(
            themes: themes, categories: categories, recentIDs: ["neon"], favoriteIDs: ["compact"])
        #expect(
            menu.sections.map { $0.themes.map(\.id) } == [
                ["neon"], ["compact"], ["standard", "confetti"],
                ["standard", "compact"], ["confetti", "neon"], ["user:Mine.css"],
            ])
    }

    @Test("最近使った・お気に入り・定番・カテゴリー・自分のスタイルの順に並べ、空の区切りは出さない")
    func sectionOrder() {
        let menu = PrintThemeMenu(
            themes: themes, categories: categories, recentIDs: ["neon"], favoriteIDs: ["compact"])
        #expect(
            menu.sections.map(\.kind) == [
                .recent, .favorites, .featured, .category(categories[0]), .category(categories[1]), .user,
            ])
    }

    @Test("探すと、名前・id・カテゴリー名のどれかに語がすべて入るテーマを目録の順に返し、空なら何も返さない")
    func searchThemes() {
        let localized = [
            PrintTheme(
                id: "washi", name: "Washi", localizedNames: ["ja": "和紙"], css: "", isBuiltIn: true,
                category: "japanese"),
            PrintTheme(
                id: "mincho", name: "Mincho", localizedNames: ["ja": "明朝"], css: "", isBuiltIn: true,
                category: "japanese"),
            PrintTheme(id: "grid", name: "Graph Paper", localizedNames: ["ja": "方眼"], css: "", isBuiltIn: true),
        ]
        let japanese = [PrintThemeCategory(id: "japanese", name: "Japanese", localizedNames: ["ja": "和の趣"])]
        func search(_ query: String) -> [String] {
            PrintThemeMenu.search(query, in: localized, categories: japanese, language: "ja").map(\.id)
        }
        #expect(search("和") == ["washi", "mincho"])
        #expect(search("ＷＡＳＨＩ") == ["washi"])
        #expect(search("japanese 明") == ["mincho"])
        #expect(search("paper") == ["grid"])
        #expect(search("  ").isEmpty)
        #expect(search("zzz").isEmpty)
    }

    @Test("最近使ったものは新しい順に最大5つで、消えたテーマと重複は除く")
    func recentThemes() {
        let menu = PrintThemeMenu(
            themes: themes, categories: categories,
            recentIDs: ["neon", "gone", "neon", "standard", "compact", "confetti", "user:Mine.css"], favoriteIDs: [])
        #expect(ids(menu, .recent) == ["neon", "standard", "compact", "confetti", "user:Mine.css"])
    }

    @Test("お気に入りは足した順に並ぶ")
    func favoriteThemes() {
        let menu = PrintThemeMenu(
            themes: themes, categories: categories, recentIDs: [], favoriteIDs: ["neon", "standard", "gone"])
        #expect(ids(menu, .favorites) == ["neon", "standard"])
    }

    @Test("定番は目録の順に並び、カテゴリーにも重ねて入る")
    func featuredThemesAlsoStayInTheirCategory() {
        let menu = PrintThemeMenu(themes: themes, categories: categories, recentIDs: [], favoriteIDs: [])
        #expect(ids(menu, .featured) == ["standard", "confetti"])
        #expect(ids(menu, .category(categories[1])) == ["confetti", "neon"])
        #expect(ids(menu, .user) == ["user:Mine.css"])
        #expect(ids(menu, .recent) == nil)
    }

    @Test("LaTeXでは専用分類が先頭に並び、Markdownでは履歴・お気に入り・検索にも現れない")
    func scopedCatalog() throws {
        let all = try PrintThemeLibrary.load()
        let groups = try PrintThemeLibrary.categories()
        let category = try #require(groups.first { $0.id == "latex" })
        let specific = ["latex-article", "latex-report", "latex-plain-ja", "latex-plain-zh", "latex-plain-ko"]
        func menu(_ format: DocumentFormat) -> PrintThemeMenu {
            PrintThemeMenu(
                themes: all, categories: groups, recentIDs: ["latex-report", "standard"],
                favoriteIDs: ["latex-plain-ja", "latex"], format: format)
        }
        let tex = menu(.latex)
        #expect(tex.sections.first?.kind == .category(category))
        #expect(tex.sections.first?.themes.map(\.id) == specific)
        #expect(ids(tex, .recent) == ["latex-report", "standard"])
        #expect(ids(tex, .favorites) == ["latex-plain-ja", "latex"])
        let md = menu(.markdown)
        #expect(md.sections.prefix(3).map(\.kind) == [.recent, .favorites, .featured])
        #expect(ids(md, .category(category)) == nil)
        #expect(ids(md, .recent) == ["standard"])
        #expect(ids(md, .favorites) == ["latex"])
        #expect(
            PrintThemeMenu.search("LaTeX", in: all, categories: groups, language: "ja", format: .markdown).map(\.id)
                == ["latex"])
        #expect(all.filter { $0.supports(.markdown) }.count == 109)
        #expect(all.filter { $0.isAvailable(for: .latex, classStyle: "latex-article") }.count == 114)
    }

    @Test("行間広めの横書き HTML は共通 CSS を含む見本とバイト単位で一致する")
    func horizontalStyleFixture() throws {
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "spacious" })
        let html = HTMLDocumentBuilder.build(fragment: HTMLFragment(body: "<p>本文</p>"), format: .markdown, theme: theme)
        // The sheet is embedded even when its Org and LaTeX rules do not match this Markdown fragment.
        #expect(
            Data(SHA256.hash(data: Data(html.utf8))).base64EncodedString()
                == "1edkOj2hcBCgX8H+47o10SNYvQpWyrsbpBEO7CScD6w=")
    }

    @Test("縦書きは和の趣にあり、Markdown・Org・テキスト・LaTeX で選べる")
    func verticalStyle() throws {
        let all = try PrintThemeLibrary.load()
        let vertical = try #require(all.first { $0.id == "tategaki" })
        #expect(vertical.category == "japanese")
        #expect(vertical.flow == .vertical)
        #expect(all.filter { $0.flow == .vertical }.map(\.id) == ["tategaki"])
        #expect(Set(DocumentFormat.allCases.filter { vertical.supports($0) }) == [.markdown, .org, .plainText, .latex])
    }

    @Test("スタイルとカテゴリーの両方の形式指定を検索と最近使った項目に適用する")
    func individualAndGroupFormats() {
        let category = PrintThemeCategory(id: "scoped", name: "Group", formats: [.latex, .markdown])
        let style = PrintTheme(id: "example", name: "Example", css: "", category: "scoped", formats: [.latex, .org])
        for format in [DocumentFormat.markdown, .org, .latex] {
            let menu = PrintThemeMenu(
                themes: [style], categories: [category], recentIDs: ["example"], favoriteIDs: [], format: format)
            let found = PrintThemeMenu.search(
                "example", in: [style], categories: [category], language: "en", format: format)
            #expect(ids(menu, .recent) == (format == .latex ? ["example"] : nil))
            #expect(found.map(\.id) == (format == .latex ? ["example"] : []))
        }
    }

    @Test("選んだテーマは最近使ったものの先頭へ移り、6つ目からは古いものが落ちる")
    func recording() {
        #expect(PrintThemeMenu.recording("b", in: ["a", "b", "c"]) == ["b", "a", "c"])
        #expect(PrintThemeMenu.recording("f", in: ["a", "b", "c", "d", "e"]) == ["f", "a", "b", "c", "d"])
    }

    @Test("お気に入りは切り替えるたびに足したり外したりする")
    func toggling() {
        #expect(PrintThemeMenu.toggling("a", in: ["b"]) == ["b", "a"])
        #expect(PrintThemeMenu.toggling("b", in: ["a", "b"]) == ["a"])
    }
}
