import AppKit
import PDFKit
import SurimonoCore
import SwiftUI

/// A spot on the paper to point out: the logical page it is on, and the rectangle that marks it there, in the page's
/// own coordinates. It belongs to one set of pages, the ones the paper was given (the render's `viewDocument`): the
/// rectangle means nothing on the pages of another document, not even one of the same number of pages.
struct PaperSpot: Equatable {
    let pageIndex: Int
    let anchor: CGRect
    let document: PDFDocument
    var framesLine = false

    static func == (left: Self, right: Self) -> Bool {
        left.pageIndex == right.pageIndex && left.anchor == right.anchor && left.document === right.document
            && left.framesLine == right.framesLine
    }
}

/// The frame the paper shows around a spot for a moment. It is a view laid over the paper view and no part of the
/// pages, so the print and the export never carry it, and it passes every click through to the paper.
@MainActor
final class PaperSpotFrameView: NSView {
    static let defaultLifetime = Duration.seconds(2)
    /// A frame that the paper has not held still under for this long is dropped.
    private static let patience = Duration.seconds(5)
    private static let fadeIn = 0.2
    private static let fadeOut = 0.3
    /// How many ticks in a row the spot must stay in one place before the frame shows, so that it does not slide
    /// along with a window that is still resizing or a page that PDFKit is still placing.
    private static let steadyTicks = 3
    /// How often the paper is scrolled towards a spot out of sight before it is left as it is.
    private static let scrollAttempts = 20
    private static let tick = Duration.milliseconds(33)

    private var spot: PaperSpot?
    private var task: Task<Void, Never>?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        alphaValue = 0
        isHidden = true
        let indigo = NSColor(PrintPalette.paperAi)
        layer?.borderColor = indigo.cgColor
        layer?.borderWidth = 2
        layer?.cornerRadius = AppPreferences.shared.corners.radius(for: .badge, shortestSide: .infinity)
        apply(DisplayAccessibility.shared.options)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func apply(_ options: DisplayAccessibility.Options) {
        // An opaque wash would cover the very text the spot locates. Keep only its perimeter.
        layer?.borderWidth = options.increasedContrast ? 3 : 2
        layer?.backgroundColor =
            options.reduceTransparency ? nil : NSColor(PrintPalette.paperAi).withAlphaComponent(0.08).cgColor
    }

    func dismiss() {
        task?.cancel()
        task = nil
        spot = nil
        removeFromSuperview()
    }

    func show(_ spot: PaperSpot, lifetime: Duration) {
        task?.cancel()
        self.spot = spot
        alphaValue = 0
        isHidden = true
        task = Task { @MainActor [weak self] in await self?.follow(lifetime: lifetime) }
    }

    /// The spot is meant for the pages the paper was made of when it was found. Once the paper is given others, a
    /// reload or a new layout, its coordinates would mark some other text.
    private var isCurrent: Bool {
        guard let paper = superview as? PaperPDFView, let spot else { return false }
        return paper.isMade(of: spot.document)
    }

    /// Scrolls the paper to the spot if it lies out of sight, shows the frame once the spot has held still, keeps it
    /// on the spot while the paper moves, and takes it away after `lifetime`.
    private func follow(lifetime: Duration) async {
        let clock = ContinuousClock()
        let started = clock.now
        let reducesMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        var previous: NSRect?
        var steady = 0
        var scrolls = 0
        while !Task.isCancelled, isCurrent {
            if scrolls < Self.scrollAttempts, scrollToSpot() { scrolls += 1 }
            let target = place()
            steady = Self.isSame(target, previous) ? steady + 1 : 0
            previous = target
            if steady >= Self.steadyTicks { break }
            if clock.now - started > Self.patience {
                removeFromSuperview()
                return
            }
            try? await Task.sleep(for: Self.tick)
        }
        let shown = clock.now
        while !Task.isCancelled, isCurrent {
            let elapsed = clock.now - shown
            alphaValue = reducesMotion ? 1 : min(1, elapsed / .seconds(Self.fadeIn))
            place()
            if elapsed >= lifetime { break }
            try? await Task.sleep(for: Self.tick)
        }
        let fading = clock.now
        let faded = alphaValue
        while !Task.isCancelled, isCurrent, !reducesMotion {
            let elapsed = (clock.now - fading) / .seconds(Self.fadeOut)
            if elapsed >= 1 { break }
            alphaValue = faded * (1 - elapsed)
            place()
            try? await Task.sleep(for: Self.tick)
        }
        // A newer request owns the frame now.
        guard !Task.isCancelled else { return }
        removeFromSuperview()
    }

    /// Scrolls the paper towards the spot when it lies out of sight, and reports whether the paper moved.
    private func scrollToSpot() -> Bool {
        guard let paper = superview as? PaperPDFView, let spot, let target = paper.viewRect(for: spot) else {
            return false
        }
        return paper.scrollIntoSight(target)
    }

    /// Lays the frame over the spot and says where that is, or nil while the spot is off the screen.
    @discardableResult
    private func place() -> NSRect? {
        guard let paper = superview as? PaperPDFView, let spot, let target = paper.viewRect(for: spot) else {
            isHidden = true
            return nil
        }
        let visible = target.intersection(paper.bounds)
        guard !visible.isNull, !visible.isEmpty else {
            isHidden = true
            return nil
        }
        isHidden = false
        if frame != visible { frame = visible }
        return visible
    }

    private static func isSame(_ left: NSRect?, _ right: NSRect?) -> Bool {
        guard let left, let right else { return false }
        return abs(left.minX - right.minX) < 0.5 && abs(left.minY - right.minY) < 0.5
            && abs(left.width - right.width) < 0.5 && abs(left.height - right.height) < 0.5
    }
}
