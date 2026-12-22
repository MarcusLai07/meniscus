import Foundation
import Testing
@testable import BarModel

@Suite struct NotesTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func listedNewestFirst() {
        let answer = ["N\u{1F}a\u{1F}Older\u{1F}-900\u{1F}false", "N\u{1F}b\u{1F}\u{1F}-5\u{1F}true", "N\u{1F}c\u{1F}bad\u{1F}x\u{1F}false"].joined(separator: "\u{1E}")
        let notes = NoteRules.list(answer, now: now)
        #expect(notes.map(\.id) == ["b", "a"])
        #expect(notes[0].name == "New Note" && notes[0].locked)
        #expect(NoteRules.latest(notes, pinned: "b").map(\.id) == ["a"])
        #expect(NoteRules.latest(notes, pinned: nil, count: 1).map(\.id) == ["b"])
    }

    @Test func aBodyAsPlainText() {
        let body = "<div><h1>Packing list</h1></div>\n<div>Charger &amp; cable,&nbsp;&lt;two&gt;<br></div>\n<div><br></div>\n<ul>\n<li>one</li>\n<li><b>two</b> &#8217; &#x41;</li>\n</ul>"
        #expect(NoteRules.plain(body) == "Packing list\nCharger & cable, <two>\n\n• one\n• two ’ A")
    }

    @Test func whatIsNotTextIsLeftOut() {
        #expect(NoteRules.plain("<style>p { x }</style><div>a<img src=\"data:image/png;base64,AAAA>BB\">b</div><script>no()</script>") == "ab")
        #expect(NoteRules.plain("a & b &unknown; 1 < 2") == "a & b &unknown; 1")
        #expect(NoteRules.plain("<div unfinished") == "")
        #expect(NoteRules.plain("") == "")
        #expect(NoteRules.plain(String(repeating: "word ", count: 100_000), limit: 20).count <= 20)
    }

    @Test func theTitleIsNotSaidTwice() {
        #expect(NoteRules.under("Packing list\nCharger", name: "Packing list") == "Charger")
        #expect(NoteRules.under("Charger", name: "Packing list") == "Charger")
        #expect(NoteRules.under("Only", name: "Only") == "")
    }

    @Test func aNewNoteKeepsWhatWasTyped() {
        #expect(NoteRules.html("  \n ") == nil)
        #expect(NoteRules.html("A <b> & \"c\"") == "<div><h1>A &lt;b&gt; &amp; \"c\"</h1></div>")
        #expect(NoteRules.html("Title\n\nsecond \\ line") == "<div><h1>Title</h1></div>\n<div><br></div>\n<div>second \\ line</div>")
        let typed = "Fish & chips\n<two> portions"
        #expect(NoteRules.plain(NoteRules.html(typed)!) == typed)
    }
}
