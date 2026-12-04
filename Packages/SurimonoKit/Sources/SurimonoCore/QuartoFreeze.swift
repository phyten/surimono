import CryptoKit
import Foundation

/// Imports static Quarto HTML-format execution results, not an executable Quarto project.
package struct QuartoFreeze {
    private let root: URL
    private let name: String
    package let markdown: String

    private struct Record: Decodable {
        struct Result: Decodable {
            let markdown: String
            let preserve: [String: String]?
        }
        let hash: String
        let result: Result
    }

    package static func load(
        document: URL?, original: String, access: LocalResourceAccess?,
        onDenied: (URL) -> Void
    ) -> Self? {
        guard let document, document.isFileURL else { return nil }
        let root = document.deletingLastPathComponent()
        let name = document.deletingPathExtension().lastPathComponent
        let file = root.appending(path: "_freeze").appending(path: name).appending(path: "execute-results/html.json")
        guard ConfinedFile.isRegularFile(file, withinAny: [root]) else { return nil }
        guard access?.permits(file) != false else {
            onDenied(file)
            return nil
        }
        guard let canonicalRoot = try? ConfinedFile.canonicalPath(root),
            let bytes = try? ConfinedFile.readPermitted(
                file, within: canonicalRoot, maximumSize: 12 << 20,
                permitsOpenedFile: { access?.permits($0) != false }),
            let record = try? JSONDecoder().decode(Record.self, from: bytes),
            // Quarto substitutes these engine HTML/widget placeholders later. Do not replay them.
            record.result.preserve?.isEmpty != false,
            !record.result.markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        // Quarto uses the normalized source's MD5 as a cache identity, not an authenticity check.
        let digest = Insecure.MD5.hash(data: Data(TextDecoding.normalizeNewlines(original).utf8))
        let hash = digest.map { String(format: "%02x", $0) }.joined()
        guard record.hash.lowercased() == hash else { return nil }
        return Self(
            root: URL(fileURLWithPath: canonicalRoot, isDirectory: true), name: name, markdown: record.result.markdown)
    }

    package func staticMarkup(
        _ fragment: HTMLFragment, access: LocalResourceAccess?, onDenied: (URL) -> Void,
        maximumEmbeddedBytes: Int = 8 << 20
    ) -> HTMLFragment? {
        var images = PreviewImages(directory: root, preservesLocalSVGReferences: true)
        var encodedImages: [String: String] = [:]
        var remainingEmbeddedBytes = maximumEmbeddedBytes
        var omittedFigures: [ReadingDiagnostic] = []
        func recordOmission(_ name: String, denied: URL? = nil) {
            let label = String(name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.prefix(140))
            let issue = ReadingDiagnostic.quartoFigureOmitted(label, denied: denied)
            guard !label.isEmpty, omittedFigures.count < 32, !omittedFigures.contains(issue) else { return }
            omittedFigures.append(issue)
        }
        var result = fragment
        guard
            let sanitized = try? PreviewMarkup.clean(
                fragment.body, preservesPageBreakSyntax: true,
                imageSource: { raw in
                    // Frozen figures were originally named <document>_files/figure-html/… before Quarto moved them.
                    let reference = HTMLScanner.decodingEntities(raw)
                    guard reference.utf8.count <= 4096, let parts = URLComponents(string: reference),
                        parts.scheme == nil, parts.host == nil, parts.query == nil, parts.fragment == nil,
                        !parts.path.hasPrefix("/"), !parts.path.contains("\\"), !parts.path.contains("\0"),
                        !parts.path.isEmpty, !parts.path.split(separator: "/").contains("..")
                    else { return nil }
                    let segments = parts.path.split(separator: "/").map(String.init)
                    let cached = segments.first == name + "_files" && segments.dropFirst().first == "figure-html"
                    let local = cached ? ["_freeze", name] + segments.dropFirst() : segments
                    let path = local.joined(separator: "/")
                    let file = root.appending(path: path)
                    let filename = file.lastPathComponent
                    guard LocalResourceAccess.contains(file, in: root) else {
                        recordOmission(filename)
                        return nil
                    }
                    guard access?.permits(file) != false else {
                        onDenied(file)
                        recordOmission(filename, denied: file)
                        return nil
                    }
                    var relative = URLComponents()
                    relative.path = path
                    guard
                        let image = images.source(
                            relative.percentEncodedPath, permitsOpenedFile: { access?.permits($0) != false }),
                        image.hasPrefix("cid:"),
                        let attachment = images.attachments[String(image.dropFirst(4))],
                        let mime = attachment.type.preferredMIMEType
                    else {
                        recordOmission(filename)
                        return nil
                    }
                    let prefix = "data:\(mime);base64,"
                    let size = prefix.utf8.count + ((attachment.data.count + 2) / 3) * 4
                    // Apply the budget to every appearance, not just distinct attachments.
                    guard size <= remainingEmbeddedBytes else {
                        recordOmission(filename)
                        return nil
                    }
                    remainingEmbeddedBytes -= size
                    if let existing = encodedImages[image] { return existing }
                    let encoded = prefix + attachment.data.base64EncodedString()
                    encodedImages[image] = encoded
                    return encoded
                }), !sanitized.isEmpty
        else { return nil }
        result.readingDiagnostics += omittedFigures
        // Restore only bundled formula fonts, never any style sheet authored in the cached Markdown.
        let fonts = MathRenderer.fontFaces(for: sanitized)
        result.body = sanitized + (fonts.isEmpty ? "" : "<style>\n\(fonts)\n</style>\n")
        if let lead = result.proposedLeadContents {
            guard let safeLead = try? PreviewMarkup.clean(lead.html, imageSource: { _ in nil }) else { return nil }
            result.proposedLeadContents = .init(depth: lead.depth, html: safeLead)
        }
        return result
    }
}
