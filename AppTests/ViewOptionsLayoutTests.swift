import AppKit
import SurimonoCore
import SwiftUI
import Testing

@testable import Surimono

@MainActor
@Suite(.serialized)
struct ViewOptionsLayoutTests {
    @Test(
        "各言語のツールバー表示の選択肢は、パネル内で全文を表示する",
        arguments: UILanguage.supported, CornerPreset.allCases)
    func toolbarChoicesFit(language: String, corners: CornerPreset) async throws {
        let suite = TestDefaultsSuite()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            suite.remove()
            try? FileManager.default.removeItem(at: root)
        }
        let preferences = AppPreferences(defaults: suite.defaults)
        preferences.corners = corners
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
        let panel = Panel()
        let presentation = Presentation()
        parent.contentView = NSHostingView(
            rootView: Color.clear.popover(isPresented: model.controlBinding(\.isViewOptionsPresented)) {
                ViewOptionsPopover(model: model)
                    .background(PanelBounds(view: panel))
                    .environment(\.appearsActive, presentation.active)
                    .environment(\.locale, Locale(identifier: language))
            }.tint(PrintPalette.aiControl))
        parent.makeKeyAndOrderFront(nil)
        defer { parent.close() }
        model.isViewOptionsPresented = true
        let window = try await PopoverCloseControlTests.popoverWindow(of: parent)
        defer { model.isViewOptionsPresented = false }
        let strings = try #require(
            Bundle.main.url(forResource: language, withExtension: "lproj").flatMap(Bundle.init(url:)))
        let titles = ["Always", "On Hover"].map { strings.localizedString(forKey: $0, value: nil, table: nil) }
        // A background test window can keep the native picker's first, uncompressed measurement.
        // Exercise activation after mounting so SwiftUI measures the installed control again.
        _ = try await layout(in: window, panel: panel, titles: titles, active: false)
        presentation.active = true
        let measured = try await layout(in: window, panel: panel, titles: titles, active: true)
        let detail = "\(language) \(corners) clip=\(measured.clip) picker=\(measured.picker)"
        #expect(measured.clip.contains(measured.picker), "\(detail)")
        // The live popover can draw the native control at its intrinsic width while the test host compresses it.
        // Use its actual leading edge and the size AppKit requests for these titles in either presentation.
        let remaining = measured.clip.maxX - measured.picker.minX
        #expect(remaining >= measured.idealWidth, "\(detail) available=\(remaining) intrinsic=\(measured.idealWidth)")
        for (title, segment) in zip(titles, measured.segments) {
            let visible = segment.intersection(measured.clip).intersection(measured.picker)
            // For a centered label, clipping either edge reduces the available width on both sides of its center.
            let width = 2 * min(segment.midX - visible.minX, visible.maxX - segment.midX)
            let textWidth = (title as NSString).size(withAttributes: [.font: measured.font]).width
            #expect(!visible.isEmpty && width >= textWidth, "\(detail) \(title) visible=\(width) text=\(textWidth)")
        }
    }

    @Observable fileprivate final class Presentation {
        var active = false
    }

    private final class Panel: NSView { var active: Bool? }

    /// Follows the product view's bounds inside the popover, excluding the arrow and window decoration.
    private struct PanelBounds: NSViewRepresentable {
        let view: Panel
        func makeNSView(context: Context) -> Panel { view }
        func updateNSView(_ view: Panel, context: Context) { view.active = context.environment.appearsActive }
    }

    private struct Layout: Equatable {
        let clip: CGRect
        let picker: CGRect
        let idealWidth: CGFloat
        let font: NSFont
        let segments: [CGRect]
    }

    private func layout(in window: NSWindow, panel: Panel, titles: [String], active: Bool) async throws -> Layout {
        let host = try #require(window.contentView)
        let deadline = ContinuousClock.now + .seconds(5)
        var previous: Layout?
        while true {
            // Forcing host layout before SwiftUI applies activation can preserve the first measurement.
            let elements =
                panel.active == active && panel.window === window ? OrgReadingTestWindow.elements(in: host) : []
            // The measurement copy has the same titles. Count distinct, visible native controls before sampling.
            let pickers = elements.compactMap { $0 as? NSSegmentedControl }.filter {
                $0.window === window && $0.isEnabled && !$0.visibleRect.isEmpty
                    && (0..<$0.segmentCount).map($0.label(forSegment:)) == titles
            }
            let current: Layout?
            if pickers.count == 1, let picker = pickers.first {
                current = sample(picker: picker, window: window, panel: panel, titles: titles)
            } else {
                current = nil
            }
            if let current, current == previous { return current }
            try #require(
                ContinuousClock.now < deadline,
                "No stable toolbar layout for \(titles), active=\(active), visible pickers=\(pickers.count): \(String(describing: current))"
            )
            previous = current
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func sample(picker: NSSegmentedControl, window: NSWindow, panel: Panel, titles: [String]) -> Layout? {
        guard let font = picker.font else { return nil }
        let nodes = OrgReadingTestWindow.elements(in: picker)
        let segments = titles.compactMap { title in
            nodes.first {
                $0.accessibilityRole() == .radioButton && $0.isAccessibilityEnabled()
                    && [$0.accessibilityTitle(), $0.accessibilityLabel()].contains(title)
            }.map { panel.convert(window.convertFromScreen($0.accessibilityFrame()), from: nil) }
        }
        let clip = panel.visibleRect.intersection(panel.bounds)
        let frame = picker.convert(picker.bounds, to: panel)
        let idealWidth = picker.intrinsicContentSize.width
        guard !clip.isEmpty, !frame.isEmpty, idealWidth > 0,
            segments.count == titles.count, segments.allSatisfy({ !$0.isEmpty })
        else { return nil }
        return Layout(clip: clip, picker: frame, idealWidth: idealWidth, font: font, segments: segments)
    }
}
