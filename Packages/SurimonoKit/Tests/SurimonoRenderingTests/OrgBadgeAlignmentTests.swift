import CoreGraphics
import PDFKit
import SurimonoCore
import SurimonoFormats
import Testing

@testable import SurimonoRendering

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct OrgBadgeAlignmentTests {
    @Test(
        "状態札の外形と中の英字が、見出しの一行目の字面にそろう",
        arguments: [
            ("standard", 1, "NEXT", "API"), ("standard", 2, "WAITING", "図表"),
            ("labnote", 3, "TODO", "図表"), ("labnote", 4, "TODO", "API"),
            ("standard", 5, "TODO", "図表"), ("standard", 6, "TODO", "API"),
            ("tategaki", 2, "WAITING", "図表"), ("telegram", 2, "REVIEW", "校正刷りを見る"),
        ])
    func firstLine(themeID: String, level: Int, keyword: String, title: String) async throws {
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
        let manuscript = "#+OPTIONS: H:6\n\(String(repeating: "*", count: level)) \(keyword) \(title)"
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

    @Test("標準の見出しでLaTeX書体を選ぶと、その書体の大文字高と均等な札余白を使う")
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
            return String(Math.abs(cap.getBoundingClientRect().width - assignedCap) < 0.03
                && padding.paddingBlockStart === padding.paddingBlockEnd);
            """
        let result = try await WebPaginator().paginateWithResult(
            .html(html, baseURL: nil), pageSize: CGSize(width: 595, height: 842), margins: .uniform(millimeters: 15),
            allowsJavaScript: false, preparationScript: probe)
        #expect(result.preparationResult == "true")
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
