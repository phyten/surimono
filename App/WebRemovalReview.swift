import Foundation
import SurimonoCore
import SurimonoRendering
import SwiftUI

@MainActor
@Observable
final class WebRemovalReviewSession {
    struct Geometry: Decodable, Equatable {
        struct Rectangle: Decodable, Equatable {
            let x: Double, y: Double, w: Double, h: Double
        }
        let viewport: Double
        let rects: [Rectangle]
    }

    private(set) var report: HTMLRemovalReview?
    private(set) var geometry: Geometry?
    private(set) var failed = false
    @ObservationIgnored private var lastSettings: RenderSettings?
    @ObservationIgnored private var lastURL: URL?

    func clear() {
        report = nil
        geometry = nil
        failed = false
        lastSettings = nil
        lastURL = nil
    }

    func run(model: DocumentViewModel, settings: RenderSettings) async {
        let url = model.fileURL
        let keepsRows =
            url == lastURL
            && lastSettings.map { old in
                // The same Smart Removal candidates keep the same IDs as one is kept or removed.
                var before = old
                before.smartRemoval?.keptIDs = settings.smartRemoval?.keptIDs ?? []
                return before == settings
            } ?? false
        if !keepsRows { report = nil }
        geometry = nil
        failed = false
        lastSettings = settings
        lastURL = url
        guard let url else { return }
        let marker = UUID()
        let attribute = HTMLRemovalReviewScript.attribute(marker)
        let web = model.web
        defer { web.clearRemovalGeometry(marker: attribute) }
        do {
            guard case .captured(let snapshot) = await web.snapshot(reviewMarker: marker) else {
                if !Task.isCancelled { failed = true }
                return
            }
            try Task.checkCancellation()
            let source = model.withFolderAccess(.liveSnapshot(snapshot.html, of: url))
            let prepared = try await model.renderer.reviewHTMLRemoval(source, settings: settings, marker: marker)
            let slots = prepared.removedSlots
            var delivered = false
            // Poll only while the panel is visible. Reading geometry lets scroll, zoom and resize keep the overlay
            // attached to the actual WebKit elements without installing anything on the live page.
            repeat {
                let value = try await web.removalGeometry(marker: attribute, slots: slots)
                try Task.checkCancellation()
                guard let value else {
                    report = nil
                    geometry = nil
                    failed = true
                    return
                }
                if !delivered {
                    report = prepared
                    delivered = true
                }
                if geometry != value { geometry = value }
                try await Task.sleep(for: .milliseconds(slots.isEmpty ? 450 : 140))
            } while !Task.isCancelled
        } catch {
            if !Task.isCancelled {
                report = nil
                geometry = nil
                failed = true
            }
        }
    }
}

struct WebRemovalMask: View {
    let review: WebRemovalReviewSession

    var body: some View {
        let geometry = review.geometry
        Canvas { context, size in
            guard let geometry, geometry.viewport > 0 else { return }
            let ratio = size.width / geometry.viewport
            for rect in geometry.rects {
                let box = CGRect(x: rect.x * ratio, y: rect.y * ratio, width: rect.w * ratio, height: rect.h * ratio)
                let path = Path(roundedRect: box, cornerRadius: 3)
                context.fill(path, with: .color(.gray.opacity(0.34)))
                context.stroke(
                    path, with: .color(.gray.opacity(0.85)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct WebRemovalReviewPanel: View {
    let model: DocumentViewModel
    let review: WebRemovalReviewSession
    @State private var refresh = 0

    private var settings: RenderSettings? { model.webRemovalReviewSettings }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Review Removed Parts").font(.headline)
                Spacer()
                PanelIconButton("xmark", label: "Close") { model.endWebRemovalReview() }
                    .foregroundStyle(PrintPalette.ink2)
            }
            Picker(
                "Cleanup Preview",
                selection: model.controlBinding(get: \.selectedCleanupPresetID, set: { $0.choosePreset($1) })
            ) {
                ForEach(model.library.presets) { preset in
                    Text(verbatim: preset.displayName(language: model.language)).tag(preset.id)
                }
            }
            .controlSize(.small)
            if review.failed {
                Text("Could not review this page, or it changed during review. The web page was not changed.")
                    .font(.callout).foregroundStyle(PrintPalette.ink2)
                Button("Review Again") { refresh += 1 }
            } else if let report = review.report {
                Text(String(format: String(localized: "%lld regions hidden by cleanup"), report.removedSlots.count))
                    .font(.subheadline.weight(.semibold))
                ViewThatFits(in: .vertical) {
                    rows(report.candidates)
                    ScrollView { rows(report.candidates) }
                }
                Text(
                    "This previews cleanup only. External resources and the page’s own print styles may change the paper result."
                )
                .font(.caption).foregroundStyle(PrintPalette.ink2).fixedSize(horizontal: false, vertical: true)
            } else {
                ProgressView().controlSize(.small)
                    .accessibilityLabel("Reviewing Removed Parts")
            }
            HStack {
                Toggle(
                    "Smart Removal (Beta)",
                    isOn: model.controlBinding(get: \.isSmartRemovalEnabled, set: { $0.setSmartRemoval(enabled: $1) })
                )
                .toggleStyle(.checkbox)
            }
            HStack {
                Spacer()
                Button("Done") { model.endWebRemovalReview() }
                Button("Apply and Open Paper") { model.openReviewedPaper() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(12)
        .frame(width: 340)
        .paperOverlayBackground(.panel, tintOpacity: 0.985)
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        .onChange(of: settings) { refresh += 1 }
        .task(id: refresh) {
            if let settings { await review.run(model: model, settings: settings) }
        }
        .onDisappear { review.clear() }
        .accessibilityIdentifier("web-removal-review.panel")
    }

    private func rows(_ candidates: [SmartRemovalCandidate]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(candidates) { candidate in
                CandidateRow(
                    candidate: candidate, isKept: model.smartRemovalKeptIDs.contains(candidate.id),
                    toggle: { model.toggleKeep(candidate.id) })
                Rectangle().fill(PrintPalette.line).frame(height: DisplayAccessibility.hairline)
            }
        }
    }
}
