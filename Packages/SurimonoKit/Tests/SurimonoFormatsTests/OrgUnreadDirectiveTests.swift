import Testing

@testable import SurimonoFormats

struct OrgUnreadDirectiveTests {
    private let source = """
        #+TITLE: 架空の記録
        #+SETUPFILE: setup.org
        #+include: "part.org" :lines "1-3"
        #+BEGIN_SRC text
        #+END_EXAMPLE
        #+INCLUDE: "example.org"
        #+END_SRC
        本文。
        """

    @Test("Org の SETUPFILE と INCLUDE は、読んだ指示だけを読まなかった参照として知らせる")
    func directivesAreReported() {
        let fragment = OrgConverter.convert(source)
        let prefix = OrgConverter.unreadDirectiveIssuePrefix
        #expect(fragment.readingIssues == [prefix + "setup.org", prefix + "part.org"])
    }

    @Test("Org の SETUPFILE と INCLUDE の行は、紙に原文のまま残し、コードの中の同じ書き方はコードのまま")
    func directivesStayOnPaper() {
        let body = OrgConverter.convert(source).body
        #expect(body.contains("<p class=\"org-unread-directive\">#+SETUPFILE: setup.org</p>"))
        #expect(
            body.contains(
                "<p class=\"org-unread-directive\">#+include: &quot;part.org&quot; :lines &quot;1-3&quot;</p>"))
        #expect(!body.contains("<p class=\"org-unread-directive\">#+INCLUDE: &quot;example.org&quot;"))
        #expect(body.contains("example.org"))
    }

    @Test("脚注のラベルの後ろの INCLUDE は本文として残して知らせず、独立した INCLUDE の行だけを知らせる")
    func footnoteTextIsNotADirective() {
        let source = """
            参照[fn:note]

            [fn:note] #+INCLUDE: example.org

            #+INCLUDE: "real.org"
            """
        let fragment = OrgConverter.convert(source)
        #expect(fragment.readingIssues == [OrgConverter.unreadDirectiveIssuePrefix + "real.org"])
        let notes = fragment.body.components(separatedBy: "<section class=\"footnotes\">").last ?? ""
        #expect(notes.contains("#+INCLUDE: example.org"))
        #expect(!notes.contains("org-unread-directive"))
    }

    @Test("指示の行は字下げと続いた空白も含めて原文のまま残す")
    func directiveLineKeepsItsSpaces() {
        let body = OrgConverter.convert("  #+INCLUDE: \"my  chapter.org\"\n本文。").body
        #expect(body.contains("<p class=\"org-unread-directive\">  #+INCLUDE: &quot;my  chapter.org&quot;</p>"))
    }
}
