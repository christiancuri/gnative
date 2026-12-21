import GNMime
import Testing

@Suite struct SnippetTests {
    @Test func gmailSnippetEntitiesAreDecoded() {
        #expect(HTMLText.decodeSnippet("We&#39;re sure who&#39;s in") == "We're sure who's in")
        #expect(HTMLText.decodeSnippet("Q&amp;A &quot;hi&quot; &lt;b&gt; &#x1F600; &#233;") == "Q&A \"hi\" <b> \u{1F600} \u{E9}")
        #expect(HTMLText.decodeSnippet("plain text, 5 &lt 6 & more") == "plain text, 5 &lt 6 & more")
    }
}
