import SurimonoCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Drag and drop

struct DockedMoreFrame: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        value = nextValue() ?? value
    }
}

struct BandChipFrames: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]

    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

enum BandEditorDrop {
    /// The lock occupies a place in the flow, but inserts before and after it both land before Print.
    struct Slots {
        let frames: [CGRect]
        let lockIndex: Int?

        init(zone: BandZoneID, session: BandArrangementEditorSession) {
            var frames = session.chipFrames[zone, default: []]
            let entries = session.arrangement[zone]
            if zone == .topRight, let lock = session.dockedMoreFrame, frames.count == entries.count,
                let last = entries.lastIndex(where: { $0.item != nil }), entries[last] == .part(.print)
            {
                frames.insert(lock, at: last)
                lockIndex = last
            } else {
                lockIndex = nil
            }
            self.frames = frames
        }

        func index(at point: CGPoint) -> Int {
            let slot = BandEditorDrop.insertionIndex(at: point, frames: frames)
            if let lockIndex, slot > lockIndex { return slot - 1 }
            return slot
        }

        func marker(at index: Int, pointerY: CGFloat? = nil) -> CGRect? {
            let slot = lockIndex.map { index > $0 ? index + 1 : index } ?? index
            return BandEditorDrop.marker(at: slot, frames: frames, pointerY: pointerY)
        }
    }

    /// All coordinates except the chip frames are in the scroll view's named space.
    static func placement(at point: CGPoint, in session: BandArrangementEditorSession) -> (
        target: BandEditorDropTarget, marker: CGRect?
    ) {
        let frames = session.layoutFrames
        for (band, left, right): (String, BandZoneID, BandZoneID) in [
            ("topBand", .topLeft, .topRight), ("bottomBand", .bottomLeft, .bottomRight),
        ] {
            guard session.zones.contains(left), let bounds = frames[band], bounds.contains(point) else { continue }
            // The zones can be side by side or stacked. Give their padding, fixed controls and gutter
            // to the nearest zone, including the space after the last chip on a wrapped line.
            let leftDistance = distance(to: frames[left.rawValue], from: point)
            let rightDistance = distance(to: frames[right.rawValue], from: point)
            let zone = leftDistance <= rightDistance ? left : right
            let count = session.arrangement[zone].count
            guard let rect = frames[zone.rawValue], let chips = session.chipFrames[zone], chips.count == count else {
                return (.zone(zone, index: count), nil)
            }
            let local = CGPoint(x: point.x - rect.minX, y: point.y - rect.minY)
            let slots = Slots(zone: zone, session: session)
            let index = slots.index(at: local)
            return (.zone(zone, index: index), slots.marker(at: index, pointerY: local.y))
        }
        return (frames["palette"]?.contains(point) == true ? .unused : .outside, nil)
    }

    private static func distance(to rect: CGRect?, from point: CGPoint) -> CGFloat {
        guard let rect else { return .infinity }
        return hypot(max(rect.minX - point.x, point.x - rect.maxX, 0), max(rect.minY - point.y, point.y - rect.maxY, 0))
    }

    /// Only this app can read the payload: dragged onto another app, a chip carries nothing.
    static func provider(_ payload: BandEditorPayload) -> NSItemProvider {
        let provider = NSItemProvider()
        let data = Data(payload.string.utf8)
        provider.registerDataRepresentation(
            forTypeIdentifier: UTType.utf8PlainText.identifier, visibility: .ownProcess
        ) { completion in
            completion(data, nil)
            return nil
        }
        return provider
    }

    /// The entry a drop at `point` goes before: the first chip on the pointer's line whose middle is past the
    /// pointer, or the end of that line. Frames are the zone's chips in order, in the zone's coordinates.
    static func insertionIndex(at point: CGPoint, frames: [CGRect]) -> Int {
        let nearest = frames.min { abs($0.midY - point.y) < abs($1.midY - point.y) }
        guard let nearest else { return frames.count }
        let line = frames.indices.filter { abs(frames[$0].midY - nearest.midY) < 1 }
        if let before = line.first(where: { frames[$0].midX > point.x }) { return before }
        return (line.last ?? frames.count - 1) + 1
    }

    /// Where the insertion marker stands for a drop before `index`, between two chips or after the last one.
    static func marker(at index: Int, frames: [CGRect], pointerY: CGFloat? = nil) -> CGRect? {
        guard !frames.isEmpty, (0...frames.count).contains(index) else { return nil }
        let half = MiniatureMetrics.chipSpacing / 2
        let before = index < frames.count ? frames[index] : nil
        let after = index > 0 ? frames[index - 1] : nil
        // A wrap has two visual positions for the same index. Stay on the line the pointer is over.
        if let before {
            if let after, let pointerY, abs(after.midY - pointerY) < abs(before.midY - pointerY) {
                return CGRect(x: after.maxX + half - 1.25, y: after.minY, width: 2.5, height: after.height)
            }
            return CGRect(x: before.minX - half - 1.25, y: before.minY, width: 2.5, height: before.height)
        }
        return after.map { CGRect(x: $0.maxX + half - 1.25, y: $0.minY, width: 2.5, height: $0.height) }
    }

    /// Reads the one payload of a drop and hands it to the session; nothing else is accepted.
    static func perform(
        _ providers: [NSItemProvider], at point: CGPoint, in session: BandArrangementEditorSession,
        completion: (@MainActor @Sendable (Bool) -> Void)? = nil
    ) -> Bool {
        let target = placement(at: point, in: session).target
        guard session.proposal(for: target) != .forbidden else {
            session.dropTarget = nil
            return false
        }
        guard providers.count == 1, let provider = providers.first else { return session.refuseDrop() }
        provider.loadDataRepresentation(forTypeIdentifier: UTType.utf8PlainText.identifier) { data, _ in
            let text = data.flatMap { String(data: $0, encoding: .utf8) }
            Task { @MainActor in
                guard let text, let payload = BandEditorPayload(string: text) else {
                    session.refuseDrop()
                    completion?(false)
                    return
                }
                let placed = session.drop(payload, on: target)
                completion?(placed)
            }
        }
        return true
    }
}

struct BandEditorDropDelegate: DropDelegate {
    let session: BandArrangementEditorSession

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.utf8PlainText]) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let (target, marker) = BandEditorDrop.placement(at: info.location, in: session)
        if session.dropMarker != marker { session.dropMarker = marker }
        if session.dropTarget != target { session.dropTarget = target }
        return DropProposal(operation: session.proposal(for: target))
    }

    func dropExited(info: DropInfo) {
        session.dropTarget = nil
    }

    func performDrop(info: DropInfo) -> Bool {
        BandEditorDrop.perform(info.itemProviders(for: [.utf8PlainText]), at: info.location, in: session)
    }
}
