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
}
