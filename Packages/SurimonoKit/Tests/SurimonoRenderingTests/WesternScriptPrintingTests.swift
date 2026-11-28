import PDFKit
import SurimonoCore
import SurimonoRendering
import Testing

@MainActor
struct WesternScriptPrintingTests {
    @Test(
        "和文の文書のキリル文字とギリシャ文字は欧文書体で刷り、和文は和文書体のまま", .timeLimit(.minutes(1)),
        arguments: [("standard", "HelveticaNeue"), ("mincho", "Times-Roman")])
    func westernFaces(themeID: String, expected: String) async throws {
        let source = "# 見出し\n\n日本語の本文に Кириллица と Ελληνικά を混ぜる。\n"
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == themeID })
        let result = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(source.utf8), format: .markdown),
            settings: RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "")))
        let bytes = try #require(result.logicalDocument.dataRepresentation())
        let pdf = try #require(PDFDocument(data: bytes))
        #expect(pdf.findString("Кириллица").count == 1)
        #expect(pdf.findString("Ελληνικά").count == 1)
        let faces = Set(
            String(decoding: bytes, as: UTF8.self).matches(of: #/\/BaseFont\s*\/(?:[A-Z]{6}\+)?([^/\s<>]+)/#)
                .map { String($0.output.1) })
        #expect(faces.contains(expected), "\(faces)")
        #expect(faces.contains { $0.hasPrefix("Hira") }, "\(faces)")
    }
}

extension WesternScriptPrintingTests {
    @Test(
        "単独のギリシャ文字・µ と μ・度の記号も、元の文字のまま紙から読み取れる", .timeLimit(.minutes(1)),
        arguments: ["standard", "mincho", "tategaki"])
    func singleLetters(themeID: String) async throws {
        let tokens = ["β版", "α", "Ω", "30°", "5µm", "5μm", "Кириллица", "Ελληνικά"]
        let source = "本文に " + tokens.joined(separator: " と ") + " を並べる。\n"
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == themeID })
        let result = try await DocumentRenderer().prepare(
            DocumentSource(data: Data(source.utf8), format: .markdown),
            settings: RenderSettings(layout: .a4Single, theme: theme, preset: .init(id: "none", name: "")))
        let bytes = try #require(result.logicalDocument.dataRepresentation())
        let pdf = try #require(PDFDocument(data: bytes))
        // The micro sign and the Greek letter stay two characters through the PDF (Times New Roman merged them).
        let text = try #require(pdf.page(at: 0)?.string).filter { !$0.isWhitespace }
        for token in tokens { #expect(text.contains(token), "\(themeID) \(token) \(text)") }
        guard themeID != "tategaki" else {
            // PDFKit returns a vertical page's columns out of order and splits a sideways letter from an upright
            // one in a search, as it did before these faces; the vertical tests read each column instead.
            return
        }
        let positions = tokens.compactMap { text.range(of: $0)?.lowerBound }
        #expect(positions == positions.sorted(), "\(themeID) \(text)")
        for token in tokens {
            let found = pdf.findString(token, withOptions: [.literal])
            #expect(found.count == 1, "\(themeID) \(token)")
            #expect(found.first?.string == token, "\(themeID) \(token)")
        }
    }
}
