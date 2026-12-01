import SurimonoCore

/// A reader's zoom and gesture bookkeeping. PDF coordinates, AppKit event admission, notifications, and the
/// display-link lifetime belong to the view.
struct PaperZoomState {
    private static let steps: [Double] = [1, 1.25, 1.5, 2, 3, 4, 6]
    static var maximumZoom: Double { steps[steps.count - 1] }

    private(set) var zoom: Double = 1
    private(set) var displayedZoom: Double = 1
    private(set) var isPinching = false
    private(set) var ignoresPinchRemainder = false
    private var pinchDetector = PinchFlickDetector()
    private var fingerZoom: Double = 1

    var isZoomed: Bool { zoom > 1.001 }

    static func clamp(_ value: Double) -> Double { min(max(value, 1), maximumZoom) }

    func step(up: Bool) -> Double {
        up
            ? Self.steps.first { $0 > zoom + 0.001 } ?? Self.maximumZoom
            : Self.steps.last { $0 < zoom - 0.001 } ?? 1
    }

    mutating func setDisplayed(_ value: Double) {
        displayedZoom = value
        zoom = max(value, 1)
    }

    mutating func beginPinch(at time: Double) {
        isPinching = true
        ignoresPinchRemainder = false
        fingerZoom = PinchZoom.fingerZoom(for: displayedZoom)
        _ = pinchDetector.update(timestamp: time, zoom: fingerZoom, phase: .began)
    }

    mutating func advancePinch(
        by magnification: Double, phase: PinchFlickDetector.Phase, at time: Double
    ) -> (displayedZoom: Double, flicked: Bool) {
        fingerZoom = min(Self.maximumZoom, max(Double.leastNormalMagnitude, fingerZoom * (1 + magnification)))
        let flicked = pinchDetector.update(timestamp: time, zoom: fingerZoom, phase: phase)
        return (PinchZoom.rubberBand(fingerZoom), flicked)
    }

    func shouldReturnToFit(flicked: Bool, ended: Bool) -> Bool { flicked || (ended && displayedZoom < 1) }

    mutating func endPinch() { isPinching = false }

    mutating func ignoreRemainingPinch() { ignoresPinchRemainder = true }

    mutating func interruptPinch() {
        if isPinching { ignoreRemainingPinch() }
    }

    mutating func replaceDocument() {
        displayedZoom = zoom
        interruptPinch()
        endPinch()
    }
}
