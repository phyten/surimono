import PDFKit
import SurimonoCore
import Testing

@testable import SurimonoRendering

@MainActor
struct PaperContentBottomTests {
    @Test("方眼の紙を敷いたページも、紙と違う所から本文の下端を測る")
    func gridPaperIsToldApartFromTheText() throws {
        let size = CGSize(width: 300, height: 500)
        let paper = try draw(size: size) { context in
            context.beginPDFPage(nil)
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(origin: .zero, size: size))
            context.setStrokeColor(CGColor(srgbRed: 0.8, green: 0.88, blue: 0.95, alpha: 1))
            context.setLineWidth(0.5)
            for y in stride(from: 7.0, to: 500, by: 14.17) {
                context.move(to: CGPoint(x: 0, y: y))
                context.addLine(to: CGPoint(x: 300, y: y))
            }
            for x in stride(from: 7.0, to: 300, by: 14.17) {
                context.move(to: CGPoint(x: x, y: 0))
                context.addLine(to: CGPoint(x: x, y: 500))
            }
            context.strokePath()
            context.endPDFPage()
        }
        let body = try draw(size: size) { context in
            for bottom in [260.0, 120.0] {
                context.beginPDFPage(nil)
                context.setFillColor(CGColor(gray: 0.15, alpha: 1))
                context.fill(CGRect(x: 42, y: bottom, width: 180, height: 400 - bottom))
                context.endPDFPage()
            }
        }
        let paperPage = try #require(paper.page(at: 0))
        let composed = try #require(PaperComposer.compose(body, paper: paperPage))
        let bottoms = ViewPageDocument.contentBottoms(of: composed, pages: [0, 1], margin: 42)
        #expect(abs((bottoms[0] ?? -1) - 260) <= 1)
        #expect(abs((bottoms[1] ?? -1) - 120) <= 1)
    }

    private func draw(size: CGSize, _ body: (CGContext) -> Void) throws -> PDFDocument {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        let consumer = try #require(CGDataConsumer(data: data as CFMutableData))
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        body(context)
        context.closePDF()
        return try #require(PDFDocument(data: data as Data))
    }
}
