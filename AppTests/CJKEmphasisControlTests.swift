import AppKit
import SurimonoCore
import SwiftUI
import Testing
import Vision

@testable import Surimono

@MainActor
struct CJKEmphasisControlTests {
    @Test("単独ノートブックと混在合本の表示画面に選んだ強調の値が表示される", .timeLimit(.minutes(1)), arguments: [false, true])
    func notebookPanel(inBinder: Bool) async throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let urls = ["entry.ipynb", "chapter.org"].map { root.appendingPathComponent($0) }
        let notebook = #"{"nbformat":4,"cells":[{"cell_type":"markdown","source":"今日は**「晴れ」**です"}]}"#
        let model = DocumentViewModel(
            data: Data(notebook.utf8), fileURL: nil, format: inBinder ? .pdf : .notebook,
            preferences: AppPreferences(defaults: suite.defaults), library: UserLibrary(root: root),
            settingsStore: DocumentSettingsStore(directory: root.appendingPathComponent("Settings")),
            binder: inBinder ? BinderModel(orderedURLs: urls) : nil)
        defer { model.closeWindow() }
        model.setCJKEmphasis(false, for: .notebook)
        model.isReadingPanelOpen = true
        if !inBinder { model.render() }
        let screen = OrgReadingTestWindow(width: 1100, height: 800) {
            ViewModeView(model: model).environment(\.locale, Locale(identifier: "en"))
        }
        defer { screen.window.close() }
        try await screen.wait("Layout of the reading panel") {
            model.showsReadingPanel && (inBinder || model.contentsFacts != nil)
                && OrgReadingTestWindow.elements(in: screen.host).contains {
                    $0 is NSScrollView && $0.accessibilityFrame().minX > 0 && $0.accessibilityFrame().width < 300
                }
        }
        // Read the drawn panel, including SwiftUI's scroll content, on the same paper shown to the reader.
        let width = ReadingPanelMetrics.width
        let panel = CGRect(x: screen.host.bounds.maxX - width, y: 0, width: width, height: screen.host.bounds.height)
        let bitmap = try #require(screen.host.bitmapImageRepForCachingDisplay(in: panel))
        screen.host.cacheDisplay(in: panel, to: bitmap)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        Attachment.record(png, named: inBinder ? "binder-reading.png" : "notebook-reading.png")
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = ["en-US"]
        try VNImageRequestHandler(data: png).perform([request])
        let rows = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        #expect(rows.joined(separator: " ").contains("Emphasis Without Spaces"), "\(rows)")
        #expect(rows.contains { $0.split(whereSeparator: { !$0.isLetter }).contains("Off") }, "\(rows)")
    }

    @Test(
        "有効な強調メニューの文字は、ライト・ダーク両方で背景とのコントラストを4.5以上保つ",
        arguments: [false, true])
    func enabledMenuContrast(dark: Bool) throws {
        let suite = TestDefaultsSuite()
        defer { suite.remove() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = DocumentViewModel(
            data: Data(), fileURL: nil, format: .org, preferences: AppPreferences(defaults: suite.defaults),
            library: UserLibrary(root: root),
            settingsStore: DocumentSettingsStore(directory: root.appendingPathComponent("Settings")))
        defer { model.stop() }
        let view = CJKEmphasisControl(model: model, format: .org).picker
            .fixedSize().padding(8).tint(PrintPalette.aiControl).background(PrintPalette.raised)
            .environment(\.colorScheme, dark ? .dark : .light)
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.setFrameSize(host.fittingSize)
        host.layoutSubtreeIfNeeded()
        let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        let scale = CGFloat(image.pixelsWide) / image.size.width
        func hex(x: Int, y: Int) throws -> String {
            let color = try #require(image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
            return String(
                format: "#%02x%02x%02x", Int((color.redComponent * 255).rounded()),
                Int((color.greenComponent * 255).rounded()), Int((color.blueComponent * 255).rounded()))
        }
        // Sample the plate before the first glyph, then the central strip of text, excluding the arrow and edges.
        let fill = try hex(x: Int(12 * scale), y: image.pixelsHigh / 2)
        let halfBand = Int(4 * scale)
        var contrast = 1.0
        for x in Int(16 * scale)..<image.pixelsWide / 2 {
            for y in (image.pixelsHigh / 2 - halfBand)...(image.pixelsHigh / 2 + halfBand) {
                let ink = try hex(x: x, y: y)
                contrast = max(contrast, try #require(CodeColor.contrast(ink, fill)))
            }
        }
        #expect(contrast >= 4.5, "dark=\(dark), fill=\(fill), contrast=\(contrast)")
    }
}
