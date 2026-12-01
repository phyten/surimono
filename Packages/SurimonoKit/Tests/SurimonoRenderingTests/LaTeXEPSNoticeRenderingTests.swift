import AppKit
import Foundation
import SurimonoCore
import Testing
import WebKit

@testable import SurimonoRendering

@MainActor
struct LaTeXEPSNoticeRenderingTests {
    @Test("変換済みの図がないEPSは印刷するPDFに形式と代替方法を出す", .timeLimit(.minutes(1)))
    func unsupportedEPSNotice() async throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = #"\documentclass{article}\begin{document}Before \includegraphics{figure} after.\end{document}"#
        let tex = root.appendingPathComponent("example.tex")
        let data = Data(source.utf8)
        try data.write(to: tex)
        try Data().write(to: root.appendingPathComponent("figure.eps"))
        let result = try await DocumentRenderer().prepare(
            DocumentSource(data: data, fileURL: tex, format: .latex),
            settings: RenderSettings(
                layout: .a4Single,
                theme: PrintTheme(id: "test", name: "Test", css: "body { font: 12pt serif; }"),
                preset: HTMLCleanupPreset(id: "none", name: "None")))
        let text = result.viewDocument.string?.split(whereSeparator: \.isWhitespace).joined(separator: " ") ?? ""
        #expect(text.contains("EPS cannot be shown"))
        #expect(text.contains("same name"))
        #expect(result.issues.contains { $0.detail.contains("EPS cannot be shown") })
    }

    /// The boxes of the notes in the print layout: how many line boxes each has, and its outer rectangle.
    @MainActor
    private final class NoteBoxes {
        var notes: [(fragments: Int, rect: CGRect, textInside: Bool)] = []
        func record(_ view: WKWebView) async {
            let script = """
                return [...document.querySelectorAll('.latex-unsupported')].map(el => {
                  const box = el.getBoundingClientRect();
                  const range = document.createRange();
                  range.selectNodeContents(el);
                  const text = range.getBoundingClientRect();
                  const inside = text.top >= box.top - 0.5 && text.bottom <= box.bottom + 0.5
                    && text.left >= box.left - 0.5 && text.right <= box.right + 0.5;
                  return [el.getClientRects().length, box.left, box.top, box.width, box.height, inside];
                });
                """
            let value = try? await view.callAsyncJavaScript(script, contentWorld: .page)
            notes = (value as? [[Any]] ?? []).map { row in
                let number = { (index: Int) in (row[index] as? NSNumber)?.doubleValue ?? 0 }
                return (
                    Int(number(0)), CGRect(x: number(1), y: number(2), width: number(3), height: number(4)),
                    row[5] as? Bool ?? false
                )
            }
        }
    }

    @Test("折り返す長さの案内の枠は1つの箱で文字を囲み、横に並べた図の枠どうしは重ならない", .timeLimit(.minutes(1)))
    func longNoticeStaysOneBox() async throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = #"""
            \documentclass{article}\begin{document}
            \begin{figure}
            \begin{minipage}{0.45\linewidth}\includegraphics{left.eps}\end{minipage}\hfill
            \begin{minipage}{0.45\linewidth}\includegraphics{right.eps}\end{minipage}
            \caption{Two panels.}
            \end{figure}
            \end{document}
            """#
        let tex = root.appendingPathComponent("example.tex")
        let data = Data(source.utf8)
        try data.write(to: tex)
        try Data().write(to: root.appendingPathComponent("left.eps"))
        try Data().write(to: root.appendingPathComponent("right.eps"))
        let boxes = NoteBoxes()
        let renderer = DocumentRenderer(paginateWithResult: { request in
            let paginator = WebPaginator()
            paginator.inspectPrintLayout = { await boxes.record($0) }
            return try await paginator.paginate(request)
        })
        // A built-in style, so the shared notes' rules of common.css apply.
        let theme = try #require(PrintThemeLibrary.load().first { $0.id == "standard" })
        _ = try await renderer.render(
            DocumentSource(data: data, fileURL: tex, format: .latex),
            settings: RenderSettings(
                layout: .a4Single, theme: theme, preset: HTMLCleanupPreset(id: "none", name: "None")))
        try #require(boxes.notes.count == 2)
        for note in boxes.notes {
            #expect(note.fragments == 1)
            #expect(note.textInside)
            // The message wraps, so a box of one line would be too low to hold it.
            #expect(note.rect.height > 40)
        }
        #expect(!boxes.notes[0].rect.intersects(boxes.notes[1].rect))
    }
}
