import Foundation

/// Reads the pseudocode environments of the algorithm packages into `LaTeXPseudocode`.
///
/// Each dialect has its own reader: algorithmic and algorithmicx mark the start of every statement and close
/// blocks with an end command, while algorithm2e ends statements with `\;` and gives each block a braced body.
/// Text between the structural commands is ordinary LaTeX and is read by the usual inline reader, so formulas,
/// references and unknown commands behave as elsewhere. Nothing in the pseudocode is executed.
extension LaTeXReader {
    /// One pseudocode listing while it is being read.
    final class PseudocodeBuilder {
        enum Pending {
            case none
            case statement(lead: [LaTeXPseudocode.Line.Part])
            case unnumbered
            case labelled(String)
        }

        var code = LaTeXPseudocode()
        var chunks: [String] = []
        var pending = ""
        var kind = Pending.none
        var comment: String?
        var depth = 0
        var open: [(kind: String, depth: Int)] = []
        var counter = 0
        var every = 0
        var numberDelimiter: String {
            get { code.numberDelimiter }
            set { code.numberDelimiter = newValue }
        }
        var labelsLines = true
        var forceNumber = false
        var lineCount = 0
        /// Set once the listing reached its line limit or the document's expansion allowance.
        var exhausted = false

        func push(_ kind: String) {
            open.append((kind, depth))
            depth = min(depth + 1, LaTeXPseudocode.maximumDepth)
        }

        /// Close the innermost block of this kind, and any unclosed blocks inside it.
        func pop(_ kind: String) -> Bool {
            guard let index = open.lastIndex(where: { $0.kind == kind }) else { return false }
            depth = open[index].depth
            open.removeSubrange(index...)
            return true
        }
    }

    static let pseudocodeKeywords: [String: String] = [
        "algorithmicrequire": "Require:", "algorithmicensure": "Ensure:", "algorithmicglobals": "globals:",
        "algorithmicif": "if", "algorithmicthen": "then", "algorithmicelse": "else", "algorithmicend": "end",
        "algorithmicfor": "for", "algorithmicforall": "for all", "algorithmicdo": "do",
        "algorithmicwhile": "while", "algorithmicrepeat": "repeat", "algorithmicuntil": "until",
        "algorithmicloop": "loop", "algorithmicreturn": "return", "algorithmicprocedure": "procedure",
        "algorithmicfunction": "function", "algorithmicprint": "print", "algorithmicand": "and",
        "algorithmicor": "or", "algorithmicxor": "xor", "algorithmicnot": "not", "algorithmicto": "to",
        "algorithmictrue": "true", "algorithmicfalse": "false",
    ]

    /// algorithmic's inline operators, which only mean something inside pseudocode.
    private static let pseudocodeOperators: [String: String] = [
        "AND": "algorithmicand", "OR": "algorithmicor", "XOR": "algorithmicxor", "NOT": "algorithmicnot",
        "TO": "algorithmicto", "TRUE": "algorithmictrue", "FALSE": "algorithmicfalse",
    ]

    /// algorithm2e's layout and font settings, by the number of arguments they take. Their effect on spacing and
    /// fonts is not reproduced; the ones that change what prints are read in `handleAlgorithmCommand`.
    private static let algorithm2eSettings: [String: Int] = [
        "SetAlgoNlRelativeSize": 1, "SetAlCapSkip": 1, "SetAlCapHSkip": 1, "SetVlineSkip": 1, "SetCommentSty": 1,
        "SetKwSty": 1, "SetFuncSty": 1, "SetFuncArgSty": 1, "SetArgSty": 1, "SetDataSty": 1, "SetProcNameSty": 1,
        "SetProcArgSty": 1, "SetProgSty": 1, "SetAlCapFnt": 1, "SetAlCapNameFnt": 1, "SetAlTitleFnt": 1,
        "SetAlCapNameSty": 1, "SetAlCapSty": 1, "SetAlTitleSty": 1, "SetAlFnt": 1, "SetAlgoCaptionSeparator": 1,
        "SetNlSty": 3, "SetNlSkip": 1, "IncMargin": 1, "DecMargin": 1, "SetInd": 2, "SetAlgoSkip": 1,
        "SetAlgoInsideSkip": 1, "SetSideCommentLeft": 0, "SetSideCommentRight": 0, "SetFillComment": 0,
        "SetNoFillComment": 0, "RestyleAlgo": 1, "SetAlgoRefName": 1, "ResetInOut": 1, "SetAlgoHangIndent": 1,
        "SetAlgoSkipFirstLine": 0, "SetAlgoNoSkipFirstLine": 0,

        "SetStartEndCondition": 3, "algsetup": 1, "SetAlgoFuncName": 2, "SetAlgoProcName": 2,
    ]

    private var keywordMarker: String { "SurimonoPseudocodeKeyword" + document.nonce }
    private var functionMarker: String { "SurimonoPseudocodeFunction" + document.nonce }

    // MARK: - Environments

    /// Pseudocode environments; `false` for an environment of the same name this reader leaves to others.
    func readAlgorithmEnvironment(_ name: String, body: String) -> Bool {
        let base = name.hasSuffix("*") ? String(name.dropLast()) : name
        let settings = document.pseudocode
        switch base {
        case "algorithmic":
            appendBlock(algorithmicHTML(body))
            return true
        case "algorithm", "algorithm2e":
            if settings.isAlgorithm2eEnvironment(name, body: body) {
                readAlgorithm2e(body, wide: name.hasSuffix("*"), procedure: nil)
            } else {
                let style = settings.floatStyle
                document.pseudocode.captionSuffix = style == "ruled" ? "" : ":"
                document.pseudocode.captionMacro = "algorithmname"
                float(
                    "algorithm", body: body, floats: true, wide: name.hasSuffix("*"),
                    classes: "latex-algorithm latex-algorithm-\(style)", captionFirst: style == "ruled")
            }
            return true
        case "procedure", "function":
            guard settings.usesAlgorithm2e else { return false }
            readAlgorithm2e(body, wide: name.hasSuffix("*"), procedure: base == "procedure" ? "Procedure" : "Function")
            return true
        default:
            return false
        }
    }

    /// A float style fixes the caption's place, whichever end of the body the manuscript wrote it at.
    static func placingCaption(in html: String, first: Bool) -> String {
        guard let start = html.range(of: "<figcaption"),
            let end = html[start.lowerBound...].range(of: "</figcaption>\n")
        else { return html }
        let caption = String(html[start.lowerBound..<end.upperBound])
        var rest = html
        rest.removeSubrange(start.lowerBound..<end.upperBound)
        return first ? caption + rest : rest + caption
    }

    // MARK: - algorithmic and algorithmicx

    private func algorithmicHTML(_ body: String) -> String {
        let reader = LaTeXReader(body, document: document, isBlock: false)
        reader.floatKind = floatKind
        let every = reader.optionalOnLine().flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? 0
        let builder = PseudocodeBuilder()
        builder.every = max(every, 0)
        // Line numbers are counters local to the environment: after it, \label names the float again.
        let outerTarget = document.labelTarget
        defer { document.labelTarget = outerTarget }
        let dialect = document.pseudocode.dialect(of: body)
        document.readingPseudocode += 1
        defer { document.readingPseudocode -= 1 }
        let names = dialect == .algorithmic ? Self.algorithmicNames : Self.algorithmicxNames
        let compatible = document.pseudocode.packages.contains("algcompatible")
        let structural: (String) -> Bool = {
            names.contains($0) || compatible && Self.algorithmicNames.contains($0)
        }
        scanPseudocode(reader, builder, isStructural: structural) { name, current in
            switch dialect {
            case .algorithmic: return self.algorithmicCommand(name, current, builder)
            case .algorithmicx:
                return self.algorithmicxCommand(name, current, builder)
                    || compatible && self.algorithmicCommand(name, current, builder)
            }
        }
        finishPseudocodeLine(builder)
        return pseudocodeHTML(builder)
    }

    private static let algorithmicxNames: Set<String> = [
        "State", "Statex", "Require", "Ensure", "item", "If", "ElsIf", "Else", "EndIf", "For", "ForAll", "EndFor",
        "While", "EndWhile", "Repeat", "Until", "Loop", "EndLoop", "Procedure", "EndProcedure", "Function",
        "EndFunction", "Comment",
    ]

    private static let algorithmicNames: Set<String> = [
        "STATE", "STATEx", "REQUIRE", "ENSURE", "GLOBALS", "item", "IF", "ELSIF", "ELSE", "ENDIF", "FOR", "FORALL",
        "ENDFOR", "WHILE", "ENDWHILE", "REPEAT", "UNTIL", "LOOP", "ENDLOOP", "RETURN", "PRINT", "COMMENT",
    ]

    private func algorithmicxCommand(_ name: String, _ reader: LaTeXReader, _ builder: PseudocodeBuilder) -> Bool {
        let hidesEnds = document.pseudocode.algpseudocodeNoEnd
        func open(_ kind: String, _ parts: [LaTeXPseudocode.Line.Part]) {
            finishPseudocodeLine(builder)
            pseudocodeLine(builder, parts, numbered: true)
            pushPseudocodeBlock(builder, kind)
        }
        func close(_ kind: String, _ text: String, _ parts: [LaTeXPseudocode.Line.Part]) {
            finishPseudocodeLine(builder)
            _ = builder.pop(kind)
            guard !hidesEnds, !document.pseudocode.hiddenTexts.contains(text) else { return }
            if let renamed = document.pseudocode.renamedTexts[text] {
                pseudocodeLine(builder, [.text(inline(renamed))], numbered: true)
            } else {
                pseudocodeLine(builder, parts, numbered: true)
            }
        }
        func middle(_ kind: String, _ parts: [LaTeXPseudocode.Line.Part]) {
            finishPseudocodeLine(builder)
            if let block = builder.open.last, block.kind == kind { builder.depth = block.depth }
            pseudocodeLine(builder, parts, numbered: true)
            if builder.open.last?.kind == kind {
                builder.depth = min(builder.depth + 1, LaTeXPseudocode.maximumDepth)
            }
        }
        let arg = { self.pseudocodeText(reader.argument() ?? "") }
        switch name {
        case "State": startPseudocodeStatement(builder, .statement(lead: []))
        case "Statex": startPseudocodeStatement(builder, .unnumbered)
        case "Require", "Ensure":
            startPseudocodeStatement(builder, .labelled(keywordHTML("algorithmic" + name.lowercased())))
        case "item":
            let label = reader.optional().map(inline) ?? ""
            startPseudocodeStatement(builder, .labelled(label))
        case "If": open("If", [keyword("if"), arg(), keyword("then")])
        case "ElsIf": middle("If", [keyword("else"), keyword("if"), arg(), keyword("then")])
        case "Else": middle("If", [keyword("else")])
        case "EndIf": close("If", name, [keyword("end"), keyword("if")])
        case "For": open("For", [keyword("for"), arg(), keyword("do")])
        case "ForAll": open("For", [keyword("forall"), arg(), keyword("do")])
        case "EndFor": close("For", name, [keyword("end"), keyword("for")])
        case "While": open("While", [keyword("while"), arg(), keyword("do")])
        case "EndWhile": close("While", name, [keyword("end"), keyword("while")])
        case "Loop": open("Loop", [keyword("loop")])
        case "EndLoop": close("Loop", name, [keyword("end"), keyword("loop")])
        case "Repeat": open("Repeat", [keyword("repeat")])
        case "Until":
            finishPseudocodeLine(builder)
            _ = builder.pop("Repeat")
            pseudocodeLine(builder, [keyword("until"), arg()], numbered: true)
        case "Procedure", "Function":
            let title = procedureName(reader.argument() ?? "", arguments: reader.argument() ?? "")
            open(name, [keyword(name.lowercased()), .text(title)])
        case "EndProcedure", "EndFunction":
            let kind = String(name.dropFirst(3))
            close(kind, name, [keyword("end"), keyword(kind.lowercased())])
        case "Comment":
            let text = reader.argument() ?? ""
            attachPseudocodeComment(builder, commentHTML(text, marker: "▷ "))
        default: return false
        }
        return true
    }

    private func algorithmicCommand(_ name: String, _ reader: LaTeXReader, _ builder: PseudocodeBuilder) -> Bool {
        let hidesEnds = document.pseudocode.algorithmicNoEnd
        // algorithmic takes an optional comment before a block's condition.
        func comment() -> String? { reader.optional().map { commentHTML($0, marker: nil) } }
        func open(_ kind: String, _ parts: (String?) -> [LaTeXPseudocode.Line.Part]) {
            finishPseudocodeLine(builder)
            let note = comment()
            let header = parts(nil)
            pseudocodeLine(builder, header, numbered: true, comment: note)
            pushPseudocodeBlock(builder, kind)
        }
        func close(_ kind: String, _ parts: [LaTeXPseudocode.Line.Part]) {
            finishPseudocodeLine(builder)
            _ = builder.pop(kind)
            if !hidesEnds { pseudocodeLine(builder, parts, numbered: true) }
        }
        func middle(_ kind: String, _ parts: () -> [LaTeXPseudocode.Line.Part]) {
            finishPseudocodeLine(builder)
            let note = comment()
            if let block = builder.open.last, block.kind == kind { builder.depth = block.depth }
            pseudocodeLine(builder, parts(), numbered: true, comment: note)
            if builder.open.last?.kind == kind {
                builder.depth = min(builder.depth + 1, LaTeXPseudocode.maximumDepth)
            }
        }
        let arg = { self.pseudocodeText(reader.argument() ?? "") }
        switch name {
        case "STATE": startPseudocodeStatement(builder, .statement(lead: []))
        case "STATEx": startPseudocodeStatement(builder, .unnumbered)
        case "REQUIRE", "ENSURE", "GLOBALS":
            startPseudocodeStatement(builder, .labelled(keywordHTML("algorithmic" + name.lowercased())))
        case "item":
            let label = reader.optional().map(inline) ?? ""
            startPseudocodeStatement(builder, .labelled(label))
        case "IF": open("IF") { _ in [keyword("if"), arg(), keyword("then")] }
        case "ELSIF": middle("IF") { [keyword("else"), keyword("if"), arg(), keyword("then")] }
        case "ELSE": middle("IF") { [keyword("else")] }
        case "ENDIF": close("IF", [keyword("end"), keyword("if")])
        case "FOR": open("FOR") { _ in [keyword("for"), arg(), keyword("do")] }
        case "FORALL": open("FOR") { _ in [keyword("forall"), arg(), keyword("do")] }
        case "ENDFOR": close("FOR", [keyword("end"), keyword("for")])
        case "WHILE": open("WHILE") { _ in [keyword("while"), arg(), keyword("do")] }
        case "ENDWHILE": close("WHILE", [keyword("end"), keyword("while")])
        case "LOOP": open("LOOP") { _ in [keyword("loop")] }
        case "ENDLOOP": close("LOOP", [keyword("end"), keyword("loop")])
        case "REPEAT": open("REPEAT") { _ in [keyword("repeat")] }
        case "UNTIL":
            finishPseudocodeLine(builder)
            _ = builder.pop("REPEAT")
            pseudocodeLine(builder, [keyword("until"), arg()], numbered: true)
        case "RETURN", "PRINT":
            startPseudocodeStatement(builder, .statement(lead: [keyword(name.lowercased())]))
        case "COMMENT":
            attachPseudocodeComment(builder, commentHTML(reader.argument() ?? "", marker: nil))
        default: return false
        }
        return true
    }

    // MARK: - algorithm2e

    private static let algorithm2eNames: Set<String> = [
        "KwIn", "KwOut", "KwData", "KwResult", "KwRet", "Return", "KwTo", "If", "uIf", "eIf", "lIf", "ElseIf",
        "uElseIf", "lElseIf", "Else", "uElse", "lElse", "For", "ForEach", "ForAll", "While", "lFor", "lForEach",
        "lForAll", "lWhile", "Repeat", "lRepeat", "Switch", "Case", "uCase", "lCase", "Other", "lOther", "tcp", "tcc",
        "caption", "label", "BlankLine", "Indp", "Indm", "nl", "begin", ";",
    ]

    private func readAlgorithm2e(_ body: String, wide: Bool, procedure: String?) {
        let reader = LaTeXReader(body, document: document, isBlock: true)
        let spec = reader.optionalOnLine()?.filter { "htbp!H".contains($0) }
        reader.floatKind = "algorithm"
        // Settings made inside the environment end with it, as TeX groups do. algorithm2e defines its keywords
        // and functions globally, so a definition in one algorithm serves the next.
        let saved = document.pseudocode
        defer {
            let definitions = document.pseudocode.definitions
            document.pseudocode = saved
            document.pseudocode.definitions = definitions
        }
        document.pseudocode.captionSuffix = ":"
        document.pseudocode.captionMacro = "algorithmcfname"
        document.readingPseudocode += 1
        defer { document.readingPseudocode -= 1 }
        let builder = PseudocodeBuilder()
        builder.numberDelimiter = ""
        builder.labelsLines = false
        var caption = ""
        algorithm2eStatements(reader, builder, depth: 0) { source in
            if let procedure {
                caption +=
                    "<figcaption><span class=\"latex-caption-label\">\(HTML.escape(procedure))</span> \(self.inline(source))</figcaption>\n"
            } else {
                caption += reader.blocks("\\caption{" + source + "}")
            }
        }
        finishPseudocodeLine(builder)
        let style = document.pseudocode.lineStyle
        if style == .vertical { builder.code.rules = .vertical }
        let listing = pseudocodeHTML(builder)
        let options = document.pseudocode.algorithm2eOptions
        let ruled = !options.isDisjoint(with: ["ruled", "algoruled", "boxruled"])
        let boxed = options.contains("boxed") || options.contains("boxruled")
        let placement = spec.flatMap { $0.isEmpty ? nil : $0 } ?? "htbp"
        var classes = "latex-algorithm latex-algorithm2e latex-algorithm-" + (ruled ? "ruled" : "plain")
        if boxed { classes += " latex-algorithm-boxed" }
        let wideAttribute = wide ? " data-latex-wide" : ""
        let attributes =
            document.insideBeamerFrame
            ? "" : " data-latex-float=\"algorithm\" data-latex-placement=\"\(placement)\"\(wideAttribute)"
        let inside = ruled ? caption + listing : listing + caption
        appendBlock("<figure class=\"\(classes)\"\(attributes)>\n\(inside)</figure>\n")
    }

    /// Statements of one algorithm2e block. A braced body is read by a nested call, up to the depth limit.
    private func algorithm2eStatements(
        _ reader: LaTeXReader, _ builder: PseudocodeBuilder, depth: Int, caption: (String) -> Void
    ) {
        let structural: (String) -> Bool = {
            Self.algorithm2eNames.contains($0) || Self.algorithm2eSettings[$0] != nil
                || self.handlesAlgorithm2eSetting($0) || self.document.pseudocode.definitions[$0] != nil
        }
        scanPseudocode(reader, builder, isStructural: structural) { name, current in
            self.algorithm2eCommand(name, current, builder, depth: depth, caption: caption)
        }
    }

    private func algorithm2eCommand(
        _ name: String, _ reader: LaTeXReader, _ builder: PseudocodeBuilder, depth: Int, caption: (String) -> Void
    ) -> Bool {
        let settings = document.pseudocode
        let printsEnds = settings.printsEnds && settings.lineStyle != .vertical
        let arg = { self.pseudocodeText(reader.argument() ?? "") }
        func body(_ source: String) {
            finishPseudocodeLine(builder)
            let outer = builder.depth
            builder.depth = min(outer + 1, LaTeXPseudocode.maximumDepth)
            if depth < LaTeXPseudocode.maximumDepth, StackSpace.hasRoom {
                let nested = LaTeXReader(source, document: document, isBlock: true)
                nested.floatKind = reader.floatKind
                algorithm2eStatements(nested, builder, depth: depth + 1, caption: caption)
                finishPseudocodeLine(builder)
            } else {
                document.stopExpanding(.depth)
                pseudocodeLine(builder, [.text(inline(source))], numbered: true)
            }
            builder.depth = outer
        }
        func block(_ header: [LaTeXPseudocode.Line.Part], end: Bool, endWord: String = "end") {
            let source = reader.argument() ?? ""
            pseudocodeLine(builder, header, numbered: true)
            body(source)
            if end, printsEnds { pseudocodeLine(builder, [keyword2e(endWord)], numbered: true) }
        }
        func oneLine(_ header: [LaTeXPseudocode.Line.Part]) {
            let source = reader.argument() ?? ""
            let ends = source.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("\\;")
            let text = source.replacingOccurrences(of: "\\;", with: "")
            let semicolon = ends && document.pseudocode.printsSemicolons ? ";" : ""
            pseudocodeLine(builder, header + [.text(pseudocodeTextHTML(text) + semicolon)], numbered: true)
        }
        if let definition = settings.definitions[name] {
            // The definition's text is copied into the statement, so it charges the document's allowance by its
            // length. Once that is spent, the call and everything after it print as source.
            guard document.reserveExpansion(characters: definition.sourceLength) else {
                builder.pending += "\\" + name
                builder.exhausted = true
                return true
            }
            switch definition {
            case .keyword(let text): builder.pending += markerSource(keywordMarker, text)
            case .function(let text): builder.pending += functionSource(text, reader)
            case .data(let text): builder.pending += "{" + text + "}"
            case .comment(let opening, let closing):
                let side = reader.star()
                _ = reader.optional()
                let html = remarkHTML(opening, reader.argument() ?? "", closing)
                if side || !builder.pending.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    attachPseudocodeComment(builder, html)
                } else {
                    finishPseudocodeLine(builder)
                    pseudocodeLine(builder, [.text(html)], numbered: true)
                }
            case .repeatBlock(let opening, let closing):
                finishPseudocodeLine(builder)
                let condition = arg()
                let source = reader.argument() ?? ""
                pseudocodeLine(builder, [keywordHTMLPart(opening)], numbered: true)
                body(source)
                pseudocodeLine(builder, [keywordHTMLPart(closing), condition], numbered: true)
            case .input(let text):
                finishPseudocodeLine(builder)
                let label = expandingDefinition(name, "") { keywordHTML2e(text + ":") }
                startPseudocodeStatement(builder, .labelled(label))
                builder.pending = reader.argument() ?? ""
                finishPseudocodeLine(builder)
            case .block(let opening, let middle, let closing):
                finishPseudocodeLine(builder)
                let condition = arg()
                let source = reader.argument() ?? ""
                pseudocodeLine(builder, [keywordHTMLPart(opening), condition, keywordHTMLPart(middle)], numbered: true)
                body(source)
                if printsEnds, !closing.isEmpty { pseudocodeLine(builder, [keywordHTMLPart(closing)], numbered: true) }
            case .program(let opening, let middle, let closing):
                finishPseudocodeLine(builder)
                let signature = pseudocodeTextHTML(reader.argument() ?? "") + inline(middle)
                let source = reader.argument() ?? ""
                pseudocodeLine(builder, [keywordHTMLPart(opening), .text(signature)], numbered: true)
                body(source)
                if printsEnds, !closing.isEmpty { pseudocodeLine(builder, [keywordHTMLPart(closing)], numbered: true) }
            }
            return true
        }
        if Self.algorithm2eSettings[name] != nil || handlesAlgorithm2eSetting(name) {
            // A definition this reader does not take stays in the text, where it is reported.
            return reader.handleAlgorithmCommand(name)
        }
        switch name {
        case ";":
            let semicolon = document.pseudocode.printsSemicolons
            if case .none = builder.kind { builder.kind = .statement(lead: []) }
            if semicolon { builder.pending += ";" }
            finishPseudocodeLine(builder)
        case "KwIn", "KwOut", "KwData", "KwResult":
            let label = ["KwIn": "Input:", "KwOut": "Output:", "KwData": "Data:", "KwResult": "Result:"][name] ?? ""
            finishPseudocodeLine(builder)
            startPseudocodeStatement(builder, .labelled(keywordHTML2e(label)))
            builder.pending = reader.argument() ?? ""
            finishPseudocodeLine(builder)
        case "KwRet", "Return":
            builder.pending += markerSource(keywordMarker, "return")
            reader.skipSpaces()
            if reader.peek() == "{" { builder.pending += " {" + (reader.argument() ?? "") + "}" }
        case "KwTo": builder.pending += markerSource(keywordMarker, "to")
        case "If", "uIf":
            finishPseudocodeLine(builder)
            block([keyword2e("if"), arg(), keyword2e("then")], end: name == "If", endWord: "end if")
        case "eIf":
            finishPseudocodeLine(builder)
            let condition = arg()
            let first = reader.argument() ?? ""
            let second = reader.argument() ?? ""
            pseudocodeLine(builder, [keyword2e("if"), condition, keyword2e("then")], numbered: true)
            body(first)
            pseudocodeLine(builder, [keyword2e("else")], numbered: true)
            body(second)
            if printsEnds { pseudocodeLine(builder, [keyword2e("end if")], numbered: true) }
        case "ElseIf", "uElseIf":
            finishPseudocodeLine(builder)
            block([keyword2e("else if"), arg(), keyword2e("then")], end: name == "ElseIf", endWord: "end if")
        case "Else", "uElse":
            finishPseudocodeLine(builder)
            block([keyword2e("else")], end: name == "Else", endWord: "end if")
        case "For", "ForEach", "ForAll", "While":
            finishPseudocodeLine(builder)
            let word = ["For": "for", "ForEach": "foreach", "ForAll": "forall", "While": "while"][name] ?? ""
            block([keyword2e(word), arg(), keyword2e("do")], end: true)
        case "Switch", "Case", "uCase":
            finishPseudocodeLine(builder)
            block([keyword2e(name == "Switch" ? "switch" : "case"), arg(), keyword2e("do")], end: name != "uCase")
        case "Other":
            finishPseudocodeLine(builder)
            block([keyword2e("otherwise do")], end: true)
        case "Repeat":
            finishPseudocodeLine(builder)
            let condition = arg()
            let source = reader.argument() ?? ""
            pseudocodeLine(builder, [keyword2e("repeat")], numbered: true)
            body(source)
            pseudocodeLine(builder, [keyword2e("until"), condition], numbered: true)
        case "lIf", "lElseIf", "lFor", "lForEach", "lForAll", "lWhile", "lCase":
            finishPseudocodeLine(builder)
            let word =
                [
                    "lIf": "if", "lElseIf": "else if", "lFor": "for", "lForEach": "foreach", "lForAll": "forall",
                    "lWhile": "while", "lCase": "case",
                ][name] ?? ""
            let then = name == "lIf" || name == "lElseIf" ? "then" : "do"
            let condition = arg()
            oneLine([keyword2e(word), condition, keyword2e(then)])
        case "lElse", "lOther", "lRepeat":
            finishPseudocodeLine(builder)
            oneLine([keyword2e(name == "lElse" ? "else" : name == "lOther" ? "otherwise" : "repeat")])
        case "tcp", "tcc":
            let side = reader.star()
            _ = reader.optional()
            let text = reader.argument() ?? ""
            let html = name == "tcp" ? remarkHTML("//", text, "") : remarkHTML("/*", text, "*/")
            if side || !builder.pending.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                attachPseudocodeComment(builder, html)
            } else {
                finishPseudocodeLine(builder)
                pseudocodeLine(builder, [.text(html)], numbered: true)
            }
        case "caption":
            finishPseudocodeLine(builder)
            _ = reader.star()
            _ = reader.optional()
            caption(reader.argument() ?? "")
        case "label":
            // A label names the algorithm: algorithm2e labels lines with \nllabel.
            _ = inline("\\label{" + (reader.argument() ?? "") + "}")
        case "BlankLine":
            finishPseudocodeLine(builder)
            pseudocodeLine(builder, [], numbered: false)
        case "Indp": builder.depth = min(builder.depth + 1, LaTeXPseudocode.maximumDepth)
        case "Indm": builder.depth = max(builder.depth - 1, 0)
        case "nl": builder.forceNumber = true
        case "begin":
            let environment = reader.argument()?.trimmingCharacters(in: .whitespaces) ?? ""
            let inner = reader.environmentBody(environment)
            if environment == "algorithmic" {
                finishPseudocodeLine(builder)
                flushPseudocodeChunk(builder)
                builder.chunks.append(algorithmicHTML(inner))
            } else {
                // Other environments are text of the statement, read as a whole.
                builder.pending += "\\begin{\(environment)}" + inner + "\\end{\(environment)}"
            }
        default: return false
        }
        return true
    }

    private func handlesAlgorithm2eSetting(_ name: String) -> Bool {
        [
            "DontPrintSemicolon", "PrintSemicolon", "LinesNumbered", "LinesNotNumbered", "LinesNumberedHidden",
            "SetAlgoLined", "SetAlgoVlined", "SetAlgoNoLine", "SetNoline", "SetAlgoNoEnd", "SetAlgoLongEnd",
            "SetAlgoShortEnd", "SetKw", "SetKwFunction", "SetKwData", "SetKwInput", "SetKwInOut", "SetKwFor",
            "SetKwProg", "SetAlgorithmName", "SetKwComment", "SetKwRepeat", "SetKwIF",
        ].contains(name)
    }

    // MARK: - Commands anywhere in the document

    /// Package settings and definitions, and the inline commands of pseudocode, wherever they appear.
    func handleAlgorithmCommand(_ name: String) -> Bool {
        if let count = Self.algorithm2eSettings[name] {
            for _ in 0..<count { _ = argument() }
            return true
        }
        if name == keywordMarker {
            appendHTML(keywordHTMLPart(argument() ?? "").html)
            return true
        }
        if name == functionMarker {
            let function = argument() ?? ""
            let arguments = argument()
            appendHTML(procedureName(function, arguments: arguments))
            return true
        }
        if let text = Self.pseudocodeKeywords[name] {
            appendHTML(boldKeyword(text))
            return true
        }
        if document.readingPseudocode > 0, let macro = Self.pseudocodeOperators[name] {
            appendHTML(keywordHTML(macro))
            // algorithmic defines the word operators with a following space, \TRUE and \FALSE without one.
            if !["TRUE", "FALSE"].contains(name) { appendText(" ") }
            return true
        }
        if let definition = document.pseudocode.definitions[name] {
            switch definition {
            case .keyword(let text):
                appendHTML(expandingDefinition(name, text) { keywordHTMLPart(text).html })
            case .function(let text):
                skipSpaces()
                let arguments = peek() == "{" ? argument() : nil
                appendHTML(
                    expandingDefinition(name, text + (arguments ?? "")) {
                        procedureName(text, arguments: arguments ?? "", parentheses: arguments != nil)
                    })
            case .data(let text): appendHTML(expandingDefinition(name, text) { inline(text) })
            case .input(let text):
                let value = argument() ?? ""
                appendHTML(
                    expandingDefinition(name, text + value) { keywordHTML2e(text + ":") + " " + inline(value) })
            case .comment(let opening, let closing):
                _ = star()
                _ = optional()
                let text = argument() ?? ""
                appendHTML(expandingDefinition(name, opening + text + closing) { remarkHTML(opening, text, closing) })
            case .block, .program, .repeatBlock: return false
            }
            return true
        }
        switch name {
        case "DontPrintSemicolon": document.pseudocode.printsSemicolons = false
        case "PrintSemicolon": document.pseudocode.printsSemicolons = true
        case "LinesNumbered": document.pseudocode.numbersLines = true
        case "LinesNotNumbered", "LinesNumberedHidden": document.pseudocode.numbersLines = false
        case "SetAlgoLined": document.pseudocode.lineStyle = .lined
        case "SetAlgoVlined": document.pseudocode.lineStyle = .vertical
        case "SetAlgoNoLine", "SetNoline": document.pseudocode.lineStyle = .noLine
        case "SetAlgoNoEnd": document.pseudocode.printsEnds = false
        case "SetAlgoLongEnd", "SetAlgoShortEnd": document.pseudocode.printsEnds = true
        case "SetKw", "SetKwFunction", "SetKwData", "SetKwInput", "SetKwInOut":
            guard let command = argument()?.trimmingCharacters(in: .whitespaces), !command.isEmpty,
                command.allSatisfy({ $0.isASCII && $0.isLetter })
            else {
                _ = argument()
                return true
            }
            let text = argument() ?? ""
            document.pseudocode.definitions[command] =
                switch name {
                case "SetKw": .keyword(text)
                case "SetKwFunction": .function(text)
                case "SetKwData": .data(text)
                default: .input(text)
                }
        case "SetKwComment":
            let command = argument()?.trimmingCharacters(in: .whitespaces) ?? ""
            let opening = argument() ?? ""
            let closing = argument() ?? ""
            guard !command.isEmpty, command.allSatisfy({ $0.isASCII && $0.isLetter }) else { return true }
            document.pseudocode.definitions[command] = .comment(opening: opening, closing: closing)
        case "SetKwRepeat":
            let command = argument()?.trimmingCharacters(in: .whitespaces) ?? ""
            let opening = argument() ?? ""
            let closing = argument() ?? ""
            if command == "Repeat" {
                document.pseudocode.renamedWords["repeat"] = opening
                document.pseudocode.renamedWords["until"] = closing
            } else if !command.isEmpty, command.allSatisfy({ $0.isASCII && $0.isLetter }) {
                document.pseudocode.definitions[command] = .repeatBlock(opening: opening, closing: closing)
            }
        case "SetKwIF":
            // Only new words for the built-in commands are read. New names would need every u, e and l form.
            let start = index
            let names = (0..<3).map { _ in argument()?.trimmingCharacters(in: .whitespaces) ?? "" }
            guard names == ["If", "ElseIf", "Else"] else {
                index = start
                return false
            }
            for key in ["if", "then", "else if", "else", "end if"] {
                document.pseudocode.renamedWords[key] = argument() ?? ""
            }
        case "SetKwFor", "SetKwProg":
            let command = argument()?.trimmingCharacters(in: .whitespaces) ?? ""
            let opening = argument() ?? ""
            let middle = argument() ?? ""
            let closing = argument() ?? ""
            guard !command.isEmpty, command.allSatisfy({ $0.isASCII && $0.isLetter }) else { return true }
            document.pseudocode.definitions[command] =
                name == "SetKwFor"
                ? .block(opening: opening, middle: middle, closing: closing)
                : .program(opening: opening, middle: middle, closing: closing)
        case "SetAlgorithmName":
            document.pseudocode.algorithm2eName = argument()
            _ = argument()
            _ = argument()
        case "algrenewcommand", "algnewcommand":
            return handleMacro("renewcommand")
        case "algtext", "algnotext":
            let hides = name == "algnotext" || star()
            _ = optional()
            let block = argument()?.trimmingCharacters(in: .whitespaces) ?? ""
            if hides {
                document.pseudocode.hiddenTexts.insert(block)
            } else {
                document.recordUnknown("\\" + name)
                _ = argument()
            }
        case "algrenewtext":
            _ = star()
            let block = argument()?.trimmingCharacters(in: .whitespaces) ?? ""
            if optional() != nil {
                // Texts that take the block's arguments would need algorithmicx's parameter handling.
                document.recordUnknown("\\" + name)
                _ = argument()
            } else {
                document.pseudocode.renamedTexts[block] = argument() ?? ""
            }
        case "floatname":
            let start = index
            guard argument()?.trimmingCharacters(in: .whitespaces) == "algorithm" else {
                index = start
                return false
            }
            document.pseudocode.floatName = argument()
        case "Call" where document.readingPseudocode > 0 || !document.pseudocode.packages.isEmpty:
            let function = argument() ?? ""
            appendHTML(procedureName(function, arguments: argument() ?? ""))
        case "textproc" where !document.pseudocode.packages.isEmpty:
            appendHTML("<span class=\"latex-pseudocode-name\">\(inline(argument() ?? ""))</span>")
        case "KwTo" where document.readingPseudocode > 0:
            appendHTML(boldKeyword("to"))
            appendText(" ")
        case "Comment" where document.readingPseudocode > 0:
            // A comment inside another command's argument stays where it was written.
            appendHTML(" " + commentHTML(argument() ?? "", marker: "▷ "))
        case "COMMENT" where document.readingPseudocode > 0:
            appendHTML(" " + commentHTML(argument() ?? "", marker: nil))
        case "Return" where document.readingPseudocode > 0:
            // algpseudocode's \Return is the keyword and a space.
            appendHTML(keywordHTML("algorithmicreturn"))
            appendText(" ")
        default: return false
        }
        return true
    }

    // MARK: - Lines

    /// Read pseudocode source, handing structural commands to `handle` and collecting the rest as statement text.
    private func scanPseudocode(
        _ reader: LaTeXReader, _ builder: PseudocodeBuilder, isStructural: (String) -> Bool,
        handle: (String, LaTeXReader) -> Bool
    ) {
        while let character = reader.peek() {
            if PreviewConversion.expired { break }
            if builder.exhausted {
                // Keep the unread statements visible as their source rather than dropping them.
                let rest = builder.pending + reader.rest
                builder.pending = ""
                reader.index = reader.characters.count
                if !rest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    builder.code.lines.append(
                        .init(depth: 0, parts: [.text(HTML.escape(rest))], number: nil, id: nil, comment: nil))
                }
                break
            }
            switch character {
            case "%":
                reader.skipComment()
            case "$":
                // `\;` is a thin space inside a formula, not algorithm2e's statement end.
                reader.index += 1
                let display = reader.peek() == "$"
                if display { reader.index += 1 }
                builder.pending += (display ? "$$" : "$") + Self.mathSource(reader, closing: display ? "$$" : "$")
            case "{":
                reader.index += 1
                let group = reader.balanced()
                // A group around statements, as in `{ \STATE … }`, scopes only fonts in TeX: read the statements.
                if Self.holdsStatements(Self.controlWords(in: group), isStructural: isStructural), StackSpace.hasRoom,
                    document.depth < LaTeXDocument.maximumDepth
                {
                    let nested = LaTeXReader(group, document: document, isBlock: reader.isBlock)
                    nested.floatKind = reader.floatKind
                    document.depth += 1
                    scanPseudocode(nested, builder, isStructural: isStructural, handle: handle)
                    document.depth -= 1
                } else {
                    builder.pending += "{" + group + "}"
                }
            case "\\":
                let token = reader.controlToken()
                let name = String(token.dropFirst())
                let after = reader.index
                // A size environment around the statements, as in `\begin{small} \KwIn{…} …`, only sets the type.
                if name == "begin", let body = sizedStatements(reader, isStructural: isStructural) {
                    let nested = LaTeXReader(body, document: document, isBlock: reader.isBlock)
                    nested.floatKind = reader.floatKind
                    document.depth += 1
                    scanPseudocode(nested, builder, isStructural: isStructural, handle: handle)
                    document.depth -= 1
                    continue
                }
                if isStructural(name) {
                    // Each structural command charges the document's allowance, as a macro expansion does.
                    guard document.reserveExpansion() else {
                        builder.pending += token
                        builder.exhausted = true
                        continue
                    }
                    if handle(name, reader) { continue }
                }
                if token == "\\(" || token == "\\[" {
                    builder.pending += token + Self.mathSource(reader, closing: token == "\\(" ? ")" : "]")
                    continue
                }
                reader.index = after
                if name.first?.isLetter == true, expandsToPseudocode(name, isStructural: isStructural) {
                    reader.skipSpacesAfterControlWord()
                    reader.retireMacroFrames()
                    _ = reader.handleMacro(name)
                    continue
                }
                builder.pending += token
            default:
                builder.pending.append(character)
                reader.index += 1
            }
        }
    }

    /// The body of a size environment that holds statements, read past its end; `nil` leaves the reader unmoved.
    private func sizedStatements(_ reader: LaTeXReader, isStructural: (String) -> Bool) -> String? {
        let start = reader.index
        guard let name = reader.argument()?.trimmingCharacters(in: .whitespaces), LaTeXSymbols.sizes[name] != nil,
            StackSpace.hasRoom, document.depth < LaTeXDocument.maximumDepth
        else {
            reader.index = start
            return nil
        }
        let body = reader.environmentBody(name)
        guard Self.holdsStatements(Self.controlWords(in: body), isStructural: isStructural) else {
            reader.index = start
            return nil
        }
        return body
    }

    /// A document macro whose replacement holds pseudocode structure, such as `\newcommand{\Input}{\item[…]}`,
    /// is expanded before reading, as TeX would. Other macros stay in the text for the inline reader.
    private func expandsToPseudocode(_ name: String, isStructural: (String) -> Bool) -> Bool {
        guard let macro = document.macros[name], macro.primitive == nil else { return false }
        return Self.holdsStatements(Self.controlWords(in: macro.body), isStructural: isStructural)
    }

    /// Commands that can stay inside a statement's text do not make a group or a macro part of the structure.
    private static func holdsStatements(_ words: Set<String>, isStructural: (String) -> Bool) -> Bool {
        words.contains { $0 == "item" || isStructural($0) && !["label", "caption", "begin"].contains($0) }
    }

    /// The control words in a stretch of source, including `\\;`, algorithm2e's statement end.
    static func controlWords(in source: String) -> Set<String> {
        var words: Set<String> = []
        var word = ""
        var inName = false
        for character in source {
            if inName, character.isASCII, character.isLetter {
                word.append(character)
                continue
            }
            if inName {
                if !word.isEmpty { words.insert(word) } else if character == ";" { words.insert(";") }
            }
            inName = character == "\\" && !(inName && word.isEmpty)
            word = ""
        }
        if inName, !word.isEmpty { words.insert(word) }
        return words
    }

    /// Read an algorithm2e definition's text against the document's allowance. A definition that reaches itself
    /// again would branch without end, as it would in TeX: it stops there and prints its name.
    private func expandingDefinition(_ name: String, _ source: String, _ html: () -> String) -> String {
        guard !document.expandingPseudocodeDefinitions.contains(name) else {
            document.stopExpanding(.depth)
            return HTML.escape("\\" + name)
        }
        guard document.reserveExpansion(characters: source.utf8.count) else { return HTML.escape("\\" + name) }
        document.expandingPseudocodeDefinitions.insert(name)
        defer { document.expandingPseudocodeDefinitions.remove(name) }
        return html()
    }

    private func pushPseudocodeBlock(_ builder: PseudocodeBuilder, _ kind: String) {
        guard builder.open.count < LaTeXPseudocode.maximumOpenBlocks else {
            document.stopExpanding(.depth)
            builder.exhausted = true
            return
        }
        builder.push(kind)
    }

    /// The source of a formula up to its closing delimiter, which is consumed too. Escaped characters stay paired.
    static func mathSource(_ reader: LaTeXReader, closing: String) -> String {
        var text = ""
        let close = Array(closing)
        while let character = reader.peek() {
            if character == "%" {
                // A delimiter in a comment does not close the formula, as in TeX.
                while let comment = reader.peek(), comment != "\n" {
                    text.append(comment)
                    reader.index += 1
                }
                continue
            }
            if character == "\\" {
                reader.index += 1
                guard let next = reader.peek() else {
                    text.append(character)
                    break
                }
                reader.index += 1
                if close.count == 1, close[0] != "$", next == close[0] { return text + "\\" + String(next) }
                text += "\\" + String(next)
                continue
            }
            if close == ["$"], character == "$" {
                reader.index += 1
                return text + "$"
            }
            if close == ["$", "$"], character == "$", reader.peek(1) == "$" {
                reader.index += 2
                return text + "$$"
            }
            text.append(character)
            reader.index += 1
        }
        return text
    }

    private func startPseudocodeStatement(_ builder: PseudocodeBuilder, _ kind: PseudocodeBuilder.Pending) {
        finishPseudocodeLine(builder)
        builder.kind = kind
    }

    private func attachPseudocodeComment(_ builder: PseudocodeBuilder, _ html: String) {
        if case .none = builder.kind, builder.pending.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !builder.code.lines.isEmpty
        {
            let last = builder.code.lines.count - 1
            builder.code.lines[last].comment = (builder.code.lines[last].comment.map { $0 + " " } ?? "") + html
            return
        }
        builder.comment = (builder.comment.map { $0 + " " } ?? "") + html
    }

    /// End the statement being collected. Text before the first statement prints only if it shows something.
    private func finishPseudocodeLine(_ builder: PseudocodeBuilder) {
        let source = builder.pending
        let kind = builder.kind
        builder.pending = ""
        builder.kind = .none
        switch kind {
        case .none:
            guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || builder.comment != nil else {
                return
            }
            let html = pseudocodeTextHTML(source)
            guard Self.showsText(html) || builder.comment != nil else { return }
            // algorithm2e has no statement command: any text is a statement.
            pseudocodeLine(builder, [.text(html)], numbered: builder.numberDelimiter.isEmpty)
        case .statement(let lead):
            pseudocodeLine(builder, lead, numbered: true, source: source)
        case .unnumbered:
            pseudocodeLine(builder, [], numbered: false, source: source)
        case .labelled(let label):
            pseudocodeLine(builder, label.isEmpty ? [] : [.keyword(label)], numbered: false, source: source)
        }
    }

    /// Add one line. Its number is assigned before its text is read, so a `\label` in the text names the line.
    private func pseudocodeLine(
        _ builder: PseudocodeBuilder, _ parts: [LaTeXPseudocode.Line.Part], numbered: Bool, comment: String? = nil,
        source: String? = nil
    ) {
        guard !builder.exhausted else {
            builder.pending = (source ?? "") + builder.pending
            return
        }
        guard builder.lineCount < LaTeXPseudocode.maximumLines, document.reserveExpansion(characters: 64) else {
            if builder.lineCount >= LaTeXPseudocode.maximumLines { document.stopExpanding(.calls) }
            builder.exhausted = true
            // The parts are already read: keep them, with the statement's text as source, on one last line.
            let text = (source ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !parts.isEmpty || !text.isEmpty {
                builder.code.lines.append(
                    .init(
                        depth: builder.depth, parts: parts + (text.isEmpty ? [] : [.text(HTML.escape(text))]),
                        number: nil, id: nil, comment: nil))
            }
            return
        }
        builder.lineCount += 1
        var number: String?
        var id: String?
        let counts = numbered && (builder.numberDelimiter.isEmpty ? document.pseudocode.numbersLines : true)
        if counts || numbered && builder.forceNumber {
            builder.counter += 1
            let every = builder.numberDelimiter.isEmpty ? 1 : builder.every
            if every > 0, builder.counter % every == 0 || builder.forceNumber {
                number = String(builder.counter)
            }
            if every > 0, builder.labelsLines {
                let anchor = document.counters.anchor("alg-line", suffix: String(builder.counter))
                id = anchor
                document.labelTarget = (String(builder.counter), anchor)
            }
        }
        if numbered { builder.forceNumber = false }
        var parts = parts
        if let source {
            let html = pseudocodeTextHTML(source)
            if !html.isEmpty { parts.append(.text(html)) }
        }
        let notes = [comment, builder.comment].compactMap { $0 }
        builder.comment = nil
        builder.code.lines.append(
            .init(
                depth: builder.depth, parts: parts, number: number, id: id,
                comment: notes.isEmpty ? nil : notes.joined(separator: " ")))
    }

    private func flushPseudocodeChunk(_ builder: PseudocodeBuilder) {
        guard !builder.code.lines.isEmpty else { return }
        builder.chunks.append(builder.code.render())
        builder.code.lines = []
    }

    private func pseudocodeHTML(_ builder: PseudocodeBuilder) -> String {
        flushPseudocodeChunk(builder)
        return builder.chunks.joined()
    }

    static func showsText(_ html: String) -> Bool {
        if html.contains("<svg") || html.contains("<img") { return true }
        let text = html.replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Parts

    private func pseudocodeText(_ source: String) -> LaTeXPseudocode.Line.Part {
        .text(pseudocodeTextHTML(source))
    }

    private func pseudocodeTextHTML(_ source: String) -> String {
        inline(source).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// algorithmicx keywords print through their `\algorithmic…` macros, which a document may redefine.
    private func keyword(_ word: String) -> LaTeXPseudocode.Line.Part {
        .keyword(keywordHTML("algorithmic" + word))
    }

    private func keywordHTML(_ macro: String) -> String {
        if document.macros[macro] != nil { return inline("\\" + macro) }
        return boldKeyword(Self.pseudocodeKeywords[macro] ?? macro)
    }

    private func keyword2e(_ word: String) -> LaTeXPseudocode.Line.Part {
        if let source = document.pseudocode.renamedWords[word] { return keywordHTMLPart(source) }
        // algorithm2e ends every block with the same word unless \SetKwIF names the end of a condition.
        return .keyword(boldKeyword(word == "end if" ? "end" : word))
    }

    private func remarkHTML(_ opening: String, _ text: String, _ closing: String) -> String {
        let words = [inline(opening), inline(text), inline(closing)].filter { !$0.isEmpty }.joined(separator: " ")
        return "<span class=\"latex-pseudocode-remark\">\(words)</span>"
    }

    private func keywordHTML2e(_ text: String) -> String {
        "<b class=\"latex-pseudocode-keyword\">\(inline(text))</b>"
    }

    /// A keyword given as LaTeX source, as algorithm2e's definitions do.
    private func keywordHTMLPart(_ source: String) -> LaTeXPseudocode.Line.Part {
        let html = inline(source)
        return .keyword(html.isEmpty ? "" : "<b class=\"latex-pseudocode-keyword\">\(html)</b>")
    }

    private func boldKeyword(_ text: String) -> String {
        "<b class=\"latex-pseudocode-keyword\">\(HTML.escape(text))</b>"
    }

    private func commentHTML(_ source: String, marker: String?) -> String {
        if document.macros["algorithmiccomment"] != nil {
            return inline("\\algorithmiccomment{" + source + "}")
        }
        let text = inline(source)
        return marker.map { HTML.escape($0) + text } ?? "{" + text + "}"
    }

    private func procedureName(
        _ name: String, arguments: String?, parentheses: Bool = true
    ) -> String {
        let title = "<span class=\"latex-pseudocode-name\">\(inline(name))</span>"
        guard parentheses else { return title }
        return title + "(" + inline(arguments ?? "") + ")"
    }

    private func markerSource(_ marker: String, _ text: String) -> String {
        "\\" + marker + "{" + text + "}"
    }

    private func functionSource(_ name: String, _ reader: LaTeXReader) -> String {
        reader.skipSpaces()
        guard reader.peek() == "{" else { return "{\\textsc{" + name + "}}" }
        return "\\" + functionMarker + "{" + name + "}{" + (reader.argument() ?? "") + "}"
    }
}

extension LaTeXPseudocode.Line.Part {
    var html: String {
        switch self {
        case .keyword(let html), .text(let html): html
        }
    }
}

extension LaTeXPseudocode {
    /// The listing as HTML: one block per line, the number in its own column, the indentation by depth.
    func render() -> String {
        let numbered = lines.contains { $0.number != nil }
        var classes = ["latex-pseudocode"]
        if numbered { classes.append("latex-pseudocode-numbered") }
        if rules == .vertical { classes.append("latex-pseudocode-vlined") }
        var html = "<div class=\"\(classes.joined(separator: " "))\">\n"
        for line in lines {
            let id = line.id.map { " id=\"\(HTML.escape($0))\"" } ?? ""
            html +=
                "<div class=\"latex-pseudocode-line\"\(id) data-depth=\"\(line.depth)\" style=\"--latex-pseudocode-depth: \(line.depth)\">"
            if numbered {
                html += "<span class=\"latex-pseudocode-number\">"
                if let number = line.number { html += HTML.escape(number + numberDelimiter) }
                html += "</span>"
            }
            if rules == .vertical, line.depth > 0 {
                html +=
                    "<span class=\"latex-pseudocode-rules\">"
                    + String(repeating: "<span></span>", count: line.depth) + "</span>"
            }
            let text = line.parts.map(\.html).filter { !$0.isEmpty }.joined(separator: " ")
            html += "<span class=\"latex-pseudocode-text\">\(text)</span>"
            if let comment = line.comment {
                html += "<span class=\"latex-pseudocode-comment\">\(comment)</span>"
            }
            html += "</div>\n"
        }
        return html + "</div>\n"
    }
}
