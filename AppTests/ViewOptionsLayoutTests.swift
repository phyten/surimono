import AppKit
import SwiftUI
import Testing

@testable import Surimono

@MainActor
@Suite(.serialized)
struct ViewOptionsLayoutTests {
    @Test(
        "各言語のツールバー表示の選択肢は、完全なアクセシビリティ名を持ち、パネルの内側に収まる",
        arguments: ["ja", "de", "es", "fr", "en", "ko", "zh-Hans", "zh-Hant"])
    func toolbarChoicesFit(_ language: String) async throws {
        let suite = TestDefaultsSuite()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            suite.remove()
            try? FileManager.default.removeItem(at: root)
        }
        let preferences = AppPreferences(defaults: suite.defaults)
        preferences.corners = .standard
        let model = DocumentViewModel(
            data: TestFixtures.pdf("Body"), fileURL: nil, format: .pdf, preferences: preferences,
            library: UserLibrary(root: root),
            settingsStore: DocumentSettingsStore(directory: root.appendingPathComponent("Settings")))
        defer { model.stop() }
        model.start()
        let deadline = ContinuousClock.now + .seconds(5)
        while model.displayUnits.isEmpty {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(20))
        }
        let parent = NSWindow(
            contentRect: NSRect(x: 250, y: 250, width: 460, height: 500), styleMask: [.titled], backing: .buffered,
            defer: false)
        parent.isReleasedWhenClosed = false
        parent.contentView = NSHostingView(
            rootView: Color.clear.popover(isPresented: model.controlBinding(\.isViewOptionsPresented)) {
                ViewOptionsPopover(model: model)
                    .environment(\.locale, Locale(identifier: language))
            }.tint(PrintPalette.aiControl))
        parent.makeKeyAndOrderFront(nil)
        defer { parent.close() }
        model.isViewOptionsPresented = true
        let window = try await PopoverCloseControlTests.popoverWindow(of: parent)
        defer { model.isViewOptionsPresented = false }
        // SwiftUI first measures the localized controls, then lays out the panel at their final width.
        try await Task.sleep(for: .milliseconds(300))
        let host = try #require(window.contentView)
        let bundlePath = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: bundlePath))
        let nodes = OrgReadingTestWindow.elements(in: host)
        for key in ["Always", "On Hover"] {
            let title = bundle.localizedString(forKey: key, value: nil, table: nil)
            let choice = try #require(
                nodes.first {
                    $0.accessibilityRole() == .radioButton
                        && [$0.accessibilityTitle(), $0.accessibilityLabel()].contains(title)
                }, "\(language) \(title)")
            let bounds = choice.accessibilityFrame()
            #expect(!bounds.isEmpty)
            #expect(choice.isAccessibilityEnabled())
            #expect(window.frame.contains(bounds), "\(language) \(title) \(bounds) panel \(window.frame)")
        }
    }
}
