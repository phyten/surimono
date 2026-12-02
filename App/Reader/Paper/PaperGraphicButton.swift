import AppKit
import QuartzCore
import SurimonoCore

/// A control on the paper view, outside the PDF document and its printable page overlays.
final class PaperGraphicButton: NSButton {
    static let paperGap: CGFloat = 6

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 38, height: 23))
        isBordered = false
        appearance = NSAppearance(named: .aqua)
        contentTintColor = NSColor(white: 0.22, alpha: 1)
        configureSymbol("square.and.arrow.down")
        imagePosition = .imageOnly
        wantsLayer = true
        setAccessibilityIdentifier("paper.graphic.export")
    }

    private var currentSymbol: String?

    func configureSymbol(_ name: String) {
        guard currentSymbol != name else { return }
        currentSymbol = name
        let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        let chevron = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)
        let icon = NSImage(size: NSSize(width: 26, height: 16), flipped: false) { _ in
            symbol?.draw(in: CGRect(x: 0, y: 0, width: 15, height: 16))
            chevron?.draw(in: CGRect(x: 18, y: 4.5, width: 8, height: 6))
            return true
        }
        icon.isTemplate = true
        image = icon
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        // The paper can be white in either appearance. Give the symbol its own opaque button surface.
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        NSColor(white: isHighlighted ? 0.84 : 0.94, alpha: 1).setFill()
        outline.fill()
        NSColor(white: 0.49, alpha: 1).setStroke()
        outline.lineWidth = 1
        outline.stroke()
        super.draw(dirtyRect)
    }

    func appear(animated: Bool) {
        layer?.removeAnimation(forKey: "graphicAppearance")
        guard animated else { return }
        let spring = CASpringAnimation(keyPath: "transform.scale")
        spring.fromValue = 0.82
        spring.toValue = 1
        spring.damping = 16
        spring.stiffness = 280
        spring.duration = min(0.35, spring.settlingDuration)
        layer?.add(spring, forKey: "graphicAppearance")
    }
}

extension RenderedDiagram {
    var exportLabel: String {
        switch kind {
        case .code: String(localized: "Code block \(number)")
        case .table: String(localized: "Table \(number)")
        case .image, .illustration: String(localized: "Image \(number)")
        case .diagram: String(localized: "Diagram \(number)")
        }
    }
}
