import CoreGraphics
import PDFKit
import SurimonoCore
import SurimonoFormats
import Testing

@testable import SurimonoRendering

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct OrgBadgeAlignmentTests {
    /// The query in `common.css` and `org-ledger.css` behind the whole-pixel badge rules, which hold only in the
    /// WebKit of macOS 27.
    static let pixelRules =
        "(text-box-trim: trim-both) and (text-box-edge: cap alphabetic) and (padding-top: round(1.2px, 1px))"
        + " and (appearance: base-select)"

    /// Whether this WebKit applies the whole-pixel badge rules, read from a generated badge.
    private func appliesPixelRules() async throws -> Bool {
        let standard = try #require(try PrintThemeLibrary.load().first { $0.id == "standard" })
        let html = HTMLDocumentBuilder.build(
            fragment: OrgConverter.convert("* TODO API"), format: .org, theme: standard)
        let probe = """
            const marked = getComputedStyle(document.querySelector('h1 > .org-todo'))
                .getPropertyValue('--org-pixel-rules').trim() === 'on';
            return marked === CSS.supports('\(Self.pixelRules)') ? String(marked) : 'query and badge disagree';
            """
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: CGSize(width: 595, height: 842), margins: .uniform(millimeters: 15),
            allowsJavaScript: false, preparationScript: probe)
        let answer = try #require(result.preparationResult)
        try #require(answer == "true" || answer == "false", "Probe: \(answer)")
        // The rules were measured on macOS 27; a later WebKit that drops them must fail here, not skip the checks.
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        if major >= 27 {
            #expect(answer == "true", "The whole-pixel badge rules are not selected on this macOS")
        } else if major == 15 || major == 26 {
            // These engines keep the badges as they were.
            #expect(answer == "false", "The whole-pixel badge rules are selected on macOS \(major)")
        }
        return answer == "true"
    }

    @Test("札の整数ピクセル化は、共通の札と、帳票とクレヨンの意匠で同じ条件にかかる", arguments: ["report", "crayon"])
    func sameQueryEverywhere(themeID: String) throws {
        let theme = try #require(try PrintThemeLibrary.load().first { $0.id == themeID })
        let css = theme.css.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        #expect(css.components(separatedBy: "@supports \(Self.pixelRules) {").count - 1 == 2)
        // Older spellings of the query must not linger anywhere.
        #expect(css.components(separatedBy: "(appearance: base-select)").count - 1 == 2)
    }

    @Test("クレヨンの小見出しの札は従来の規則のままで、下線の札は共通の上げ幅を保つ")
    func crayonKeepsEarlierRulesAtH3() async throws {
        let applies = try await appliesPixelRules()
        let crayon = try #require(try PrintThemeLibrary.load().first { $0.id == "crayon" })
        let html = HTMLDocumentBuilder.build(
            fragment: OrgConverter.convert("** TODO API\n*** TODO API\n*** REVIEW API\n**** TODO API"), format: .org,
            theme: crayon)
        let probe = """
            const read = (selector, name) =>
                getComputedStyle(document.querySelector(selector)).getPropertyValue(name).trim();
            return [
                read('h2 > .org-todo', '--org-pixel-rules'), read('h3 > .org-todo', '--org-pixel-rules'),
                read('h4 > .org-todo', '--org-pixel-rules'), read('h3 > .org-review', '--org-badge-rise'),
            ].join('|');
            """
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: CGSize(width: 595, height: 842), margins: .uniform(millimeters: 15),
            allowsJavaScript: false, preparationScript: probe)
        #expect(result.preparationResult == (applies ? "on||on|0.06em" : "|||0.06em"))
    }

    @Test(
        "状態札の外形と中の字が、見出しの一行目の字面にそろう",
        arguments: [
            ("standard", 1, "NEXT", "API", false), ("standard", 2, "WAITING", "図表", false),
            ("labnote", 3, "TODO", "図表", false), ("labnote", 4, "TODO", "API", false),
            ("standard", 5, "TODO", "図表", false), ("standard", 6, "TODO", "API", false),
            ("tategaki", 2, "WAITING", "図表", false), ("telegram", 2, "REVIEW", "校正刷りを見る", false),
            // Japanese keywords, and a Japanese keyword on a Latin title or the reverse, follow the pixel rules.
            ("telegram", 2, "未決", "校正刷りを見る", true), ("sticker", 3, "未決", "図表", true),
            ("telegram", 2, "未決", "API", true), ("telegram", 2, "TODO", "校正", true),
            ("standard", 3, "未決", "API", true), ("standard", 3, "TODO", "校正", true),
        ])
    func firstLine(themeID: String, level: Int, keyword: String, title: String, pixelRules: Bool) async throws {
        if pixelRules, try await !appliesPixelRules() { return }
        let paper = try #require(PrintThemeLibrary.load().first { $0.id == themeID })
        // Isolate the printed outlines from the paper grid, heading rules and leading triangle.
        let colors = """
            .format-org :is(h1,h2,h3,h4,h5,h6) { -webkit-text-fill-color: red; }
            .format-org .org-todo { border-color: blue; -webkit-text-fill-color: green; }
            .format-org .org-progress { background-color: blue; }
            .format-org .org-progress::before { -webkit-text-fill-color: black; }
            """
        let theme = PrintTheme(id: paper.id, name: paper.name, css: paper.css + colors, flow: paper.flow)
        let settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None"))
        // Japanese keywords come from the manuscript's own declaration.
        let declaration = keyword.allSatisfy(\.isASCII) ? "" : "#+TODO: \(keyword) | 決定\n"
        let manuscript = declaration + "#+OPTIONS: H:6\n\(String(repeating: "*", count: level)) \(keyword) \(title)"
        let result = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(manuscript.utf8), format: .org), settings: settings)
        let page = try #require(result.logicalDocument.page(at: 0))
        if paper.flow == .horizontal {
            let text = try #require(page.string)
            // PDFKit can insert spaces between the widely tracked Japanese glyphs on the Telegram paper.
            // Keep the word, the following space and the whole title together on one extracted line.
            let trackedTitle = title.map(String.init).joined(separator: " ")
            let sameLine =
                text.contains("\(keyword) \(title)")
                || (themeID == "telegram" && text.contains("\(keyword) \(trackedTitle)"))
            #expect(sameLine, "PDF text: \(text.debugDescription)")
        }
        // Vertical PDF extraction can expose one rotated character per text run.
        let locator = paper.flow == .vertical ? String(keyword.prefix(1)) : keyword
        let word = try RenderingFixtures.searchBounds(locator, on: page, in: result.logicalDocument, stage: "badge")
        // The selected keyword locates the line. PDF font rectangles include side bearings and leading;
        // measure the centers of the painted colors instead. Allow room for the adjacent two or three glyphs.
        let region = word.insetBy(dx: -65, dy: -65).intersection(page.bounds(for: .mediaBox))
        let centers = try inkCenters(on: page, in: region, vertical: paper.flow == .vertical)
        #expect(abs(centers.frame - centers.title) <= 0.8, "frame − title: \(centers.frame - centers.title) pt")
        #expect(abs(centers.letters - centers.frame) <= 0.8, "letters − frame: \(centers.letters - centers.frame) pt")
    }

    @Test("標準の見出しでLaTeX書体を選ぶと、その書体の大文字高を使い、札は上下ほぼ均等な余白になる（macOS 27 では整数ピクセルの高さ）")
    func latexUsesOwnCapHeight() async throws {
        let standard = try #require(try PrintThemeLibrary.load().first { $0.id == "standard" })
        let html = HTMLDocumentBuilder.build(
            fragment: OrgConverter.convert("* NEXT API"), format: .org, theme: standard, typeface: .latex)
        let probe = """
            await document.fonts.ready;
            const word = document.querySelector('h1 > .org-progress');
            const heading = word.parentElement;
            const cap = document.createElement('span');
            cap.style.cssText = 'position:absolute;display:block;font:inherit;width:1cap';
            heading.append(cap);
            const assignedCap = parseFloat(getComputedStyle(heading).getPropertyValue('--org-heading-cap'));
            const padding = getComputedStyle(word);
            const frame = word.getBoundingClientRect().height;
            const sameCap = Math.abs(cap.getBoundingClientRect().width - assignedCap) < 0.03;
            const start = parseFloat(padding.paddingBlockStart), end = parseFloat(padding.paddingBlockEnd);
            // The whole-pixel rules give the top up to half a pixel more, so the frame stays whole pixels tall.
            return String(sameCap && (padding.getPropertyValue('--org-pixel-rules').trim() === 'on'
                ? Math.abs(start - end) <= 0.52 && Math.abs(frame - Math.round(frame)) < 0.01
                : padding.paddingBlockStart === padding.paddingBlockEnd));
            """
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: CGSize(width: 595, height: 842), margins: .uniform(millimeters: 15),
            allowsJavaScript: false, preparationScript: probe)
        #expect(result.preparationResult == "true")
    }

    @Test(
        "状態札の枠と字の間隔も、見出しの字との位置も、見出しの置かれた高さで変わらない",
        arguments: [
            ("standard", "未決", 1.0), ("standard", "TODO", 1.0), ("telegram", "未決", 1.0),
            ("standard", "TODO", 1.25), ("crayon", "TODO", 1.0), ("typewriter", "REVIEW", 1.0),
            ("telegram", "REVIEW", 1.0), ("ledger", "TODO", 1.0),
        ])
    func samePaddingAnywhere(themeID: String, keyword: String, textScale: Double) async throws {
        // Older WebKit trims to another cap height and paints letters apart from the box; the badge stays as it was.
        guard try await appliesPixelRules() else { return }
        let paper = try #require(try PrintThemeLibrary.load().first { $0.id == themeID })
        // The Telegram paper prints Japanese keywords from a fallback face below its Courier capitals.
        let colors = """
            .format-org :is(h1,h2,h3,h4,h5,h6) { -webkit-text-fill-color: red; }
            .format-org .org-todo { border-color: blue; -webkit-text-fill-color: green; }
            """
        let theme = PrintTheme(id: paper.id, name: paper.name, css: paper.css + colors, flow: paper.flow)
        var settings = RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "None"))
        settings.textScale = textScale
        // Uneven body paragraphs scatter the headings over fractional pixel positions.
        let levels = [2, 3, 4, 3, 2, 4, 4, 3, 2, 3, 4, 2, 3, 4]
        let bodies = [1, 3, 2, 5, 4, 1, 2, 3, 5, 1, 4, 2, 3, 1]
        let sections = zip(levels, bodies).enumerated().map { index, entry in
            let body = Array(repeating: "本文の段落です。", count: entry.1).joined(separator: "\n\n")
            return "\(String(repeating: "*", count: entry.0)) \(keyword) 議題\(index + 1)\n\(body)"
        }
        let manuscript = "#+TODO: \(keyword) | 決定\n#+OPTIONS: toc:4 num:nil\n" + sections.joined(separator: "\n")
        let result = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(manuscript.utf8), format: .org), settings: settings)
        var badges: [Badge] = []
        for index in 0..<result.logicalDocument.pageCount {
            badges += try badgeGaps(on: try #require(result.logicalDocument.page(at: index)))
        }
        // The contents list each heading in order before the headings themselves.
        try #require(badges.count == levels.count * 2, "Badges found: \(badges.count)")
        let groups = Dictionary(grouping: badges.indices) {
            $0 < levels.count ? "contents" : "h\(levels[$0 - levels.count])"
        }
        for (group, members) in groups.sorted(by: { $0.key < $1.key }) {
            let heights = members.map { badges[$0].height }
            let offsets = members.map { badges[$0].offset }
            let titles = group == "contents" ? [] : members.compactMap { badges[$0].title }
            try #require(group == "contents" || titles.count == members.count, "\(group) title not found")
            #expect(heights.max()! - heights.min()! <= 0.2, "\(group) frame heights: \(heights) pt")
            // Measured on macOS 27.2 with the same manuscript, master CSS against these rules (points):
            // - Marker Felt (crayon): the layout keeps the baseline whole pixels from the frame, but at some h3
            //   heights the printed glyphs still landed a pixel apart (letters spread 0.875, up to 0.688 from the
            //   frame's center), so crayon.css keeps the h3 badge on the earlier rules. At h3 the letters spread
            //   0.125 and sit up to 0.25 from the frame's center, and the title spread 0.812 and the farthest
            //   title 0.812, all as on master. At h4 the title spread 1.0 → 0.312. Every other crayon measurement
            //   is within the usual limits now (h2 and h4 letters spread 0.875 → 0.063).
            // - 125%: the badge reads the heading's registered cap length already zoomed and zooms it again, so it
            //   sits above the title: farthest 2.438 → 2.062, the same at every height now.
            let snapping: Set = ["h3 title spread", "h3 frame − title", "h4 title spread"]
            let zoomed = textScale != 1 ? "A zoomed page applies the registered cap height twice" : nil
            func known(_ measure: String) -> String? {
                themeID == "crayon" && snapping.contains("\(group) \(measure)")
                    ? "Marker Felt titles snap apart from the frame" : nil
            }
            check(
                offsets.max()! - offsets.min()!, within: 0.2, known: known("letters spread"), below: 1.0,
                "\(group) letters spread")
            check(
                offsets.map(abs).max()!, within: 0.5, known: known("letters − frame"), below: 0.75,
                "\(group) letters − frame")
            guard !titles.isEmpty else { continue }
            check(
                titles.max()! - titles.min()!, within: 0.25, known: known("title spread"), below: 0.875,
                "\(group) title spread")
            check(
                titles.map(abs).max()!, within: 0.8, known: known("frame − title") ?? zoomed,
                below: zoomed == nil ? 0.875 : 2.25,
                "\(group) frame − title")
        }
    }

    @Test("縦組みの完了札と状態札は、横組み用の整数ピクセルの規則を受けない")
    func verticalMarksKeepTheirRules() async throws {
        let tategaki = try #require(try PrintThemeLibrary.load().first { $0.id == "tategaki" })
        let html = HTMLDocumentBuilder.build(
            fragment: OrgConverter.convert("* TODO 図表\n* DONE 済み\n* CANCELLED 中止"), format: .org,
            theme: tategaki)
        // The vertical line script wraps the text in this strip.
        let probe = """
            const strip = document.createElement('div');
            strip.className = 'surimono-vertical';
            strip.append(...document.body.childNodes);
            document.body.append(strip);
            const style = (selector) => getComputedStyle(document.querySelector(selector));
            const todo = style('.org-todo'), size = parseFloat(todo.fontSize);
            const facts = [todo.getPropertyValue('--org-pixel-rules').trim() === '',
                Math.abs(parseFloat(todo.paddingBlockStart) - 0.22 * size) < 0.01,
                todo.paddingBlockStart === todo.paddingBlockEnd, todo.paddingInlineStart === todo.paddingInlineEnd,
                todo.alignContent === 'normal', todo.verticalAlign === 'baseline'];
            for (const done of [style('.org-done:not(.org-cancelled)'), style('.org-cancelled')]) {
                facts.push(done.paddingBlockStart === '0px', done.paddingBlockEnd === '0px',
                    done.verticalAlign === 'baseline', done.marginBlockStart === '0px');
            }
            return facts.map(Number).join('');
            """
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: CGSize(width: 595, height: 842), margins: .uniform(millimeters: 15),
            allowsJavaScript: false, preparationScript: probe)
        #expect(result.preparationResult == String(repeating: "1", count: 14))
    }

    @Test("帳票の意匠では、短い状態語の札がどの種類でも自分の字の7字幅になる")
    func ledgerColumnWidth() async throws {
        let report = try #require(try PrintThemeLibrary.load().first { $0.id == "report" })
        let html = HTMLDocumentBuilder.build(
            fragment: OrgConverter.convert("* TODO a\n* WIP a\n* WAIT a\n* REVIEW a\n* DONE a\n* KILL a"),
            format: .org, theme: report)
        // The familiar review word and the marks drawn before progress and completion words outgrow the column,
        // so print one short letter in each. Each kind has its own size and weight, so its own 7ch.
        let probe = """
            await document.fonts.ready;
            const marks = [...document.querySelectorAll('h1 > :is(.org-todo, .org-done)')];
            const gaps = marks.map((mark) => {
                mark.textContent = 'A';
                const column = document.createElement('span');
                column.style.cssText = 'position:absolute;display:block;width:7ch';
                mark.append(column);
                return mark.getBoundingClientRect().width - column.getBoundingClientRect().width;
            });
            return gaps.length === 6 && gaps.every((gap) => Math.abs(gap) < 0.05) ? 'same' : gaps.join(', ');
            """
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: CGSize(width: 595, height: 842), margins: .uniform(millimeters: 15),
            allowsJavaScript: false, preparationScript: probe)
        #expect(result.preparationResult == "same")
    }

    /// Expects the measured value within the limit, or within a looser bound where the issue is known.
    private func check(
        _ value: CGFloat, within limit: CGFloat, known issue: String?, below bound: CGFloat, _ label: String
    ) {
        guard let issue else {
            #expect(value <= limit, "\(label): \(value) pt")
            return
        }
        #expect(value <= bound, "\(label): \(value) pt")
        withKnownIssue(Comment(rawValue: issue), isIntermittent: true) {
            #expect(value <= limit, "\(label): \(value) pt")
        }
    }

    /// A blue frame's outer height, the green letters' center below the frame's center, and the frame's center
    /// below the red title's center beside it, in points.
    private struct Badge {
        var height: CGFloat
        var offset: CGFloat
        var title: CGFloat?
    }

    /// Returns each blue frame on the page from top to bottom.
    private func badgeGaps(on page: PDFPage) throws -> [Badge] {
        // One pixel is 0.125pt, under a sixth of the 0.8pt CSS pixel. Badges and their titles start in the left half.
        let scale: CGFloat = 8
        let box = page.bounds(for: .mediaBox)
        let width = Int(ceil(box.width / 2 * scale))
        let height = Int(ceil(box.height * scale))
        let bitmap = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        bitmap.setFillColor(CGColor(gray: 1, alpha: 1))
        bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
        bitmap.scaleBy(x: scale, y: scale)
        bitmap.translateBy(x: -box.minX, y: -box.minY)
        bitmap.drawPDFPage(try #require(page.pageRef))
        let pixels = try #require(bitmap.data).assumingMemoryBound(to: UInt8.self)
        var blueRows = [Bool](repeating: false, count: height)
        var greenRows = [Bool](repeating: false, count: height)
        var redRows = [Bool](repeating: false, count: height)
        for y in 0..<height {
            for x in 0..<width {
                let p = pixels + (y * width + x) * 4
                if p[0] < 65 && p[1] < 65 && p[2] > 190 {
                    blueRows[y] = true
                } else if p[0] < 65 && p[1] > 95 && p[2] < 65 {
                    greenRows[y] = true
                } else if p[0] > 190 && p[1] < 65 && p[2] < 65 {
                    redRows[y] = true
                }
            }
        }
        var badges: [Badge] = []
        var y = 0
        while y < height {
            guard blueRows[y] else {
                y += 1
                continue
            }
            let top = y
            while y < height && blueRows[y] { y += 1 }
            let bottom = y - 1
            let letters = (top...bottom).filter { greenRows[$0] }
            let first = try #require(letters.first, "Frame without letters at row \(top)")
            let last = try #require(letters.last)
            let frameCenter = CGFloat(top + bottom) / 2
            let letterCenter = CGFloat(first + last) / 2
            // The title's glyphs reach a few points past the frame at most.
            let reach = Int(4 * scale)
            let title = (max(0, top - reach)...min(height - 1, bottom + reach)).filter { redRows[$0] }
            let titleCenter = title.first.map { CGFloat($0 + title.last!) / 2 }
            // Bitmap rows run top-down, so a positive offset means below.
            badges.append(
                Badge(
                    height: CGFloat(bottom - top + 1) / scale, offset: (letterCenter - frameCenter) / scale,
                    title: titleCenter.map { (frameCenter - $0) / scale }))
        }
        return badges
    }

    private func inkCenters(on page: PDFPage, in region: CGRect, vertical: Bool) throws
        -> (title: CGFloat, letters: CGFloat, frame: CGFloat)
    {
        let scale: CGFloat = 6
        let width = Int(ceil(region.width * scale))
        let height = Int(ceil(region.height * scale))
        let bitmap = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        bitmap.setFillColor(CGColor(gray: 1, alpha: 1))
        bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
        bitmap.scaleBy(x: scale, y: scale)
        bitmap.translateBy(x: -region.minX, y: -region.minY)
        bitmap.drawPDFPage(try #require(page.pageRef))
        let pixels = try #require(bitmap.data).assumingMemoryBound(to: UInt8.self)
        var first = [Int](repeating: .max, count: 3)
        var last = [Int](repeating: -1, count: 3)
        for y in 0..<height {
            for x in 0..<width {
                let p = pixels + (y * width + x) * 4
                let channel: Int
                if p[0] > 190 && p[1] < 65 && p[2] < 65 {
                    channel = 0
                } else if p[0] < 65 && p[1] > 95 && p[2] < 65 {
                    channel = 1
                } else if p[0] < 65 && p[1] < 65 && p[2] > 190 {
                    channel = 2
                } else {
                    continue
                }
                let axis = vertical ? x : y
                first[channel] = min(first[channel], axis)
                last[channel] = max(last[channel], axis)
            }
        }
        try #require(last.allSatisfy { $0 >= 0 }, "Missing title, letters or frame: \(last)")
        let centers = (0..<3).map { CGFloat(first[$0] + last[$0]) / (2 * scale) }
        return (centers[0], centers[1], centers[2])
    }
}
