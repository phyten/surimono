import AppKit
import SurimonoCore
import SwiftUI
import Testing

@testable import Surimono

@MainActor
struct CJKEmphasisControlTests {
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
        let view = CJKEmphasisControl(model: model).picker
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
