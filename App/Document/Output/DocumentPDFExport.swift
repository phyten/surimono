import Foundation
import Observation
import PDFKit
import SurimonoCore
import SurimonoFormats
import SurimonoRendering

/// Holds the PDF chosen for the save panel and the originals that must remain protected even after a window closes.
@MainActor @Observable
final class DocumentPDFExport {
    enum PendingPDF {
        case reading(Data)
        case sheets(PDFDocument)

        @MainActor func bytes() throws -> Data {
            switch self {
            case .reading(let bytes): return bytes
            case .sheets(let document):
                guard let data = document.dataRepresentation() else { throw CocoaError(.fileWriteUnknown) }
                return data
            }
        }
    }

    var pending: PendingPDF?
    @ObservationIgnored private(set) var protectedAtPreparation: [URL] = []
    @ObservationIgnored private(set) var lifetime = 0
    @ObservationIgnored private(set) var sourceVersion = 0
    @ObservationIgnored private var readingPreparations = 0

    var isPreparingReadingOutput: Bool { readingPreparations > 0 }

    func endLifetime() { lifetime += 1 }
    func invalidateSource() { sourceVersion += 1 }
    func beginReadingPreparation() { readingPreparations += 1 }
    func endReadingPreparation() { readingPreparations -= 1 }

    func freeze(_ pdf: PendingPDF, protecting originals: @autoclosure () -> [URL]) {
        pending = pdf
        protectedAtPreparation = originals()
    }

    func clearSelection() {
        pending = nil
        protectedAtPreparation = []
    }

    func write(_ selected: PendingPDF, to destination: URL, alsoProtecting openSources: [URL]) throws {
        guard Self.canExport(to: destination, sourceURLs: openSources + protectedAtPreparation) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        try selected.bytes().write(to: destination, options: .atomic)
    }

    static func canExport(to destination: URL, sourceURLs: [URL]) -> Bool {
        let destination = destination.resolvingSymlinksInPath().standardizedFileURL
        let destinationID = try? destination.resourceValues(forKeys: [.fileResourceIdentifierKey])
            .fileResourceIdentifier
        return !sourceURLs.contains { source in
            if source.resolvingSymlinksInPath().standardizedFileURL == destination { return true }
            // File identity also catches alternate casing and hard links on the same volume.
            guard let destinationID = destinationID as? NSObject,
                let sourceID = try? source.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
            else { return false }
            return destinationID.isEqual(sourceID)
        }
    }

    /// Only this operation's render inputs: no owner/window is captured during an async export.
    @MainActor struct ReadingInput {
        enum Source {
            case binder(BinderModel)
            case imageBundle(ImageBundleModel)
            case document(DocumentSource)
        }

        let current: PreparedRender
        let usesCurrent: Bool
        let source: Source
        let settings: RenderSettings
        let readingSettings: RenderSettings
        let format: DocumentFormat
        let themeFormat: DocumentFormat?
        let fileURL: URL?
        let initialEntries: [OutlineEntry]
        let initialHeadings: [DocumentHeading]
        let initialTitle: String?
        let includesSourceContents: Bool
        let fallbackTitle: String

        func produce() async throws -> Data {
            try Task.checkCancellation()
            let prepared: PreparedRender
            var entries = initialEntries
            var headings = initialHeadings
            var htmlTitle = initialTitle
            if usesCurrent {
                prepared = current
            } else {
                // Tray notes, ranges and slide selections must never enter a reading copy.
                let input: DocumentSource
                switch source {
                case .binder(let binder): input = try await binder.source()
                case .imageBundle(let bundle): input = try await bundle.source()
                case .document(let single): input = single
                }
                prepared = try await DocumentRenderer().prepare(input, settings: readingSettings)
                if case .document = source, input.format.isWebRendered {
                    let structure = await ReadingPDFExporter.outline(
                        of: input, in: prepared.logicalDocument, proof: settings.finish.proof,
                        includesSourceContents: includesSourceContents, facts: prepared.facts,
                        orgReading: settings.orgReading, reading: settings.readingSettings)
                    entries = structure.entries
                    headings = structure.headings
                    htmlTitle = structure.title
                }
            }
            try Task.checkCancellation()
            let document = prepared.viewDocument
            let candidates = [
                prepared.facts?.title, htmlTitle,
                format == .pdf
                    ? document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String : nil,
                prepared.facts?.headings.first?.text, entries.first?.title,
            ]
            let metadataTitle =
                candidates.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? fallbackTitle
            return try await ReadingPDFExporter.data(
                from: document, entries: entries, title: metadataTitle, preservesOutline: format == .pdf,
                headings: headings, sourceURL: fileURL,
                furniture: themeFormat == .latex ? prepared.viewFurniture : [:])
        }
    }
}
