import Foundation
import Testing
@testable import RephraseCore

@Test func plainMarkupIsNotFormatting() {
    #expect(RichContentDetector.inspect(html: #"<div><p><span style="font-size:14px;font-weight:400">hi</span></p></div>"#, rtf: nil).isEmpty)
}

@Test func detectsTeamsStyleMentions() {
    #expect(RichContentDetector.inspect(html: #"<span itemtype="http://schema.skype.com/Mention" itemscope itemid="0">Max</span>"#, rtf: nil).contains(.mention))
    #expect(RichContentDetector.inspect(html: #"<at id="0">Max</at>"#, rtf: nil).contains(.mention))
}

@Test func detectsFormatting() {
    for html in ["<b>x</b>", "<strong>x</strong>", #"<a href="https://x.y">x</a>"#, "<code>x</code>", "<pre>x</pre>", "<ul><li>x</li></ul>", #"<span style="font-weight: 700">x</span>"#] {
        #expect(RichContentDetector.inspect(html: html, rtf: nil) == .formatting, "\(html)")
    }
}

@Test func detectsRTFBold() {
    #expect(RichContentDetector.inspect(html: nil, rtf: Data(#"{\rtf1\ansi {\b bold} plain}"#.utf8)) == .formatting)
    #expect(RichContentDetector.inspect(html: nil, rtf: Data(#"{\rtf1\ansi plain}"#.utf8)).isEmpty)
}

@Test func nothingToInspect() {
    #expect(RichContentDetector.inspect(html: nil, rtf: nil).isEmpty)
}

@Test func garbageInputReturnsEmpty() {
    #expect(RichContentDetector.inspect(html: "", rtf: Data()).isEmpty)
    #expect(RichContentDetector.inspect(html: nil, rtf: Data([0xFF, 0x00, 0x13, 0x37])).isEmpty)
}
