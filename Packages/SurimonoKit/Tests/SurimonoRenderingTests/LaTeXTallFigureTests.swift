import AppKit
import PDFKit
import SurimonoCore
import SurimonoFormats
import Testing

@testable import SurimonoRendering

@MainActor
struct LaTeXTallFigureTests {
    @Test(
        "本文より背の高い画像の図は画像だけを縮め、複数行の図題は普通の図と同じ大きさで画像の下に中央で組む",
        .timeLimit(.minutes(1)))
    func tallImage() async throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (name, height) in [("tall", 1000), ("small", 50)] {
            let svg =
                #"<svg xmlns="http://www.w3.org/2000/svg" width="100" height="\#(height)"><rect width="100" height="\#(height)" fill="red"/></svg>"#
            try Data(svg.utf8).write(to: folder.appending(path: name + ".svg"))
        }
        let long = String(repeating: "縦長の画像に付けた長い図題が何行にも折り返す。", count: 8)
        let text = #"""
            \documentclass{ujreport}
            \begin{document}
            \chapter{図}
            \begin{figure}[p]\centering\includegraphics[height=1.3\textheight]{tall.svg}\caption{\#(long)}\end{figure}
            \begin{figure}[h]\centering\includegraphics[height=2cm]{small.svg}\caption{小さい画像の図題}\end{figure}
            本文。
            \end{document}
            """#
        let file = folder.appending(path: "main.tex")
        try Data(text.utf8).write(to: file)
        let info = LaTeXConverter.documentClassInfo(text)
        let themeID = PrintThemeLibrary.defaultLaTeXStyle(for: info)
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == themeID })
        let prepared = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(text.utf8), fileURL: file, format: .latex),
            settings: .init(
                layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""),
                options: PrintOptions().defaults(for: .latex)))
        let pdf = prepared.logicalDocument
        let tallCaption = try #require(pdf.findString("縦長の画像に付けた長い図題").first)
        let smallCaption = try #require(pdf.findString("小さい画像の図題").first)
        let page = try #require(tallCaption.pages.first)
        let tall = tallCaption.bounds(for: page)
        let small = smallCaption.bounds(for: try #require(smallCaption.pages.first))
        // The caption keeps its type size: its first line is as tall as the ordinary figure's caption.
        #expect(abs(tall.height - small.height) < 0.5)
        let image = try #require(try PagePixels(page).bounds { r, g, b in r > 200 && g < 80 && b < 80 })
        let media = page.bounds(for: .mediaBox)
        // Centred like the class's symmetric text block, above the caption, and on the page.
        #expect(image.minY >= 0 && image.maxY <= media.height)
        #expect(media.height - image.maxY > tall.maxY)
        #expect(abs(image.midX - media.midX) < 8)
        #expect(image.height > image.width * 5)
    }

    @Test(
        "minipage の中の図題は、どのクラスでも図の直下の図題と同じだけ図から離れ、負の vspace で縮む",
        .timeLimit(.minutes(2)))
    func minipageCaptionMatchesFloatCaption() async throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let image =
            #"<svg xmlns="http://www.w3.org/2000/svg" width="160" height="100" viewBox="0 0 160 100"><rect width="160" height="100" fill="red"/></svg>"#
        try Data(image.utf8).write(to: folder.appending(path: "chart.svg"))

        func gap(_ documentClass: String, minipage: Bool, spacing: String = "0pt") async throws -> CGFloat {
            let graphic = #"\includegraphics[width=160pt]{chart.svg}\vspace{\#(spacing)}\caption{Geometry marker}"#
            let body =
                minipage
                ? #"\begin{minipage}[t]{0.8\linewidth}\centering "# + graphic + #"\end{minipage}"# : graphic
            let text = #"""
                \documentclass\#(documentClass)
                \begin{document}
                \begin{figure}[h]\centering
                \#(body)
                \end{figure}
                \end{document}
                """#
            let file = folder.appending(path: "main.tex")
            try Data(text.utf8).write(to: file)
            let themeID = PrintThemeLibrary.defaultLaTeXStyle(for: LaTeXConverter.documentClassInfo(text))
            let theme = try #require(PrintThemeLibrary.load().first { $0.id == themeID })
            let prepared = try await DocumentRenderer().prepare(
                DocumentSource(data: Data(text.utf8), fileURL: file, format: .latex),
                settings: .init(
                    layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""),
                    options: PrintOptions().defaults(for: .latex)))
            let pdf = prepared.logicalDocument
            let caption = try #require(pdf.findString("Geometry marker").first)
            let page = try #require(caption.pages.first)
            let image = try #require(try PagePixels(page).bounds { r, g, b in r > 200 && g < 80 && b < 80 })
            return page.bounds(for: .mediaBox).height - image.maxY - caption.bounds(for: page).maxY
        }

        // TeX puts \abovecaptionskip above a caption whether or not it stands in a minipage.
        for documentClass in ["{article}", "[sigconf,nonacm]{acmart}"] {
            let float = try await gap(documentClass, minipage: false)
            let inside = try await gap(documentClass, minipage: true)
            #expect(abs(inside - float) < 1.5, "\(documentClass): \(inside) vs \(float)")
        }
        let normal = try await gap("[sigconf,nonacm]{acmart}", minipage: true)
        let negative = try await gap("[sigconf,nonacm]{acmart}", minipage: true, spacing: "-2.5em")
        #expect((19...28).contains(normal - negative))
    }

    @Test("縮める必要のない図は、幅と高さを指定した画像を指定した枠いっぱいに描く", .timeLimit(.minutes(1)))
    func statedBox() async throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // A raster square: how an SVG without a viewBox fills a stretched box differs between WebKit versions.
        let bitmap = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 100, pixelsHigh: 100, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 100, height: 100).fill()
        NSGraphicsContext.restoreGraphicsState()
        try #require(bitmap.representation(using: .png, properties: [:])).write(
            to: folder.appending(path: "square.png"))
        let text = #"""
            \documentclass{ujreport}
            \begin{document}
            本文。
            \begin{figure}[h]\centering\includegraphics[width=3cm,height=2cm]{square.png}\caption{正方形}\end{figure}
            本文。
            \end{document}
            """#
        let file = folder.appending(path: "main.tex")
        try Data(text.utf8).write(to: file)
        let themeID = PrintThemeLibrary.defaultLaTeXStyle(for: LaTeXConverter.documentClassInfo(text))
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == themeID })
        let prepared = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(text.utf8), fileURL: file, format: .latex),
            settings: .init(
                layout: .a4Single, theme: theme, preset: .init(id: "none", name: ""),
                options: PrintOptions().defaults(for: .latex)))
        let page = try #require(prepared.logicalDocument.page(at: 0))
        let image = try #require(try PagePixels(page).bounds { r, g, b in r > 200 && g < 80 && b < 80 })
        // 3 cm by 2 cm, as stated, not a 2 cm square inside that box.
        #expect(abs(image.width - 3 * 72 / 2.54) < 3 && abs(image.height - 2 * 72 / 2.54) < 3)
    }
}
