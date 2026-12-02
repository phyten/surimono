import AppKit
import PDFKit
import SurimonoCore
import SurimonoRendering
import UniformTypeIdentifiers

enum ReadingExportKind: Equatable {
    case png, html, htmlText, richText, share

    var needsTheme: Bool { self == .html || self == .htmlText || self == .richText }
}

extension DocumentViewModel {
    func cancelAdditionalExport() {
        clearSharedExport()
        additionalExportTask?.cancel()
        exportPanel?.cancel(nil)
    }

    func clearSharedExport() {
        sourceSharePicker?.picker.close()
        sourceSharePicker = nil
        readingShare?.cancel()
        readingShare = nil
    }

    func canExportReading(_ kind: ReadingExportKind) -> Bool {
        additionalExportTask == nil && canRequestReadingOutput
            && (!kind.needsTheme || (format.usesPrintTheme && binder == nil && imageBundle == nil))
    }

    func exportReading(_ kind: ReadingExportKind) {
        guard canExportReading(kind),
            !deferUntilWebIsCaptured(.additional(kind)), !deferUntilReviewEnds(.additional(kind)),
            !deferUntilSourceIsChecked(.additional(kind))
        else { return }
        guard isUpToDate else {
            guard error == nil else { return }
            outputAfterReview = .additional(kind)
            if !isRendering { render() }
            return
        }
        if kind == .share {
            // A capture, review or layout may have deferred this command while the key window changed.
            guard ShortcutDispatcher.shared.documentForMenuCommand === self,
                let view = window?.contentView, let share = makeReadingShare()
            else { return }
            clearSharedExport()
            readingShare = share
            share.makePicker().show(inDocumentView: view)
            return
        }
        let id = UUID()
        readingAdditionalCommandID = id
        additionalExportTask = Task { [weak self] in
            guard let self, readingAdditionalCommandID == id else { return }
            defer {
                if readingAdditionalCommandID == id {
                    readingAdditionalCommandID = nil
                    additionalExportTask = nil
                }
            }
            _ = await performReadingExport(kind, pasteboard: kind == .richText || kind == .htmlText ? .general : nil)
        }
    }

    /// The panel-free entry point is also used by DEBUG verification. Only the interactive copy command writes
    /// to the general pasteboard. File exports need no board.
    @discardableResult
    func performReadingExport(
        _ kind: ReadingExportKind, destination: URL? = nil, dpi: Double? = nil,
        pasteboard: NSPasteboard? = nil,
        rasterizePNG: (Data, Int, Double) async throws -> Data = { bytes, index, dpi in
            try await PageImageExporter.png(document: bytes, page: index, dpi: dpi)
        }
    ) async -> Bool {
        guard kind != .share, !Task.isCancelled, !isExporting, readingAdditionalOperation == nil else { return false }
        let id = UUID()
        readingAdditionalOperation = (id, false)
        defer {
            if let operation = readingAdditionalOperation, operation.id == id {
                readingAdditionalOperation = nil
                if operation.ownsOutput {
                    exportPanel = nil
                    endReadingExport()
                }
            }
        }
        let initialSources = protectedSourceURLs
        let metadataTitle: String
        if kind.needsTheme {
            guard let title = await beginThemedExport() else { return false }
            metadataTitle = title
        } else {
            guard await beginReadingPDFExport() else { return false }
            metadataTitle = ""
        }
        guard readingAdditionalOperation?.id == id else { return false }
        readingAdditionalOperation = (id, true)
        let revision = readingExportRevision
        let originalSources = initialSources + exportingSourceURLs + protectedSourceURLs
        let name = String(readingExportName.dropLast(4))
        func checkCurrent() async throws {
            await waitForSourceCheck(revision)
            guard readingAdditionalOperation?.id == id, acceptsReadingExport(revision) else {
                throw CancellationError()
            }
        }
        do {
            if kind == .png {
                guard case .reading(let bytes) = pendingPDF, let document = PDFDocument(data: bytes) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                let folderMode = destination != nil || document.pageCount > 1
                let choice: (URL, Double)?
                if let destination {
                    choice = (destination, dpi ?? Double(preferences.exportImageDPI))
                } else {
                    choice = await imageDestination(name: name, folder: folderMode)
                }
                guard let (target, requestedDPI) = choice else { return false }
                try await checkCurrent()
                let selectedTargetSources = originalSources + protectedSourceURLs
                var effective = requestedDPI
                for index in 0..<document.pageCount {
                    guard let page = document.page(at: index) else { throw CocoaError(.fileReadCorruptFile) }
                    effective = min(
                        effective,
                        PageImageExporter.effectiveDPI(
                            size: page.bounds(for: .cropBox).size,
                            dpi: requestedDPI))
                }
                guard effective > 0 else { throw CocoaError(.fileWriteInvalidFileName) }
                let access = target.startAccessingSecurityScopedResource()
                defer { if access { target.stopAccessingSecurityScopedResource() } }
                guard Self.canExport(to: target, sourceURLs: selectedTargetSources) else {
                    throw CocoaError(.fileWriteNoPermission)
                }
                if folderMode {
                    _ = try await ExportFiles.publishPNGFolder(
                        in: target, name: name,
                        canPublish: { Self.canExport(to: $0, sourceURLs: selectedTargetSources + protectedSourceURLs) },
                        populate: { stage in
                            for index in 0..<document.pageCount {
                                try await checkCurrent()
                                let png = try await rasterizePNG(bytes, index, effective)
                                try await checkCurrent()
                                try stage(ExportFiles.pageName(name, index: index, count: document.pageCount), png)
                            }
                            try await checkCurrent()
                        })
                } else {
                    try await checkCurrent()
                    let png = try await rasterizePNG(bytes, 0, effective)
                    try await checkCurrent()
                    guard Self.canExport(to: target, sourceURLs: selectedTargetSources + protectedSourceURLs) else {
                        throw CocoaError(.fileWriteNoPermission)
                    }
                    try png.write(to: target, options: .atomic)
                }
                if effective < requestedDPI {
                    showToast(
                        Toast(
                            systemImage: "info.circle",
                            title: String(localized: "Resolution was reduced for this export.")))
                }
                return true
            }
            guard let settings = renderSettings(in: .view) else { return false }
            let source = withFolderAccess(
                DocumentSource(data: data, fileURL: fileURL, format: format).named(sourceFileName))
            if kind == .richText {
                let rich = try await HTMLExporter.richText(source: source, settings: settings, title: metadataTitle)
                try await checkCurrent()
                if let destination {
                    try writeRichText(rich, to: destination, name: name, originalSources: originalSources)
                } else {
                    guard let pasteboard else { return false }
                    try rich.write(to: pasteboard)
                    showToast(Toast(systemImage: "checkmark", title: String(localized: "Copied")))
                }
                return true
            }
            let html = try await HTMLExporter.html(
                source: source, settings: settings, title: metadataTitle)
            try await checkCurrent()
            if kind == .html {
                let sourcesBeforePanel = protectedSourceURLs
                let target: URL?
                if let destination { target = destination } else { target = await htmlDestination(name: name) }
                guard let target else { return false }
                try await checkCurrent()
                let protected = originalSources + sourcesBeforePanel + protectedSourceURLs
                guard Self.canExport(to: target, sourceURLs: protected) else {
                    throw CocoaError(.fileWriteNoPermission)
                }
                let access = target.startAccessingSecurityScopedResource()
                defer { if access { target.stopAccessingSecurityScopedResource() } }
                try Data(html.utf8).write(to: target, options: .atomic)
            } else {
                guard let pasteboard else { return false }
                pasteboard.clearContents()
                guard pasteboard.setString(html, forType: .string) else { throw CocoaError(.fileWriteUnknown) }
                showToast(Toast(systemImage: "checkmark", title: String(localized: "Copied")))
            }
            return true
        } catch is CancellationError {
            return false
        } catch {
            guard !Task.isCancelled, readingAdditionalOperation?.id == id else { return false }
            outputError = String(localized: "The document could not be exported.") + "\n" + error.localizedDescription
            return false
        }
    }

    private func writeRichText(
        _ export: RichTextExport, to folder: URL, name: String, originalSources: [URL]
    ) throws {
        let fm = FileManager.default
        guard try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw CocoaError(.fileNoSuchFile)
        }
        let base = folder.appendingPathComponent(name)
        let package = base.appendingPathExtension("rtfd")
        let files = [base.appendingPathExtension("rtf"), base.appendingPathExtension("html"), package]
        let protected = protectedSourceURLs + originalSources
        guard files.allSatisfy({ Self.canExport(to: $0, sourceURLs: protected) }) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        // Stage the package privately. Moving into place and exclusive file writes never replace an existing export.
        let stage = folder.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: stage) }
        let staged = stage.appendingPathComponent(package.lastPathComponent)
        try export.rtfd.write(to: staged, options: .atomic, originalContentsURL: nil)
        var created = [URL]()
        do {
            try export.rtf.write(to: files[0], options: .withoutOverwriting)
            created.append(files[0])
            try Data(export.html.utf8).write(to: files[1], options: .withoutOverwriting)
            created.append(files[1])
            try fm.moveItem(at: staged, to: package)
        } catch {
            for file in created { try? fm.removeItem(at: file) }
            throw error
        }
    }

    private func imageDestination(name: String, folder: Bool) async -> (URL, Double)? {
        guard let window else { return nil }
        let panel: NSSavePanel
        if folder {
            let open = NSOpenPanel()
            open.canChooseDirectories = true
            open.canChooseFiles = false
            open.allowsMultipleSelection = false
            open.canCreateDirectories = true
            open.isAccessoryViewDisclosed = true
            panel = open
        } else {
            panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = name + ".png"
        }
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.addItems(withTitles: ["72 dpi", "144 dpi", "300 dpi"])
        popup.selectItem(at: [72, 144, 300].firstIndex(of: preferences.exportImageDPI) ?? 1)
        popup.setAccessibilityLabel(String(localized: "Resolution"))
        let accessory = NSStackView(views: [NSTextField(labelWithString: String(localized: "Resolution")), popup])
        accessory.orientation = .horizontal
        accessory.spacing = 8
        popup.sizeToFit()
        accessory.setFrameSize(accessory.fittingSize)
        panel.accessoryView = accessory
        exportPanel = panel
        let response = await panel.beginSheetModal(for: window)
        guard response == .OK, let url = panel.url, !Task.isCancelled else { return nil }
        let dpi = [72, 144, 300][max(0, popup.indexOfSelectedItem)]
        preferences.exportImageDPI = dpi
        return (url, Double(dpi))
    }

    private func htmlDestination(name: String) async -> URL? {
        guard let window else { return nil }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = name + ".html"
        exportPanel = panel
        return await panel.beginSheetModal(for: window) == .OK ? panel.url : nil
    }
}
