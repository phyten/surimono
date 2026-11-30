import Foundation
import Testing

@testable import SurimonoFormats

/// A manuscript's own macro file next to it (`\usepackage{mymacros}` reading `mymacros.sty`): its definitions are
/// read, nothing else in it is run, and the commands the reader already knows keep their meaning.
struct LaTeXLocalPackageTests {
    private final class Reads: @unchecked Sendable {
        // Written on the converter's own thread while the test waits for it.
        var urls: [URL] = []
    }

    private static let folder = URL(fileURLWithPath: "/virtual/paper")

    private func convert(
        _ source: String, files: [String: String], probes: @escaping @Sendable (URL) -> Bool = { _ in true },
        reads: Reads = Reads()
    ) -> (body: String, report: LaTeXConversionReport) {
        let contents = files
        let result = LaTeXConverter.convertWithReport(
            source, documentURL: Self.folder.appending(path: "main.tex"),
            canProbePictureFallback: probes,
            readFile: { url in
                reads.urls.append(url)
                let relative = url.standardizedFileURL.path.replacingOccurrences(of: Self.folder.path + "/", with: "")
                return contents[relative].map { Data($0.utf8) }
            })
        return (result.fragment.body, result.report)
    }

    private func formulaFailures(_ report: LaTeXConversionReport) -> [LaTeXDiagnostic] {
        report.diagnostics.filter { $0.kind == .formula }
    }

    @Test("文書の隣の自作 .sty で定義した命令を数式で使える")
    func definitionsFromOwnPackage() {
        let sty = #"""
            \NeedsTeXFormat{LaTeX2e}\ProvidesPackage{mymacros}
            \newcommand{\cO}{\mathcal{O}}
            \DeclareMathOperator{\Tr}{Tr}
            \def\RR{\mathbb{R}}
            \DeclarePairedDelimiter\abs{\lvert}{\rvert}
            \let\eps\varepsilon
            """#
        let (body, report) = convert(
            #"\documentclass{article}\usepackage{amsmath,mymacros}\begin{document}$\cO(\Tr A) \in \RR, \abs{\eps}$\end{document}"#,
            files: ["mymacros.sty": sty])
        #expect(formulaFailures(report).isEmpty)
        #expect(!body.contains("math-error"))
    }

    @Test("自作 .sty の版面・表題・本文の命令は使わず、読み取りが知っている命令を置き換えない")
    func onlyDefinitionsAreRead() {
        let sty = #"""
            \renewcommand{\maketitle}{REPLACED TITLE}
            \renewcommand{\section}[1]{REPLACED SECTION}
            \geometry{margin=0pt}\pagestyle{empty}
            \AtBeginDocument{SHOULD NOT PRINT}
            \newcommand{\keywords}[1]{\gdef\@keywords{#1}}
            Stray text in the package.
            """#
        let (body, _) = convert(
            #"""
            \documentclass{article}\usepackage{mymacros}\title{Real Title}
            \begin{document}\maketitle\section{Intro}\keywords{Alpha beta}\end{document}
            """#,
            files: ["mymacros.sty": sty])
        #expect(body.contains("Real Title") && body.contains("Intro"))
        #expect(!body.contains("REPLACED") && !body.contains("SHOULD NOT PRINT") && !body.contains("Stray text"))
        // The definition would swallow the argument into an internal macro; the text stays on the paper.
        #expect(body.contains("Alpha beta"))
    }

    @Test("学会のスタイルとして認識するパッケージと、標準パッケージと同名のローカル .sty は読まない")
    func knownPackagesAreNotRead() {
        let definition = #"\newcommand{\cO}{\mathcal{O}}"#
        for package in ["neurips_2024", "newtxmath", "algorithmic", "conf/arydshln"] {
            let (_, report) = convert(
                "\\documentclass{article}\\usepackage{\(package)}\\begin{document}$\\cO$\\end{document}",
                files: ["\(package).sty": definition])
            #expect(formulaFailures(report).count == 1, "\(package)")
        }
    }

    @Test("入れ子の自作 .sty も読み、条件分岐は選ばれた枝の定義だけを使う")
    func nestedPackagesAndConditionals() {
        let outer = #"""
            \RequirePackage{amsmath}\RequirePackage{inner}
            \newif\ifdark@mode
            \ifdark@mode\newcommand{\cX}{\mathrm{dark}}\else\newcommand{\cX}{\mathcal{X}}\fi
            \@ifundefined{cY}{\newcommand{\cY}{\mathcal{Y}}}{}
            """#
        let (body, report) = convert(
            #"\documentclass{article}\usepackage{outer}\begin{document}$\cB + \cX + \cY$\end{document}"#,
            files: ["outer.sty": outer, "inner.sty": #"\newcommand{\cB}{\mathcal{B}}"#])
        #expect(formulaFailures(report).isEmpty)
        #expect(!body.contains("math-error"))
    }

    @Test("@ を含む補助マクロと \\@ifnextchar・\\@ifstar を使う定義を数式で展開する")
    func internalHelpers() {
        let sty = #"""
            \newcommand{\E}{\@ifnextchar_{\E@sub}{\E@nosub}}
            \def\E@sub_#1{\mathbb{E}_{#1}}
            \def\E@nosub{\mathbb{E}}
            \newcommand{\nrm}{\@ifstar{\nrm@star}{\nrm@plain}}
            \newcommand{\nrm@star}[1]{\lVert #1\rVert}
            \newcommand{\nrm@plain}[1]{\left\lVert #1\right\rVert}
            """#
        let (body, report) = convert(
            #"\documentclass{article}\usepackage{mymacros}\begin{document}$\E_x X + \E Y + \nrm*{v} + \nrm{w}$\end{document}"#,
            files: ["mymacros.sty": sty])
        #expect(formulaFailures(report).isEmpty)
        #expect(!body.contains("math-error"))
    }

    @Test("\\makeatletter の後の \\def\\abs{\\@ifstar…} で入れ替えた区切りを数式で使える")
    func starSwapInDocument() {
        let (body, report) = convert(
            #"""
            \documentclass{article}\usepackage{mathtools}
            \DeclarePairedDelimiter\abs{\lvert}{\rvert}
            \makeatletter\let\oldabs\abs\def\abs{\@ifstar{\oldabs}{\oldabs*}}\makeatother
            \begin{document}$\abs{x} + \abs*{y}$\end{document}
            """#,
            files: [:])
        #expect(formulaFailures(report).isEmpty)
        #expect(!body.contains("math-error"))
    }

    @Test("サンドボックスで許可のない場所の .sty は読まず、読めない注記も出さない")
    func unprobedFolderIsNotRead() {
        let reads = Reads()
        let (body, report) = convert(
            #"\documentclass{article}\usepackage{amsmath,mymacros}\begin{document}$\cO$\end{document}"#,
            files: ["mymacros.sty": #"\newcommand{\cO}{\mathcal{O}}"#], probes: { _ in false }, reads: reads)
        #expect(formulaFailures(report).count == 1)
        #expect(!reads.urls.contains { $0.pathExtension == "sty" })
        #expect(!body.contains("mymacros"))
    }

    @Test("標準のパッケージの .sty が見つからなくても読めない注記は出さない")
    func missingStandardPackageIsQuiet() {
        let (body, report) = convert(
            #"\documentclass{article}\usepackage{amsmath,booktabs,somethingelse}\begin{document}$x$\end{document}"#,
            files: [:])
        #expect(formulaFailures(report).isEmpty)
        #expect(!body.contains("somethingelse") && !body.contains("could not be read"))
    }

    @Test("数式の中の \\xspace は何もしない")
    func xspaceInMath() {
        let (_, report) = convert(
            #"\documentclass{article}\usepackage{xspace}\newcommand{\cov}{\mathrm{Cov}\xspace}\begin{document}$\cov(x)$ and \cov here\end{document}"#,
            files: [:])
        #expect(formulaFailures(report).isEmpty)
    }

    @Test("数式の中の \\MakeLowercase と \\MakeUppercase は英字だけを変える")
    func caseChangeInMath() throws {
        var expansion = MathExpansion()
        #expect(
            try expansion.expand(#"\MakeLowercase{W\alpha}"#, definitions: "") == #"{w\alpha}"#)
        #expect(try expansion.expand(#"\MakeUppercase{ab}"#, definitions: "") == "{AB}")
        let (_, report) = convert(
            #"""
            \documentclass{article}\let\oldvec\vec\renewcommand{\vec}[1]{\oldvec{\MakeLowercase{#1}}}
            \begin{document}$\vec{W} \in \mathbb{R}^m$\end{document}
            """#,
            files: [:])
        #expect(formulaFailures(report).isEmpty)
    }

    @Test("カーネルの選択の補助命令は展開の時点で選び、SwaTex には渡さない")
    func kernelBranchesExpand() throws {
        var expansion = MathExpansion()
        let definitions = #"\def\pick{\@ifstar{A}{B}}\def\peek{\@ifnextchar[{C}{D}}"#
        #expect(try expansion.expand(#"\pick*\pick x"#, definitions: definitions) == "ABx")
        #expect(try expansion.expand(#"\peek[\peek y"#, definitions: definitions) == "C[Dy")
        #expect(
            try expansion.expand(#"\both"#, definitions: #"\def\both{\@firstoftwo{a}{b}\@secondoftwo{c}{d}}"#)
                == "ad")
    }

    @Test("数式の中の \\scalebox・\\resizebox は中身を元の大きさで描き、\\normalfont は何もしない")
    func graphicBoxesInMath() throws {
        var expansion = MathExpansion()
        #expect(try expansion.expand(#"\scalebox{0.8}{x}+\resizebox{2cm}{!}{y}"#, definitions: "") == "{x}+{y}")
        #expect(try expansion.expand(#"\text{\normalfont O}"#, definitions: "") == #"\text{O}"#)
    }

    @Test("自作 .sty は SwaTex が描ける数式の命令を置き換えない")
    func swatexCommandsKeepTheirMeaning() {
        let sty = #"""
            \let\originalright\right
            \renewcommand{\right}{\aftergroup\egroup\originalright}
            \newcommand{\ket}[2][]{\leftidx{}{\left|#2\right\rangle}{_{#1}}}
            \newcommand{\lp}{\left(}
            """#
        let (body, report) = convert(
            #"\documentclass{article}\usepackage{commands}\begin{document}$\ket{\psi} = \lp a \right)$\end{document}"#,
            files: ["commands.sty": sty])
        #expect(formulaFailures(report).isEmpty)
        #expect(!body.contains("math-error"))
    }

    @Test("自作 .sty が SwaTex の命令を省略可能な引数付きで定義し直したら、その定義で式を組み、[ を引数として読む")
    func optionalArgumentRedefinitionIsRead() {
        let sty = #"""
            \newcommand{\ket}[2][]{\leftidx{}{\left|#2\right\rangle}{_{#1}}}
            """#
        let (body, report) = convert(
            #"\documentclass{article}\usepackage{commands}\begin{document}$\ket[k]{m_a} + \ket{\psi}$\end{document}"#,
            files: ["commands.sty": sty])
        #expect(formulaFailures(report).isEmpty)
        #expect(!body.contains("math-error"))
        // The bracket is the optional argument, never a drawn glyph.
        #expect(!body.contains(">[<"), "\(body.prefix(3000))")
    }

    @Test("自作 .sty の \\providecommand は、SwaTex が描ける数式の命令を任意引数付きでも置き換えない")
    func provideCommandKeepsSwaTexCommand() {
        let sty = #"""
            \RequirePackage{braket}
            \providecommand{\ket}[2][0]{#1+#2}
            """#
        let (body, report) = convert(
            #"\documentclass{article}\usepackage{commands}\begin{document}$\ket{x}$\end{document}"#,
            files: ["commands.sty": sty])
        #expect(formulaFailures(report).isEmpty)
        #expect(body.contains("⟩") && !body.contains(">+<"), "\(body.prefix(2000))")
    }

    @Test("SwaTex が自分で任意引数を読む命令（\\smash など）は、自作 .sty の任意引数付きの定義で置き換えない")
    func optionalReadingSwaTexCommandsKeepTheirMeaning() {
        let sty = #"""
            \newcommand{\smash}[2][]{REPLACED#2}
            """#
        let (body, _) = convert(
            #"\documentclass{article}\usepackage{commands}\begin{document}$\smash[b]{y}$\end{document}"#,
            files: ["commands.sty": sty])
        #expect(!body.contains(">R<") && !body.contains("REPLACED"))
    }

    @Test("bbding を読まない文書では、自作 .sty の \\Checkmark の定義がそのまま使われる")
    func ownCheckmarkWithoutBbding() {
        let (body, _) = convert(
            #"\documentclass{article}\usepackage{commands}\begin{document}\Checkmark\end{document}"#,
            files: ["commands.sty": #"\newcommand{\Checkmark}{\textbf{PASS}}"#])
        #expect(body.contains("PASS") && !body.contains("✓"))
    }

    @Test("自作 .sty が \\RequirePackage{bbding} で読み込んでも、表の欄の \\Checkmark は記号の文字になる")
    func bbdingFromOwnPackage() {
        let (body, _) = convert(
            #"\documentclass{article}\usepackage{marks}\begin{document}\begin{tabular}{c}\Checkmark\end{tabular}\end{document}"#,
            files: ["marks.sty": #"\RequirePackage{bbding}"#])
        #expect(body.contains("✓"))
    }

    @Test("式の空白の後に、本体が空白で始まるマクロが続いても展開できる")
    func spaceBeforeSpacedBody() throws {
        var expansion = MathExpansion()
        #expect(
            try expansion.expand(#"a^n \ind{S}"#, definitions: #"\def\ind#1{ \mathbf{1}\{#1\}}"#, preview: false)
                == #"a^n \mathbf{1}\{S\}"#)
    }

    @Test("制御空白で終わる式（$x\\ $）を描く")
    func trailingControlSpace() {
        let (body, report) = convert(
            #"\documentclass{article}\begin{document}$T_\mathrm{L}\ $ and $\ $ and \[ a \\ b \]\end{document}"#,
            files: [:])
        #expect(formulaFailures(report).isEmpty)
        #expect(!body.contains("math-error"))
    }

    @Test("数式の中の文章の書体の宣言と \\boldmath は、LaTeX と同じく数式では何もしない")
    func textFontDeclarationsInMath() throws {
        var expansion = MathExpansion()
        #expect(try expansion.expand(#"{\boldmath R}+{\sffamily x}"#, definitions: "") == "{R}+{x}")
        #expect(try expansion.expand(#"\text{\sffamily A \scshape b}"#, definitions: "") == #"\text{\sf A b}"#)
    }

    @Test("波括弧で囲んだ大きさ指定の区切り（\\bigg{|}）を描く")
    func bracedSizedDelimiter() throws {
        var expansion = MathExpansion()
        #expect(try expansion.expand(#"\bigg{[} x \bigg{]} \Bigl{|}"#, definitions: "") == #"\bigg[ x \bigg] \Bigl|"#)
        let (_, report) = convert(
            #"\documentclass{article}\begin{document}$\bigg{|}x\bigg{|}$\end{document}"#, files: [:])
        #expect(formulaFailures(report).isEmpty)
    }

    @Test("互いに読み合う .sty と深い入れ子は、1 回ずつ・深さ 8 までで止まる", .timeLimit(.minutes(1)))
    func cyclesAndDepth() {
        var files = [
            "a.sty": #"\RequirePackage{b}\newcommand{\cA}{A}"#, "b.sty": #"\RequirePackage{a}\newcommand{\cB}{B}"#,
        ]
        // A chain p.sty → pp.sty → ppp.sty …, each defining \cp, \cpp, \cppp ….
        for level in 1...20 {
            let name = String(repeating: "p", count: level)
            files[name + ".sty"] = "\\RequirePackage{\(name)p}\\newcommand{\\c\(name)}{P}"
        }
        let reads = Reads()
        let (_, report) = convert(
            #"\documentclass{article}\usepackage{a,p}\begin{document}$\cA\cB\cp$ $\cpppppppppppp$\end{document}"#,
            files: files, reads: reads)
        #expect(reads.urls.filter { $0.lastPathComponent == "a.sty" }.count == 1)
        #expect(!reads.urls.contains { $0.lastPathComponent == "ppppppppp.sty" })
        // Only the formula naming a package beyond the depth limit stays as source.
        #expect(formulaFailures(report).count == 1)
    }

    @Test("amsrefs の \\cite{key}*{注} と \\cites・\\citelist は、注を引用の中に入れて「[1, 注]」にする")
    func amsrefsCitationNotes() {
        let bibliography =
            #"\begin{thebibliography}{9}\bibitem{a} A. Author.\bibitem{b} B. Writer.\end{thebibliography}"#
        let (body, _) = convert(
            #"\documentclass{amsart}\usepackage{amsrefs}\begin{document}"#
                + #"X\cite{a}*{Tag 06NW}. Y\cites{a,b}. Z\citelist{\cite{a}\cite{b}}."#
                + bibliography + #"\end{document}"#,
            files: [:])
        #expect(body.contains(##"[<a href="#bib-1-1">1</a>, Tag 06NW]"##))
        #expect(!body.contains("*Tag") && !body.contains("*{"))
        #expect(
            body.contains(##"Y<span class="latex-cite">[<a href="#bib-1-1">1</a>, <a href="#bib-1-2">2</a>]</span>"##))
        #expect(
            body.contains(##"Z<span class="latex-cite">[<a href="#bib-1-1">1</a>, <a href="#bib-1-2">2</a>]</span>"##))
    }

    @Test("amsrefs を読まない文書の \\cite{key}*{…} は今までどおり")
    func starAfterCiteWithoutAmsrefs() {
        let (body, _) = convert(
            #"\documentclass{article}\begin{document}X\cite{a}*{n}.\begin{thebibliography}{9}\bibitem{a} A.\end{thebibliography}\end{document}"#,
            files: [:])
        #expect(body.contains(##"[<a href="#bib-1-1">1</a>]</span>*n"##))
    }

    @Test("数式の中の \\makebox・\\parbox は中身を文字の箱にし、\\EuScript は筆記体にする")
    func textBoxesInMath() throws {
        var expansion = MathExpansion()
        #expect(try expansion.expand(#"x\makebox{ and }y"#, definitions: "") == #"x\hbox{ and }y"#)
        #expect(try expansion.expand(#"\makebox[2cm]{a}"#, definitions: "") == #"\hbox{a}"#)
        #expect(try expansion.expand(#"\parbox[t]{3cm}{b}+\parbox{1cm}{c}"#, definitions: "") == #"\hbox{b}+\hbox{c}"#)
        #expect(try expansion.expand(#"\EuScript{A}"#, definitions: "") == #"\mathcal{A}"#)
    }

    @Test("定義の中の \\ifmmode は、数式では真の枝を、文字の中では偽の枝を選ぶ")
    func ifmmodeInDefinitions() throws {
        var expansion = MathExpansion()
        let definitions = #"\def\arcm{\ifmmode{}^{\prime}\else$^{\prime}$\fi}"#
        #expect(try expansion.expand(#"42\arcm"#, definitions: definitions, preview: false) == #"42{}^{\prime}"#)
    }

    @Test(".sty の \\csname と \\ifcsname の名前は本文として読まず、表題やファイル読み取りを動かさない")
    func csnameInPackageHasNoEffects() {
        let sty = #"""
            \expandafter\def\csname\title{Hijacked}x\endcsname{y}
            \ifcsname\input{other}z\endcsname\fi
            \expandafter\newcommand\csname cZ\endcsname{\mathcal{Z}}
            """#
        let reads = Reads()
        let (body, _) = convert(
            #"\documentclass{article}\title{Real Title}\usepackage{mymacros}\begin{document}\maketitle\end{document}"#,
            files: ["mymacros.sty": sty, "other.tex": "OTHER"], reads: reads)
        #expect(body.contains("Real Title") && !body.contains("Hijacked"))
        #expect(!reads.urls.contains { $0.lastPathComponent.hasPrefix("other") })
        #expect(!body.contains("OTHER"))
    }

    @Test("展開の予算を使い切った後は .sty を探さず、同じ名前を何度も探さない")
    func packageLookupUsesTheBudget() {
        let exhausted = Reads()
        _ = convert(
            #"\documentclass{article}\def\x{\x\x}\x\usepackage{mymacros}\begin{document}a\end{document}"#,
            files: ["mymacros.sty": #"\newcommand{\cO}{O}"#], reads: exhausted)
        #expect(!exhausted.urls.contains { $0.pathExtension == "sty" })
        let repeated = Reads()
        _ = convert(
            #"\documentclass{article}\usepackage{absent}\usepackage{absent}\RequirePackage{absent}\begin{document}a\end{document}"#,
            files: [:], reads: repeated)
        #expect(repeated.urls.filter { $0.lastPathComponent == "absent.sty" }.count == 1)
    }

    @Test(".sty は組み込みの環境と、文書が定義し直した命令・定理を置き換えない")
    func packageDoesNotOverrideDocument() {
        let first = #"\newcommand{\cQ}{\mathrm{first}}\newenvironment{quote}{REPLACED}{}\newenvironment{boxed}{[}{]}"#
        let second = #"\newcommand{\cQ}{\undefinedInSurimono}\newtheorem{lemma}{PackageLemma}"#
        let (body, report) = convert(
            #"""
            \documentclass{article}\usepackage{first}\renewcommand{\cQ}{\mathrm{mine}}\newtheorem{lemma}{Lemma}
            \usepackage{second}
            \begin{document}\begin{quote}Q\end{quote}\begin{boxed}B\end{boxed}\begin{lemma}L\end{lemma}\(\cQ\)\end{document}
            """#,
            files: ["first.sty": first, "second.sty": second])
        #expect(!body.contains("REPLACED") && body.contains("<blockquote"))
        #expect(body.contains("[B]") || body.contains("[ B]") || body.contains("[B ]"))
        #expect(body.contains("Lemma") && !body.contains("PackageLemma"))
        #expect(formulaFailures(report).isEmpty)
    }

    @Test("\\citelist の途中の \\cite に付いた注は、その文献の直後から動かさない")
    func citeListNoteStaysWithItsKey() {
        let (body, _) = convert(
            #"\documentclass{amsart}\usepackage{amsrefs}\begin{document}X\citelist{\cite{a}*{Theorem 4.9}\cite{b}}."#
                + #"\begin{thebibliography}{9}\bibitem{a} A.\bibitem{b} B.\end{thebibliography}\end{document}"#,
            files: [:])
        #expect(!body.contains(##"<a href="#bib-1-2">2</a>, Theorem 4.9"##))
        #expect(body.contains(##"<a href="#bib-1-1">1</a>, Theorem 4.9]"##))
    }

    @Test("数式の中の箱の任意引数を本文として読まない")
    func boxOptionalArguments() throws {
        var expansion = MathExpansion()
        #expect(try expansion.expand(#"\makebox[2cm][l]{abc}"#, definitions: "") == #"\hbox{abc}"#)
        #expect(try expansion.expand(#"\parbox[t][1cm][s]{3cm}{b}"#, definitions: "") == #"\hbox{b}"#)
        #expect(try expansion.expand(#"\scalebox{2}[1]{x}"#, definitions: "") == "{x}")
        #expect(try expansion.expand(#"\resizebox*{2cm}{!}{y}"#, definitions: "") == "{y}")
        #expect(throws: MathExpansion.Refusal.self) { try expansion.expand(#"\makebox(2,1)[l]{a}"#, definitions: "") }
    }

    @Test("amsrefs と学会誌の jheppub の .sty は読まない")
    func builtInPackagesAreNotRead() {
        for package in ["amsrefs", "jheppub", "jcappub"] {
            let (_, report) = convert(
                "\\documentclass{article}\\usepackage{\(package)}\\begin{document}$\\cO$\\end{document}",
                files: ["\(package).sty": #"\newcommand{\cO}{\mathcal{O}}"#])
            #expect(formulaFailures(report).count == 1, "\(package)")
        }
    }

    @Test(".sty の \\let で作った代入の別名と、任意引数の既定値を含む定義は本文に入れない")
    func statefulAliasesStayInMath() {
        let sty = #"""
            \let\store\def
            \newcommand{\keywords}[1]{\store\kw{#1}}
            \newcommand{\note}[1][\def\kv]{#1}
            """#
        let (body, _) = convert(
            #"\documentclass{article}\usepackage{mymacros}\begin{document}\keywords{Alpha} and \note{Beta}\end{document}"#,
            files: ["mymacros.sty": sty])
        #expect(body.contains("Alpha") && body.contains("Beta"))
    }

    @Test(".sty の条件式・繰り返しから本文の処理に入らず、評価できない式は読み飛ばして後の定義は読む")
    func packageConditionsHaveNoEffects() {
        let sty = #"""
            \ifthenelse{\equal{\title{Changed}}{x}}{\title{Yes}}{\title{No}}
            \ifnum\title{Num}=1 \title{NumYes}\else\title{NumNo}\fi
            \ifodd\title{Odd}1 \fi
            \ifcase\title{Case}0 \title{C0}\or\title{C1}\fi
            \if\title{If}A\title{IfYes}\fi
            \ifnumequal{\title{NE}}{1}{\title{NEY}}{\title{NEN}}
            \foreach \x in {1,2}{\title{Loop}}
            \@for\x:=a,b\do{\title{For}}
            \loop\title{Repeat}\iffalse\repeat
            \whiledo{\equal{\title{W}}{x}}{\title{While}}
            \@ifundefined{cU}{\title{Undefined}\newcommand{\cU}{\mathcal{U}}}{}
            \newcommand{\cO}{\mathcal{O}}
            """#
        let (body, report) = convert(
            #"\documentclass{article}\title{Real Title}\usepackage{mymacros}\begin{document}\maketitle $\cO\cU$\end{document}"#,
            files: ["mymacros.sty": sty])
        #expect(body.contains("Real Title"))
        for word in [
            "Changed", "Yes", "Num", "Odd", "Case", "C0", "C1", "If", "NE", "Loop", "For", "Repeat", "While",
            "Undefined",
        ] {
            #expect(!body.contains(">" + word + "<") && !body.contains(word + "</h1>"), "\(word)")
        }
        #expect(formulaFailures(report).isEmpty)
    }

    @Test(".sty は残りの予算を上限にして読む（readFileUpTo）")
    func packageReadIsBounded() {
        final class Limits: @unchecked Sendable {
            // Written on the converter's thread while the test waits.
            var limits: [Int] = []
            var plainReads: [URL] = []
        }
        let limits = Limits()
        let result = LaTeXConverter.convertWithReport(
            #"\documentclass{article}\usepackage{mymacros}\begin{document}$\cO$\end{document}"#,
            documentURL: Self.folder.appending(path: "main.tex"),
            readFile: { url in
                limits.plainReads.append(url)
                return nil
            },
            readFileUpTo: { url, limit in
                guard url.lastPathComponent == "mymacros.sty" else { return nil }
                limits.limits.append(limit)
                return Data(#"\newcommand{\cO}{\mathcal{O}}"#.utf8)
            })
        #expect(limits.limits.count == 1 && (limits.limits.first ?? .max) <= 8_000_004)
        #expect(!limits.plainReads.contains { $0.pathExtension == "sty" })
        #expect(formulaFailures(result.report).isEmpty)
    }

    @Test(".sty の定理の宣言は組み込みの環境（algorithm）を定理にしない")
    func packageTheoremKeepsBuiltInEnvironment() {
        let (body, _) = convert(
            #"\documentclass{article}\usepackage{mymacros}\begin{document}\begin{algorithm}\caption{Search}x\end{algorithm}\end{document}"#,
            files: ["mymacros.sty": #"\newtheorem{algorithm}{Package Algorithm}"#])
        #expect(!body.contains("Package Algorithm"))
        #expect(body.contains("Search"))
    }

    @Test("注のある \\citelist は、並べ替えるクラスでも注をその文献から離さない")
    func citeListWithNoteIsReadCiteByCite() {
        let (body, _) = convert(
            #"\documentclass{ipsj}\usepackage{amsrefs}\begin{document}X\citelist{\cite{b}\cite{a}*{p. 7}}."#
                + #"\begin{thebibliography}{9}\bibitem{a} A.\bibitem{b} B.\end{thebibliography}\end{document}"#,
            files: [:])
        #expect(!body.contains(##"<a href="#bib-1-2">2</a>, p. 7"##))
        #expect(body.contains(##"<a href="#bib-1-1">1</a>, p. 7"##))
    }

    @Test(".sty の環境は引数を \\begin の直後から読み、条件式から定義済みに見える")
    func packageEnvironmentArguments() {
        let sty = #"""
            \newenvironment{paperbox}[1]{[#1]}{}
            \ifdefined\paperbox\newcommand{\cY}{\mathcal{Y}}\fi
            """#
        let (body, report) = convert(
            #"\documentclass{article}\usepackage{mymacros}\begin{document}\begin{paperbox}{Inside}Body\end{paperbox}{After} $\cY$\end{document}"#,
            files: ["mymacros.sty": sty])
        #expect(body.contains("[Inside]Body"))
        #expect(!body.contains("[After]"))
        #expect(formulaFailures(report).isEmpty)
    }

    @Test("別のフォルダーの .sty が読む同じ名前の .sty を、最初の空振りで諦めない")
    func lookupPerFolder() {
        let (_, report) = convert(
            #"\documentclass{article}\usepackage{a/entry}\usepackage{b/entry}\begin{document}$\cH$\end{document}"#,
            files: [
                "a/entry.sty": #"\RequirePackage{helpers}"#, "b/entry.sty": #"\RequirePackage{helpers}"#,
                "b/helpers.sty": #"\newcommand{\cH}{\mathcal{H}}"#,
            ])
        #expect(formulaFailures(report).isEmpty)
    }

    @Test("名前を読めない \\let・\\def も右辺と本体まで読み、後の定義を落とさない")
    func refusedNamesConsumeTheirDefinition() {
        let sty = #"""
            \def\stem{paperalias}
            \expandafter\let\csname\stem\endcsname\endinput
            \expandafter\def\csname\stem x\endcsname#1{\endinput}
            \newcommand{\cZ}{\mathcal{Z}}
            """#
        let (_, report) = convert(
            #"\documentclass{article}\usepackage{mymacros}\begin{document}$\cZ$\end{document}"#,
            files: ["mymacros.sty": sty])
        #expect(formulaFailures(report).isEmpty)
    }

    @Test("読まない .sty には読み取りの呼び出しもしない")
    func excludedPackagesAreNotOpened() {
        let reads = Reads()
        _ = convert(
            #"\documentclass{article}\usepackage{amsrefs,jheppub,jcappub,newtxmath}\begin{document}x\end{document}"#,
            files: ["amsrefs.sty": "", "jheppub.sty": "", "jcappub.sty": "", "newtxmath.sty": ""], reads: reads)
        #expect(!reads.urls.contains { $0.pathExtension == "sty" })
    }

    @Test("定義の後で \\let が代入の別名にした命令を使う .sty の定義も、本文の引数を消さない")
    func laterAliasMakesDefinitionStateful() {
        let sty = #"""
            \newcommand{\keywords}[1]{\store\kw{#1}}
            \let\store\def
            """#
        let (body, _) = convert(
            #"\documentclass{article}\usepackage{mymacros}\begin{document}\keywords{Alpha}\end{document}"#,
            files: ["mymacros.sty": sty])
        #expect(body.contains("Alpha"))
    }

    @Test(".sty の命令の定義から柱の罫などの版面の設定を読まない")
    func packageDefinitionsDoNotSetThePage() {
        func rule(_ files: [String: String]) -> Double? {
            let result = LaTeXConverter.convertWithReport(
                #"\documentclass{article}\usepackage{fancyhdr,mymacros}\pagestyle{fancy}\begin{document}x\end{document}"#,
                documentURL: Self.folder.appending(path: "main.tex"),
                readFile: { url in files[url.lastPathComponent].map { Data($0.utf8) } })
            return result.fragment.latexClass.map { Double($0.pageNumbers.ruleWidth("headrulewidth")) }
        }
        #expect(rule(["mymacros.sty": #"\renewcommand{\headrulewidth}{3pt}\newcommand{\cO}{O}"#]) == rule([:]))
    }

    @Test(".sty は参照の語や図表の名前を変えない")
    func packageDoesNotRenameReferences() {
        let sty = #"\newcommand{\figureautorefname}{PkgFig}\newcommand{\tablename}{PkgTable}"#
        let (body, _) = convert(
            #"""
            \documentclass{article}\usepackage{hyperref,mymacros}\begin{document}
            \begin{figure}\caption{c}\label{f}\end{figure}\begin{table}\caption{t}\end{table}\autoref{f}\end{document}
            """#,
            files: ["mymacros.sty": sty])
        #expect(!body.contains("PkgFig") && !body.contains("PkgTable"))
    }

    @Test(".sty の \\ifthenelse の \\equal は両辺を展開せずに比べ、読めない式は両方の枝を読み飛ばす")
    func packageEqualDoesNotExpand() {
        let sty = #"""
            \ifthenelse{\equal{\isodd{Changed}}{x}}{\title{Yes}}{\title{No}}
            \ifthenelse{\equal{abc}{abc}}{\newcommand{\cA}{\mathcal{A}}}{}
            \newboolean{flag}
            \ifthenelse{\equal{abc}{abd} \OR \boolean{flag}}{}{\newcommand{\cB}{\mathcal{B}}}
            \ifthenelse{\lengthtest{1pt<2pt}}{\newcommand{\cC}{1}}{\newcommand{\cC}{2}}
            \newcommand{\cO}{\mathcal{O}}
            """#
        let (body, report) = convert(
            #"""
            \documentclass{article}\title{Real Title}\let\isodd\title\usepackage{mymacros}
            \begin{document}\maketitle $\cA\cB\cO$ and $\cC$\end{document}
            """#,
            files: ["mymacros.sty": sty])
        #expect(body.contains("Real Title") && !body.contains("Changed"))
        // \cC is defined in neither branch of the test it cannot read.
        #expect(formulaFailures(report).count == 1)
    }

    @Test(".sty の環境の引数は、閉じる \\end を探す前に \\begin の直後から読む")
    func packageEnvironmentArgumentWithEnd() {
        let sty = #"\newenvironment{paperbox}[1]{[Start]}{[End]}"#
        let (body, _) = convert(
            #"\documentclass{article}\usepackage{mymacros}\begin{document}\begin{paperbox}{\end{paperbox}}Body\end{paperbox} After\end{document}"#,
            files: ["mymacros.sty": sty])
        let start = body.range(of: "[Start]")?.lowerBound
        let text = body.range(of: "Body")?.lowerBound
        let end = body.range(of: "[End]")?.lowerBound
        #expect(start != nil && text != nil && end != nil)
        if let start, let text, let end { #expect(start < text && text < end) }
    }

    @Test(".sty で明示した定理の見出しは、慣例の名前の補完より先に使う")
    func packageTheoremBeforeConventionalName() {
        let (body, _) = convert(
            #"\documentclass{article}\usepackage{mymacros}\begin{document}\begin{lemma}x\end{lemma}\end{document}"#,
            files: ["mymacros.sty": #"\newtheorem*{lemma}{Auxiliary Result}"#])
        #expect(body.contains("Auxiliary Result"))
        #expect(!body.contains("Lemma 1"))
    }

    @Test(".sty の定理が共有する番号は、.sty の定理をたどって同じ列になる")
    func packageTheoremsShareCounters() {
        let sty = #"""
            \newtheorem{paperfact}{Fact}
            \newtheorem{paperclaim}[paperfact]{Claim}
            \newtheorem{paperstep}[paperclaim]{Step}
            """#
        let (body, _) = convert(
            #"""
            \documentclass{article}\usepackage{mymacros}\begin{document}
            \begin{paperfact}a\end{paperfact}\begin{paperclaim}b\end{paperclaim}\begin{paperstep}c\end{paperstep}
            Now \thepaperstep.\end{document}
            """#,
            files: ["mymacros.sty": sty])
        #expect(body.contains("Fact 1") && body.contains("Claim 2") && body.contains("Step 3"))
        #expect(body.contains("Now 3."))
    }

    @Test(".sty の \\loop は対応する \\repeat まで読み飛ばし、定義の本体の \\repeat で止まらない")
    func packageLoopSkipsToItsRepeat() {
        let sty = #"""
            \loop\def\marker{\repeat}\iffalse\repeat
            \newcommand{\cZ}{\mathcal{Z}}
            """#
        let (_, report) = convert(
            #"\documentclass{article}\usepackage{mymacros}\begin{document}$\cZ$\end{document}"#,
            files: ["mymacros.sty": sty])
        #expect(formulaFailures(report).isEmpty)
    }

    @Test("名前を読めない \\def も、コメントの中の { で止まらずに引数の指定と本体を読む")
    func refusedDefinitionSkipsComments() {
        let sty = """
            \\def\\stem{paperalias}
            \\expandafter\\def\\csname\\stem\\endcsname#1 % {
            {#1}
            \\newcommand{\\cZ}{\\mathcal{Z}}
            """
        let (_, report) = convert(
            #"\documentclass{article}\usepackage{mymacros}\begin{document}$\cZ$\end{document}"#,
            files: ["mymacros.sty": sty])
        #expect(formulaFailures(report).isEmpty)
    }

    @Test(".sty の定義を \\let で写した名前も、使う時点で確かめ直す")
    func copiedPackageMacroIsCheckedToo() {
        let sty = #"""
            \newcommand{\keywords}[1]{\store\kw{#1}}
            \let\setkeywords\keywords
            \let\store\def
            """#
        let (body, _) = convert(
            #"\documentclass{article}\usepackage{mymacros}\begin{document}\setkeywords{Alpha}\end{document}"#,
            files: ["mymacros.sty": sty])
        #expect(body.contains("Alpha"))
    }
}
