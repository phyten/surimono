import CoreGraphics
import PDFKit
import SurimonoCore
import SurimonoFormats
import Testing

@testable import SurimonoRendering

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct OrgBadgeAlignmentTests {
    /// The query in `common.css` behind the whole-pixel badge rules, which hold only in the WebKit of macOS 27.
    static let pixelRules = "(padding-top: round(1.2px, 1px)) and (appearance: base-select)"

    /// Whether this WebKit applies the whole-pixel badge rules.
    private func appliesPixelRules() async throws -> Bool {
        let result = try await WebPaginator().paginateWithResult(
            .html("<!doctype html><p>x</p>", baseURL: nil), pageSize: CGSize(width: 595, height: 842),
            margins: .uniform(millimeters: 15), allowsJavaScript: false,
            preparationScript: "return String(CSS.supports('\(Self.pixelRules)'));")
        return result.preparationResult == "true"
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
            // The top takes up to half a pixel more, so the frame stays a whole number of pixels tall.
            const frame = word.getBoundingClientRect().height;
            const pixels = CSS.supports('\(Self.pixelRules)');
            return String(Math.abs(cap.getBoundingClientRect().width - assignedCap) < 0.03
                && Math.abs(parseFloat(padding.paddingBlockStart) - parseFloat(padding.paddingBlockEnd)) <= 0.52
                && (!pixels || Math.abs(frame - Math.round(frame)) < 0.01));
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
            let letters = {
                #expect(offsets.max()! - offsets.min()! <= 0.2, "\(group) letters − frame: \(offsets) pt")
                #expect(offsets.allSatisfy { abs($0) <= 0.5 }, "\(group) letters − frame: \(offsets) pt")
                guard !titles.isEmpty else { return }
                #expect(titles.max()! - titles.min()! <= 0.25, "\(group) frame − title: \(titles) pt")
            }
            let place = {
                guard !titles.isEmpty else { return }
                #expect(titles.allSatisfy { abs($0) <= 0.8 }, "\(group) frame − title: \(titles) pt")
            }
            if themeID == "crayon" {
                // The layout keeps Marker Felt's baseline whole pixels from the frame, but the printed glyphs
                // still land a pixel apart at some heights.
                withKnownIssue("Marker Felt glyphs snap apart from the frame", isIntermittent: true) {
                    letters()
                    place()
                }
            } else if textScale != 1 {
                letters()
                // The badge reads the heading's registered cap length already zoomed and zooms it again.
                withKnownIssue("A zoomed page applies the registered cap height twice", isIntermittent: true, place)
            } else {
                letters()
                place()
            }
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
