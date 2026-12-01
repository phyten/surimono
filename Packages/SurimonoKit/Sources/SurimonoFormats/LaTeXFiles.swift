import Foundation

extension LaTeXDocument {
    /// An imported chapter first sees its own siblings, then the enclosing inputs and the main document.
    var searchDirectories: [URL] {
        var seen = Set<URL>()
        return (inputChain.reversed().map { $0.deletingLastPathComponent() } + [directory].compactMap { $0 })
            .filter { seen.insert($0.standardizedFileURL).inserted }
    }

    func resourceSource(_ url: URL, relativeTo directory: URL) -> String {
        let root = directory.standardizedFileURL.pathComponents
        let path = url.standardizedFileURL.pathComponents
        let shared = zip(root, path).prefix(while: { $0 == $1 }).count
        let relative = Array(repeating: "..", count: root.count - shared) + path.dropFirst(shared)
        var parts = URLComponents()
        parts.path = relative.joined(separator: "/")
        return parts.percentEncodedPath
    }

    /// `unread` is the attempt the issue is about, when it says a named file could not be read. Each attempt is a
    /// failure of its own, whose id the note on the page carries; the issue's words are listed once.
    @discardableResult
    func reportFileIssue(_ issue: String, unread attempt: (reference: String, candidates: [URL])? = nil) -> String? {
        if seenFileIssues.insert(issue).inserted { fileIssues.append(issue) }
        guard let attempt, let index = fileIssues.lastIndex(of: issue) else { return nil }
        let id = "unread-\(unreadFiles.count)"
        unreadFiles.append(
            UnreadFile(
                id: id, note: issue, issueIndex: index, reference: attempt.reference, candidates: attempt.candidates))
        return id
    }

    /// The attempt the last failed local read left, which only the note right after it may take.
    func takeFileAttempt() -> (reference: String, candidates: [URL])? {
        defer { lastFileAttempt = nil }
        return lastFileAttempt
    }
}

extension LaTeXReader {
    /// Charge raw input before interpreting it. A file can be referenced repeatedly through macros or several
    /// branches, so the allowance belongs to the document, including bibliography and verbatim listings.
    private func localText(_ path: String, kind: LaTeXFileLookup.Kind, asInput: Bool) -> (URL, String)? {
        document.lastFileAttempt = nil
        guard let names = LaTeXFileLookup.names(path, kind: kind), let name = names.first,
            document.reserveExpansion()
        else { return nil }
        var tried: [URL] = []
        for url in document.lookupCandidates(names) {
            if asInput {
                let identity = document.fileIdentity(url)
                if (document.inputChain + [document.mainURL].compactMap { $0 }).contains(where: {
                    document.fileIdentity($0) == identity
                }) {
                    return nil
                }
            }
            guard let data = document.readFile(url) else {
                tried.append(url)
                continue
            }
            // Four bytes per scalar covers UTF-8/32. Reject larger buffers before decoding or allocating tokens.
            guard data.count <= 4 * (2_000_000 - document.budget.expandedCharacters) + 4 else {
                document.stopExpanding(.characters)
                return nil
            }
            let text = TextDecoding.decode(data).text
            guard document.reserveExpansion(characters: text.unicodeScalars.count) else { return nil }
            return (url, text)
        }
        document.lastFileAttempt = (name, tried)
        return nil
    }

    /// `\IfFileExists`: whether TeX would open the file, looking where `\input` looks. Only whether a regular file
    /// is there counts, so an image or a PDF is found as a text file is, and nothing is read or charged as text. The
    /// host answers only for the folders it would read from, so a branch never tells what lies outside them.
    func localFileExists(_ path: String) -> Bool {
        guard let names = LaTeXFileLookup.names(path, kind: .input), document.reserveExpansion() else { return false }
        return document.lookupCandidates(names).contains(where: document.fileExists)
    }

    func readLocalText(_ path: String, kind: LaTeXFileLookup.Kind) -> String? {
        localText(path, kind: kind, asInput: false)?.1
    }

    func fileNote(_ path: String) -> String {
        let message = document.readingNote("\(path) could not be read", japanese: "ファイル \(path) を読み込めません")
        let unread = document.reportFileIssue(message, unread: document.takeFileAttempt())
        return unsupported(message, unreadFile: unread)
    }

    func keepFileNote(_ html: String) {
        if inPreamble {
            document.preambleFileNotes += html
        } else {
            appendBlock(html)
        }
    }

    func retireFileFrames() {
        while let frame = fileFrames.last, characters.count - index <= frame.tail {
            document.inputChain.removeLast(document.inputChain.count - frame.chainDepth)
            fileFrames.removeLast()
        }
    }

    private static let distributionInputs: Set<String> = [
        "xypic.tex", "xy.tex", "epsf.tex", "pictex.tex", "psfig.tex", "amssym.tex", "amssym.def",
    ]

    /// Plain TeX's `\input name`: the name runs to the next space or control sequence, not one character.
    private func plainFileName() -> String? {
        let start = index
        skipSpaces()
        guard let first = peek(), first != "{", first != "\\" else {
            index = start
            return nil
        }
        var name = ""
        while let character = peek(), !character.isWhitespace, !"{}\\%".contains(character) {
            name.append(character)
            index += 1
        }
        if peek() == " " { index += 1 }
        return name
    }

    func handleFileCommand(_ name: String) -> Bool {
        switch name {
        case "includeonly":
            document.includeOnly = Set(
                (argument() ?? "").split(separator: ",").compactMap {
                    LaTeXFileLookup.names(String($0), kind: .include)?.first
                })
        case "input", "include", "subfile", "import":
            var path = name == "input" ? (plainFileName() ?? argument() ?? "") : (argument() ?? "")
            if name == "import" {
                let file = argument() ?? ""
                path = path.isEmpty || path.hasSuffix("/") ? path + file : path + "/" + file
            }
            let kind: LaTeXFileLookup.Kind = name == "include" ? .include : .input
            let filename = LaTeXFileLookup.names(path, kind: kind)?.first ?? path
            if name == "include", let only = document.includeOnly, !only.contains(filename) { return true }
            guard document.inputChain.count < 20,
                let (url, source) = localText(path, kind: kind, asInput: true)
            else {
                // Macro files every TeX distribution has, read as a package is: nothing of them is set as text.
                if name == "input", Self.distributionInputs.contains(filename) {
                    document.lastFileAttempt = nil
                    return true
                }
                keepFileNote(fileNote(filename))
                return true
            }
            if name == "include" { appendBlock("<div class=\"latex-pagebreak\"></div>\n") }
            let body = name == "subfile" ? subfileBody(source) : source
            // Splicing lets a command or an environment in the input take its remaining tokens from its caller.
            // TeX terminates the last input line even if the file has no final newline. In particular, a
            // trailing comment must not swallow the caller's next command.
            let needsNewline = !body.isEmpty && !body.hasSuffix("\n")
            let remaining = characters.count - index
            let cost = body.utf8.count + remaining
            guard cost <= 50_000_000 - document.budget.expansionWork else {
                document.stopExpanding(.work)
                return true
            }
            document.spendWork(cost)
            fileFrames.append((remaining, document.inputChain.count))
            document.inputChain.append(url)
            characters.insert(contentsOf: needsNewline ? body + "\n" : body, at: index)
        case "tikzexternalize":
            for item in (optional() ?? "").split(separator: ",") {
                let pair = item.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if pair.count == 2, pair[0] == "prefix" {
                    document.picturePrefix = pair[1].trimmingCharacters(in: CharacterSet(charactersIn: "{}"))
                }
            }
        case "tikzsetnextfilename": document.nextPictureName = argument()
        default: return false
        }
        return true
    }

    /// A subfiles chapter can also be a standalone document. Its private preamble and end marker belong only
    /// to that standalone run. Skip quoted boundaries inside definitions, comments and verbatim examples.
    private func subfileBody(_ source: String) -> String {
        let scanner = LaTeXReader(source, document: document, isBlock: false)
        while let next = scanner.peek() {
            if let end = LaTeXLexer.opaqueEnd(scanner.characters, at: scanner.index) {
                scanner.index = end
            } else if next == "{" {
                _ = scanner.argument()
            } else if next == "\\" {
                if scanner.controlToken() == "\\begin", scanner.argument() == "document" {
                    return scanner.environmentBody("document")
                }
            } else {
                scanner.index += 1
            }
        }
        return source
    }

    func externalPicture(index: Int, explicit: String?, optional: Bool) -> (html: String, warning: String?)? {
        let job = document.mainURL?.deletingPathExtension().lastPathComponent
        let lookupCost = document.picturePrefix.utf8.count + (explicit?.utf8.count ?? 0) + (job?.utf8.count ?? 0)
        // External lookup must still work after the picture exhausted the macro expansion budget.
        guard lookupCost <= 4096 else { return nil }
        let automatic = job.map { "\($0)-figure\(index)" }
        var candidates: [String] = []
        func addVariants(_ stem: String) {
            if ["pdf", "png", "svg"].contains((stem as NSString).pathExtension.lowercased()) {
                candidates.append(stem)
            } else {
                candidates += ["pdf", "png", "svg"].map { stem + "." + $0 }
            }
        }
        if let explicit {
            addVariants(document.picturePrefix + explicit)
            if !document.picturePrefix.isEmpty { addVariants(explicit) }
        }
        if let automatic {
            addVariants(document.picturePrefix + automatic)
            candidates.append(automatic + ".pdf")
        }
        if let directory = document.directory {
            for candidate in candidates {
                guard let name = LaTeXFileLookup.names(candidate, kind: .listing)?.first else { continue }
                let url = directory.appending(path: name)
                // A drawable picture needs no folder grant. A ready-made image is only a reserve for a failed layout.
                if optional, !document.canProbePictureFallback(url) { continue }
                guard document.imageExists(url) else { continue }
                var warning: String?
                if let date = document.modificationDate(url),
                    [document.mainURL, document.inputChain.last].compactMap({ $0 }).contains(where: {
                        document.modificationDate($0).map { date < $0 } == true
                    })
                {
                    warning = document.isJapanese ? "図 \(name) は古い可能性があります" : "Figure \(name) may be out of date"
                }
                let src = document.resourceSource(url, relativeTo: directory)
                return ("<img class=\"latex-graphic\" src=\"\(HTML.escape(src))\" alt=\"\">\n", warning)
            }
        }
        return nil
    }
}
