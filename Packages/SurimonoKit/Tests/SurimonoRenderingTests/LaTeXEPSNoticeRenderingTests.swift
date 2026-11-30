import AppKit
import Foundation
import SurimonoCore
import Testing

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
        #expect(text.contains("EPS is not supported"))
        #expect(text.contains("PDF version"))
        #expect(result.issues.contains { $0.detail.contains("EPS is not supported") })
    }
}
