import PDFKit
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct PageSourceLifetimeTests {
    // A real appearance stream exercises the CoreGraphics objects that PDFAnnotation.copy reads lazily.
    static func linkedPDF() -> Data {
        let content = "BT /F1 16 Tf 30 450 Td (LINK SOURCE) Tj ET"
        let appearance = "0 0 1 RG 1 1 98 18 re S"
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 500] /Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R /Annots [6 0 R] >>",
            "<< /Length \(content.utf8.count) >>\nstream\n\(content)\nendstream",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
            "<< /Type /Annot /Subtype /Link /Rect [30 440 130 460] /A << /S /URI /URI (https://example.com/) >> /AP << /N 7 0 R >> >>",
            "<< /Type /XObject /Subtype /Form /BBox [0 0 100 20] /Resources << >> /Length \(appearance.utf8.count) >>\nstream\n\(appearance)\nendstream",
        ]
        var pdf = "%PDF-1.4\n"
        var offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(pdf.utf8.count)
            pdf += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let xref = pdf.utf8.count
        pdf += "xref\n0 8\n0000000000 65535 f \n"
        for offset in offsets { pdf += String(format: "%010d 00000 n \n", offset) }
        pdf += "trailer\n<< /Size 8 /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return Data(pdf.utf8)
    }

    private func plan(numbers: Bool = false) -> ViewPageLayout {
        ViewPageLayout(
            pageCount: 1,
            options: ViewOptions(layout: .spread, scrollAxis: .horizontal, transition: .instant, showsCoverAlone: true),
            hasLogicalMargins: false, showsNumbers: numbers)
    }

    @Test("紙を合成した文書はリンクの見た目を持つ元の文書を残し、表示用にコピーできる")
    func composedAnnotationsKeepSource() throws {
        weak var backing: CGPDFDocument?
        let composed = try autoreleasepool {
            let source = try #require(PDFDocument(data: Self.linkedPDF()))
            backing = source.page(at: 0)?.pageRef?.document
            return try #require(PaperComposer.compose(source, paper: nil))
        }
        // Stop before copying if the owner vanished; a regression must fail without crashing the test process.
        try #require(backing != nil)
        let view = try #require(ViewPageDocument.make(composed, plan: plan(), margin: 0))
        let page = try #require(view.page(at: 1))
        #expect(page.string?.contains("LINK SOURCE") == true)
        #expect(page.annotations.first?.url?.absoluteString == "https://example.com/")
        #expect(page.annotations.first?.hasAppearanceStream == true)
    }

    @Test("開き直した紙のリンクは見開きに移っても注釈の元を持ち、最後の紙とともに手放す")
    func reopenedPaperKeepsAnnotationSource() throws {
        weak var backing: CGPDFDocument?
        weak var sourceDocument: PDFDocument?
        weak var reopenedDocument: PDFDocument?
        var reopened: PDFDocument? = try autoreleasepool {
            let source = try #require(PDFDocument(data: Self.linkedPDF()))
            sourceDocument = source
            backing = source.page(at: 0)?.pageRef?.document
            let composed = try #require(PaperComposer.compose(source, paper: nil, rebuildingPageTree: true))
            let data = try #require(composed.dataRepresentation())
            let reopened = try #require(PaperComposer.reopenedPaper(from: data, annotationSources: source))
            reopenedDocument = reopened
            return reopened
        }
        #expect(sourceDocument == nil)
        try #require(backing != nil)
        var view: PDFDocument? = try autoreleasepool {
            let paper = try #require(reopened)
            return try #require(ViewPageDocument.make(paper, plan: plan(), margin: 0))
        }
        autoreleasepool { reopened = nil }
        #expect(reopenedDocument == nil)
        try #require(backing != nil)
        try autoreleasepool {
            let page = try #require(view?.page(at: 1))
            #expect(page.string?.contains("LINK SOURCE") == true)
            #expect(page.annotations.first?.url?.absoluteString == "https://example.com/")
            #expect(page.annotations.first?.hasAppearanceStream == true)
        }
        autoreleasepool { view = nil }
        #expect(backing == nil)
    }

    @Test("表示用の写しは元を解放しても再コピーでき、最後の写しとともに元も解放する", arguments: [false, true])
    func viewCopiesKeepSources(numbers: Bool) throws {
        weak var backing: CGPDFDocument?
        weak var sourceDocument: PDFDocument?
        var view: PDFDocument? = try autoreleasepool {
            let source = try #require(PDFDocument(data: Self.linkedPDF()))
            sourceDocument = source
            backing = source.page(at: 0)?.pageRef?.document
            return try #require(ViewPageDocument.make(source, plan: plan(numbers: numbers), margin: 15))
        }
        #expect(sourceDocument == nil)
        try #require(backing != nil)
        try autoreleasepool {
            let page = try #require(view?.page(at: 1))
            let copy = try #require(StandalonePage.copy(of: page))
            let detail = "表示ページの注釈=\(page.annotations.count)、再コピー後=\(copy.annotations.count)"
            #expect(copy.annotations.first?.url?.absoluteString == "https://example.com/", "\(detail)")
            #expect(copy.annotations.first?.hasAppearanceStream == true, "\(detail)")
        }
        autoreleasepool { view = nil }
        #expect(backing == nil)
    }

    @Test("紙の合成とページのコピーを重ねても注釈の最初の文書まで残す")
    func copiesKeepTransitiveSources() throws {
        weak var backing: CGPDFDocument?
        var page: PDFPage? = try autoreleasepool {
            let source = try #require(PDFDocument(data: Self.linkedPDF()))
            backing = source.page(at: 0)?.pageRef?.document
            let paper = try #require(PaperComposer.compose(source, paper: nil))
            let original = try #require(paper.page(at: 0))
            return try #require(StandalonePage.copy(of: original))
        }
        try #require(backing != nil)
        try autoreleasepool {
            let original = try #require(page)
            let copy = try #require(StandalonePage.copy(of: original))
            #expect(copy.annotations.count == 1)
            #expect(copy.annotations.first?.hasAppearanceStream == true)
            #expect(copy.string?.contains("LINK SOURCE") == true)
        }
        autoreleasepool { page = nil }
        #expect(backing == nil)
    }

    @Test("画像の表示用切り抜きは自分の文書のページで、元の文書がなくなっても読める")
    func imageCropOwnsItsPages() throws {
        weak var backing: CGPDFDocument?
        let cropped = try autoreleasepool {
            let source = try RenderingFixtures.pdf()
            backing = source.page(at: 0)?.pageRef?.document
            return ImagePageRenderer.viewDocument(of: source)
        }
        #expect(backing == nil)
        #expect(cropped.page(at: 0)?.pageRef?.document != nil)
        #expect(cropped.page(at: 0)?.string?.contains("PAGE-1") == true)
    }

    @Test("紙の見本はページだけを取り出しても描画元の文書を残す")
    func sampleKeepsSource() throws {
        weak var backing: CGPDFDocument?
        let page = try autoreleasepool {
            let source = try RenderingFixtures.pdf()
            let text = try #require(source.page(at: 0))
            let page = try #require(
                PaperComposer.sample(
                    text: text, paper: nil, pageSize: CGSize(width: 300, height: 500),
                    margins: .uniform(millimeters: 0)))
            backing = page.pageRef?.document
            return page
        }
        try #require(backing != nil)
        #expect(page.string?.contains("PAGE-1") == true)
    }

    // A tiling pattern whose cell paints through a luminosity soft mask. A PDF context writes the pattern when the
    // page ends and then replays the mask group from this document (`pdf_softmask_draw_softmask`), so the document
    // has to outlive `endPDFPage`. A freed one was read at that point and crashed the reading PDF export.
    static func softMaskPatternPDF() -> Data {
        let cell = "q /GS0 gs 1 0 0 rg 0 0 20 20 re f Q"
        let mask = "0.5 g 0 0 10 20 re f"
        let page = "/Pattern cs /P0 scn 0 0 100 100 re f"
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] /Resources << /Pattern << /P0 4 0 R >> >> /Contents 8 0 R >>",
            "<< /Type /Pattern /PatternType 1 /PaintType 1 /TilingType 1 /BBox [0 0 20 20] /XStep 20 /YStep 20 /Resources << /ExtGState << /GS0 5 0 R >> >> /Length \(cell.utf8.count) >>\nstream\n\(cell)\nendstream",
            "<< /Type /ExtGState /SMask << /Type /Mask /S /Luminosity /G 6 0 R >> >>",
            "<< /Type /XObject /Subtype /Form /BBox [0 0 20 20] /Group << /S /Transparency /CS /DeviceGray >> /Resources 7 0 R /Length \(mask.utf8.count) >>\nstream\n\(mask)\nendstream",
            "<< /ColorSpace << /CS0 /DeviceGray >> >>",
            "<< /Length \(page.utf8.count) >>\nstream\n\(page)\nendstream",
        ]
        var pdf = "%PDF-1.4\n"
        var offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(pdf.utf8.count)
            pdf += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let xref = pdf.utf8.count
        pdf += "xref\n0 9\n0000000000 65535 f \n"
        for offset in offsets { pdf += String(format: "%010d 00000 n \n", offset) }
        pdf += "trailer\n<< /Size 9 /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return Data(pdf.utf8)
    }

    @Test("取り込んだ切り出しの元の文書は、ページを閉じた後も PDF とともに残り、柄の中のソフトマスクを書き出せる")
    func captureKeepsSoftMaskSourceUntilClose() async throws {
        weak var backing: CGPDFDocument?
        let output = try await PDFDrawing.data(pageSize: CGSize(width: 200, height: 200)) { context in
            context.beginPDFPage(nil)
            try autoreleasepool {
                // The paginator drops each slice before the page ends; only the context may still own its source.
                let printed = try FlowPageCapture.draw(
                    Self.softMaskPatternPDF(), into: CGRect(x: 50, y: 50, width: 100, height: 100), in: context)
                backing = printed.page.pageRef?.document
            }
            // Stop before ending the page if the owner vanished; a regression must fail without crashing the process.
            try #require(backing != nil)
            context.endPDFPage()
            try #require(backing != nil)
        }
        #expect(backing == nil)
        #expect(output.range(of: Data("/Luminosity".utf8)) != nil)
        let page = try #require(PDFDocument(data: output)?.page(at: 0))
        let pixels = try PagePixels(page)
        // Half-grey luminosity lets the red cell through at about half strength.
        #expect(pixels.bounds { r, g, b in r > 200 && g < 200 && b < 200 && abs(g - b) < 20 } != nil)
    }

    @Test("PDF に描いたページは、元の文書を手放しても PDF を閉じるまで描画元を残す")
    func drawnPageKeepsSourceUntilClose() async throws {
        weak var backing: CGPDFDocument?
        weak var sourceDocument: PDFDocument?
        _ = try await PDFDrawing.data(pageSize: CGSize(width: 100, height: 100)) { context in
            context.beginPDFPage(nil)
            try autoreleasepool {
                let source = try #require(PDFDocument(data: Self.softMaskPatternPDF()))
                sourceDocument = source
                let page = try #require(source.page(at: 0))
                backing = page.pageRef?.document
                context.draw(page, with: .mediaBox)
            }
            #expect(sourceDocument == nil)
            try #require(backing != nil)
            context.endPDFPage()
        }
        #expect(backing == nil)
    }
}
