import SurimonoCore
import SwiftUI

extension DocumentViewModel {
    func appliedReadingPreset(for format: DocumentFormat) -> AppliedFormatPreset? {
        documentFormatPresets[format.rawValue]
    }

    /// Reuse the normal file/document resolution. A preset supplies the defaults beneath manuscript instructions.
    var documentReadingDefaults: FormatReadingChoices {
        var defaults = preferences.formatReadingDefaults
        for (key, preset) in documentFormatPresets {
            if let format = DocumentFormat(rawValue: key), format.usesFormatReadingSettings {
                defaults.replaceDefaults(for: format, with: preset.values.reading)
            }
        }
        return defaults
    }

    var documentOrgDefaults: OrgReadingDefaults {
        appliedReadingPreset(for: .org)?.values.org ?? preferences.orgReadingDefaults ?? .surimono
    }

    func availableReadingPresets(for format: DocumentFormat) -> [FormatPreset] {
        let presets = preferences.presets(for: format)
        guard binder != nil else { return format == openingFormat ? presets : [] }
        guard
            FormatDefaultOption.allCases.contains(where: {
                $0 != .pageTurn && $0 != .printLayout && $0.applies(to: format)
            })
                || format.usesFormatReadingSettings || [.org, .plainText, .html].contains(format)
        else { return [] }
        func memberValues(_ preset: FormatPreset) -> FormatPreset.Values {
            var values = preset.values
            values.opening[FormatDefaultOption.pageTurn.rawValue] = nil
            values.opening[FormatDefaultOption.printLayout.rawValue] = nil
            return values
        }
        guard let standard = presets.first else { return [] }
        return presets.filter {
            $0.id == standard.id || memberValues($0) != memberValues(standard)
                || $0.values == memberValues($0)
        }
    }

    func applyReadingPreset(_ preset: FormatPreset) {
        let format = preset.format
        guard readingFormats.contains(where: { $0.format == format }),
            let current = availableReadingPresets(for: format).first(where: { $0.id == preset.id })
        else { return }
        setReadingPreset(.init(id: current.id, name: current.name, values: current.values), for: format)
    }

    func setReadingPreset(_ preset: AppliedFormatPreset?, for format: DocumentFormat) {
        guard binder != nil || openingFormat == format, readingFormats.contains(where: { $0.format == format }) else {
            return
        }
        documentFormatPresets[format.rawValue] = preset
        // CJK emphasis is a document choice independent of format presets.
        let emphasis = localOpeningChoices[format.rawValue]?["cjkEmphasis"]
        localOpeningChoices[format.rawValue] = emphasis.map { ["cjkEmphasis": $0] }
        formatReading.replaceDefaults(for: format, with: .init())
        if format == .org { orgDocumentReading.resetValues() }
        if binder == nil { applySingleReadingPreset(for: format, replacingBreakChoices: true) }
    }
}

struct DocumentFormatPresetPicker: View {
    let model: DocumentViewModel
    let format: DocumentFormat
    @Environment(\.locale) private var locale

    var body: some View {
        let applied = model.appliedReadingPreset(for: format)
        let available = model.availableReadingPresets(for: format)
        if !available.isEmpty || applied != nil {
            VStack(alignment: .leading, spacing: 6) {
                Text("Preset").font(.callout.weight(.semibold))
                let inherited = String(localized: LocalizedStringResource("Use Format Default", locale: locale))
                let libraryChoices = available.map { preset in
                    PresetRadioGroup.Choice(
                        id: preset.id, title: applied.flatMap { $0.id == preset.id ? $0.name : nil } ?? preset.name)
                }
                let retained = applied.flatMap { value in
                    available.contains { $0.id == value.id }
                        ? nil : PresetRadioGroup.Choice(id: value.id, title: value.name)
                }
                PresetRadioGroup(
                    choices: [.init(id: nil, title: inherited)] + libraryChoices + [retained].compactMap { $0 },
                    selected: applied?.id
                ) { id in
                    if let id, let preset = available.first(where: { $0.id == id }) {
                        model.applyReadingPreset(preset)
                    } else if id == nil {
                        model.setReadingPreset(nil, for: format)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// AppKit owns interaction and accessibility. The two indicator states use the reading panel’s monochrome palette.
private struct PresetRadioGroup: NSViewRepresentable {
    struct Choice: Equatable {
        let id: String?
        let title: String
    }
    let choices: [Choice]
    let selected: String?
    let choose: (String?) -> Void
    @Environment(\.isEnabled) private var isEnabled

    final class Coordinator: NSObject {
        var choices: [Choice] = []
        var choose: ((String?) -> Void)?
        @objc func press(_ sender: NSButton) {
            sender.window?.makeFirstResponder(sender)
            if choices.indices.contains(sender.tag) { choose?(choices[sender.tag].id) }
        }
    }

    final class Button: NSButton {
        weak var radioGroup: NSStackView?
        override var acceptsFirstResponder: Bool { isEnabled }

        override func keyDown(with event: NSEvent) {
            let step: Int
            switch event.specialKey {
            case .leftArrow, .upArrow: step = -1
            case .rightArrow, .downArrow: step = 1
            default: return super.keyDown(with: event)
            }
            guard event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
                let stack = radioGroup, stack.arrangedSubviews.count > 1,
                let next = stack.arrangedSubviews[
                    (tag + step + stack.arrangedSubviews.count) % stack.arrangedSubviews.count] as? NSButton
            else { return super.keyDown(with: event) }
            next.performClick(self)
        }

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            guard isEnabled, let cell else { return }
            // AppKit places the image ahead of the title; keep the ring inside the native indicator.
            let image = cell.imageRect(forBounds: bounds)
            let side: CGFloat = state == .on ? 14 : 12
            let center = image.width > 0 && image.width <= 24 ? image.midX : bounds.minX + 7
            let rect = CGRect(x: center - side / 2, y: bounds.midY - side / 2, width: side, height: side).insetBy(
                dx: 0.5, dy: 0.5)
            if state == .on {
                NSColor.labelColor.setFill()
                NSBezierPath(ovalIn: rect.insetBy(dx: -0.6, dy: -0.6)).fill()
                NSColor.controlBackgroundColor.setFill()
                NSBezierPath(ovalIn: rect.insetBy(dx: 4.1, dy: 4.1)).fill()
            } else {
                NSColor.secondaryLabelColor.setStroke()
                let ring = NSBezierPath(ovalIn: rect)
                ring.lineWidth = 1
                ring.stroke()
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.setAccessibilityElement(true)
        stack.setAccessibilityRole(.radioGroup)
        stack.setAccessibilityLabel(String(localized: "Preset"))
        stack.setAccessibilityIdentifier("document.formatPreset")
        return stack
    }

    func updateNSView(_ stack: NSStackView, context: Context) {
        let coordinator = context.coordinator
        coordinator.choose = choose
        if coordinator.choices != choices {
            coordinator.choices = choices
            for control in stack.arrangedSubviews {
                stack.removeArrangedSubview(control)
                control.removeFromSuperview()
            }
            for (index, choice) in choices.enumerated() {
                let button = Button(
                    radioButtonWithTitle: choice.title, target: coordinator, action: #selector(Coordinator.press(_:)))
                button.tag = index
                button.radioGroup = stack
                button.controlSize = .small
                button.font = .systemFont(ofSize: NSFont.systemFontSize(for: .small))
                button.lineBreakMode = .byTruncatingTail
                button.toolTip = choice.title
                stack.addArrangedSubview(button)
            }
        }
        for case let button as NSButton in stack.arrangedSubviews {
            button.state = choices[button.tag].id == selected ? .on : .off
            button.isEnabled = isEnabled
            button.needsDisplay = true
        }
    }
}
