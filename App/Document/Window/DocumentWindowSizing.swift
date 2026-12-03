import AppKit
import Observation
import SurimonoCore

/// Live inputs are read where needed; neither this context nor the window is retained by sizing.
@MainActor
protocol DocumentWindowSizingContext: AnyObject {
    var window: NSWindow? { get }
    var mode: ViewerMode { get }
    var paperUnitSize: CGSize? { get }
    var menuArrangement: MenuArrangement { get }
    var bandVisibility: BandVisibility { get }
    var sideInset: CGFloat { get }
    var isWebPresentation: Bool { get }
    var windowSizingSlideSize: CGSize? { get }
    var isWindowSizingDropActive: Bool { get }

    func applyWebShape(animate: Bool)
    func applyWindowSpacesAfterUpdate()
    func finishWindowSizingReturn()
    func recordManualWindowResize()
}

/// Owns the geometry that lasts across hover, stage transitions and full screen for one document window.
@MainActor @Observable
final class DocumentWindowSizing {
    /// The room bands that show on pointing have made for themselves: the window grew by it around the paper.
    private(set) var revealedBandRoom = BandRoom()
    /// Whether bands that show on pointing are out, which they can be without any room: at the top of the screen they
    /// lie over the paper.
    @ObservationIgnored private var areHoverBandsShown = false
    /// The bands hid while the reader was resizing the window; their room goes when the resize ends.
    @ObservationIgnored private var pendsBandRoomRelease = false
    /// From the start of entering full screen until it has been left: the frame is the system's then, so the view
    /// mode's sizing leaves it alone and catches up once the window is back.
    /// Observed: the top band takes its plain height while there are no traffic lights to line up with.
    private(set) var isInFullScreen = false
    /// The room of the bands in the frame the system gives back on leaving full screen.
    @ObservationIgnored private var fullScreenReturnRoom: BandRoom?
    /// The paper the window showed before full screen, remembered for the document in place of the screen's size.
    @ObservationIgnored private var paperSizeBeforeFullScreen: CGSize?
    /// Counts the attempts to enter full screen, so that a late check finds out whether it is still about its own.
    @ObservationIgnored private var fullScreenAttempt = 0
    @ObservationIgnored var restoredPaperSize: CGSize?
    /// The unbounded height comes back once the pages fit again.
    @ObservationIgnored private var heightBeforeScreenLimit: CGFloat?
    @ObservationIgnored var returnsToRestoredPaperSize = false
    @ObservationIgnored var stageBandRoom: BandRoom?
    @ObservationIgnored private(set) var hasSizedWindow = false

    func markSized() { hasSizedWindow = true }

    private func resetHoverBands() {
        revealedBandRoom = BandRoom()
        areHoverBandsShown = false
        pendsBandRoomRelease = false
    }

    func visibilityDidChange(_ context: any DocumentWindowSizingContext, from previous: BandVisibility) {
        let before = Self.bandRoom(
            of: context.menuArrangement, previous, revealed: revealedBandRoom, top: topBandHeight)
        resetHoverBands()
        bandRoomDidChange(context, from: before, animate: false)
    }

    func rememberStageBandRoom(_ context: any DocumentWindowSizingContext) {
        if stageBandRoom == nil { stageBandRoom = currentBandRoom(context) }
        resetHoverBands()
    }

    /// The room the bands take beside the paper.
    private func bandInset(_ context: any DocumentWindowSizingContext) -> CGFloat { currentBandRoom(context).total }

    func currentBandRoom(_ context: any DocumentWindowSizingContext) -> BandRoom {
        Self.bandRoom(
            of: context.menuArrangement, context.bandVisibility, revealed: revealedBandRoom, top: topBandHeight)
    }

    /// The top band's height: the title band's in a window, the plain band's in full screen, where the system shows the
    /// traffic lights elsewhere.
    var topBandHeight: CGFloat { isInFullScreen ? ViewerWindow.bandHeight : ViewerWindow.titleBandHeight }

    /// Bands that always show have room of their own. Bands that show on pointing take theirs only while they show, so
    /// that the window is the paper alone while they are hidden.
    private static func bandRoom(
        of arrangement: MenuArrangement, _ visibility: BandVisibility, revealed: BandRoom, top: CGFloat
    ) -> BandRoom {
        visibility == .always ? BandRoom.full(for: arrangement, top: top) : revealed
    }

    /// Bands that show on pointing came out or went away. Coming out, they take their room where the window can grow
    /// around the paper without moving it; where it cannot (at the top of the screen, in full screen, while the reader
    /// resizes), they lie over the paper's edges instead.
    func bandRevealDidChange(_ context: any DocumentWindowSizingContext, _ shown: Bool) {
        guard context.bandVisibility == .onHover, let window = context.window else { return }
        areHoverBandsShown = shown
        if shown {
            pendsBandRoomRelease = false
            // A band shown for a drag lies over the paper: growing the window under the pointer would move the place
            // the files are dropped on, and the window would shrink again once the drag is over.
            guard revealedBandRoom == BandRoom(), context.mode == .view, hasSizedWindow,
                !context.isWindowSizingDropActive
            else { return }
            let room = roomToGrow(window, wanted: BandRoom.full(for: context.menuArrangement), around: BandRoom())
            guard room != BandRoom() else { return }
            revealedBandRoom = room
            bandRoomDidChange(context, from: BandRoom(), animate: false)
        } else {
            guard revealedBandRoom != BandRoom() else { return }
            guard !window.inLiveResize else {
                pendsBandRoomRelease = true
                return
            }
            let previous = currentBandRoom(context)
            revealedBandRoom = BandRoom()
            bandRoomDidChange(context, from: previous, animate: false)
        }
    }

    /// Each band grows the window on its own edge where the screen has room beside the paper; the other lies over the
    /// paper. `existing` is the room the window already has, which is measured from the paper rather than the frame.
    private func roomToGrow(_ window: NSWindow, wanted: BandRoom, around existing: BandRoom) -> BandRoom {
        guard !isInFullScreen, !window.styleMask.contains(.fullScreen), !window.inLiveResize,
            let visible = (window.screen ?? NSScreen.main)?.visibleFrame
        else { return BandRoom() }
        let paperTop = window.frame.maxY - existing.top
        let paperBottom = window.frame.minY + existing.bottom
        return BandRoom(
            top: paperTop + wanted.top <= visible.maxY + 0.5 ? wanted.top : 0,
            bottom: paperBottom - wanted.bottom >= visible.minY - 0.5 ? wanted.bottom : 0)
    }

    func windowWillEnterFullScreen(_ context: any DocumentWindowSizingContext) {
        guard !isInFullScreen, let window = context.window else { return }
        paperSizeBeforeFullScreen = currentPaperSize(context)
        // A stage keeps its own frame, which the way back to reading reads as holding the stage's remembered room.
        fullScreenReturnRoom =
            context.mode == .view ? currentBandRoom(context) : stageBandRoom ?? currentBandRoom(context)
        isInFullScreen = true
        // In full screen the bands lie over the paper; the room they had stays in the frame the system gives back.
        revealedBandRoom = BandRoom()
        pendsBandRoomRelease = false
        // There is no notification for a failed attempt; a window still not in full screen a while later stayed out.
        // The check belongs to this attempt only: leaving and entering again starts another.
        fullScreenAttempt += 1
        let attempt = fullScreenAttempt
        Task { @MainActor [weak self, weak context, weak window] in
            try? await Task.sleep(for: .seconds(3))
            guard let self, let context, let window, attempt == fullScreenAttempt, isInFullScreen,
                !window.styleMask.contains(.fullScreen)
            else { return }
            windowDidExitFullScreen(context)
        }
    }

    /// The frame is the one from before full screen again: it takes the bands' room as they are now and the pages'
    /// shape, which may have changed meanwhile.
    func windowDidExitFullScreen(_ context: any DocumentWindowSizingContext) {
        context.applyWindowSpacesAfterUpdate()
        guard isInFullScreen else { return }
        fullScreenAttempt += 1
        isInFullScreen = false
        let room = fullScreenReturnRoom ?? currentBandRoom(context)
        fullScreenReturnRoom = nil
        paperSizeBeforeFullScreen = nil
        guard context.mode == .view else {
            // Back on a stage, the frame read on the way back to reading is this one.
            stageBandRoom = room
            return
        }
        stageBandRoom = nil
        if room != currentBandRoom(context) { bandRoomDidChange(context, from: room, animate: false) }
        if returnsToRestoredPaperSize {
            returnsToRestoredPaperSize = false
            applyRestoredPaperSize(context)
        } else {
            sizeWindowToPaper(context, keepHeight: true)
        }
        context.finishWindowSizingReturn()
    }

    /// The paper the window shows in the view mode. Before the first pages fit the window to the paper, its size is
    /// only where it opened, and remembering that would open the document that small next time.
    func currentPaperSize(_ context: any DocumentWindowSizingContext) -> CGSize? {
        if isInFullScreen { return paperSizeBeforeFullScreen }
        guard context.mode == .view, hasSizedWindow, let window = context.window else { return nil }
        let content = window.contentRect(forFrameRect: window.frame).size
        return CGSize(
            width: (content.width - context.sideInset).rounded(),
            height: (content.height - bandInset(context)).rounded())
    }

    /// Fits the window to the paper: the first time at a comfortable or remembered size, later keeping the height.
    /// `animate` defaults to animating the changes that keep the height.
    func sizeWindowToPaper(
        _ context: any DocumentWindowSizingContext,
        keepHeight: Bool = false, initialOnly: Bool = false, keepsRightEdge: Bool = false, animate: Bool? = nil
    ) {
        guard !initialOnly || !hasSizedWindow, !isInFullScreen else { return }
        guard context.mode == .view, let window = context.window, let unit = context.paperUnitSize else { return }
        guard hasSizedWindow else {
            hasSizedWindow = true
            if restoredPaperSize != nil {
                applyRestoredPaperSize(context)
            } else {
                ViewerWindow.setPaperSize(
                    ViewerWindow.initialPaperSize(unit: unit, on: window.screen, side: context.sideInset),
                    band: bandInset(context),
                    of: window,
                    animate: false, side: context.sideInset)
            }
            // A web page opens at the paper's size but reflows to any shape the reader gives the window.
            if context.isWebPresentation { context.applyWebShape(animate: false) }
            return
        }
        guard !context.isWebPresentation else { return context.applyWebShape(animate: true) }
        let height = ViewerWindow.paperHeight(of: window, band: bandInset(context))
        ViewerWindow.setPaperSize(
            paperSize(context, unit: unit, height: height, in: window), band: bandInset(context), of: window,
            animate: animate ?? keepHeight, keepsRightEdge: keepsRightEdge, side: context.sideInset)
    }

    /// The paper of the unit's shape at `height`. A window stopped at the screen's edge at full height would leave
    /// empty room above and below the paper, so the height gives way too.
    private func paperSize(
        _ context: any DocumentWindowSizingContext, unit: CGSize, height: CGFloat, in window: NSWindow
    ) -> CGSize {
        let wanted = heightBeforeScreenLimit ?? height
        let size = ViewerWindow.paperSize(
            unit: unit, height: wanted, on: window.screen, widthShare: 1, side: context.sideInset)
        heightBeforeScreenLimit = size.height < wanted - 1 ? wanted : nil
        return size
    }

    func applyRestoredPaperSize(_ context: any DocumentWindowSizingContext) {
        guard !isInFullScreen else {
            returnsToRestoredPaperSize = true
            return
        }
        guard let window = context.window, let unit = context.paperUnitSize, let size = restoredPaperSize else {
            return
        }
        // Keep the remembered height; the width follows the pages as they are now.
        ViewerWindow.setPaperSize(
            paperSize(context, unit: unit, height: size.height, in: window), band: bandInset(context), of: window,
            animate: false,
            side: context.sideInset)
    }

    func menuArrangementDidChange(_ context: any DocumentWindowSizingContext, from previous: MenuArrangement) {
        let before = Self.bandRoom(of: previous, context.bandVisibility, revealed: revealedBandRoom, top: topBandHeight)
        // Shown bands of the new arrangement take room where the screen has it beside the paper, as they do on showing,
        // also when the old ones had none.
        if context.bandVisibility == .onHover, areHoverBandsShown, context.mode == .view, let window = context.window {
            revealedBandRoom = roomToGrow(window, wanted: BandRoom.full(for: context.menuArrangement), around: before)
        }
        bandRoomDidChange(context, from: before, animate: true)
    }

    /// The paper keeps its size and place when the bands' room changes: the window grows or shrinks around it.
    func bandRoomDidChange(_ context: any DocumentWindowSizingContext, from previous: BandRoom, animate: Bool) {
        guard context.mode == .view, hasSizedWindow, !isInFullScreen, let window = context.window else { return }
        let room = currentBandRoom(context)
        let content = window.contentRect(forFrameRect: window.frame).size
        let paper = CGSize(width: content.width - context.sideInset, height: content.height - previous.total)
        ViewerWindow.setPaperSize(
            paper, band: room.total, of: window, animate: animate, side: context.sideInset,
            topGrowth: room.top - previous.top)
        // Only the resizing rule follows the new room: the live page keeps the size the reader gave it, even past the
        // share of the screen that a newly shaped window takes.
        guard context.isWebPresentation else { return }
        if let slideSize = context.windowSizingSlideSize {
            ViewerWindow.lockAspectRatio(of: window, unit: slideSize, band: bandInset(context))
        } else {
            ViewerWindow.unlockAspectRatio(of: window)
        }
    }

    /// The bands' narrowest width (`BandPlans.minimumWidth`). A window narrower than it grows to it after SwiftUI's
    /// update, as one of the app's own resizes, so nothing is saved for it; on a stage and in full screen it waits
    /// until reading resumes, when the view mode reports the width again.
    func bandMinimumWidthDidChange(
        _ context: any DocumentWindowSizingContext, _ width: CGFloat, in window: NSWindow? = nil
    ) {
        guard let window = window ?? context.window else { return }
        ViewerWindow.setBandMinimumWidth(width, of: window)
        Task { @MainActor [weak self, weak context] in
            guard let context else { return }
            self?.fitWindowToBands(context)
        }
    }

    private func fitWindowToBands(_ context: any DocumentWindowSizingContext, attempt: Int = 0) {
        guard context.mode == .view, hasSizedWindow, !isInFullScreen, let window = context.window,
            !window.styleMask.contains(.fullScreen),
            !window.inLiveResize
        else { return }
        let content = window.contentRect(forFrameRect: window.frame).size
        guard content.width + 0.5 < ViewerWindow.bandMinimumWidth(of: window) else { return }
        // A stage's frame on its way back to reading would overwrite this one.
        guard !ViewerWindow.isResizingProgrammatically(window) else {
            guard attempt < 5 else { return }
            Task { @MainActor [weak self, weak context] in
                try? await Task.sleep(for: .milliseconds(300))
                guard let context else { return }
                self?.fitWindowToBands(context, attempt: attempt + 1)
            }
            return
        }
        ViewerWindow.setPaperSize(
            CGSize(width: content.width - context.sideInset, height: content.height - bandInset(context)),
            band: bandInset(context),
            of: window, animate: false, side: context.sideInset)
        // A live page keeps its free shape; only a slide deck keeps the slide's.
        guard context.isWebPresentation else { return }
        if let slideSize = context.windowSizingSlideSize {
            ViewerWindow.lockAspectRatio(of: window, unit: slideSize, band: bandInset(context))
        } else {
            ViewerWindow.unlockAspectRatio(of: window)
        }
    }

    func windowDidEndLiveResize(_ context: any DocumentWindowSizingContext) {
        defer {
            if pendsBandRoomRelease {
                pendsBandRoomRelease = false
                bandRevealDidChange(context, false)
            }
        }
        // The window size remembered is the paper's; the web page takes whatever size the reader likes.
        guard context.mode == .view, !context.isWebPresentation, !isInFullScreen, let window = context.window,
            !ViewerWindow.isResizingProgrammatically(window),
            let unit = context.paperUnitSize
        else { return }
        heightBeforeScreenLimit = nil
        // The aspect ratio can only approximate "paper plus fixed bands"; settle on the exact size for the width the
        // user chose.
        let width = window.contentRect(forFrameRect: window.frame).width - context.sideInset
        ViewerWindow.setPaperSize(
            CGSize(width: width, height: (width * unit.height / unit.width).rounded()), band: bandInset(context),
            of: window, animate: false, side: context.sideInset)
        context.recordManualWindowResize()
    }
}
