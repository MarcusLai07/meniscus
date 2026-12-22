import Foundation
import Testing
@testable import BarModel

@Suite struct MailTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func row(_ values: String...) -> String { values.joined(separator: "\u{1F}") }

    @Test func aListNewestFirst() {
        let answer = [row("A", "one", "Work", "true", "INBOX", "Archive", "Deleted Items"), row("M", "one", "7", "-600"), row("M", "one", "9", "-60"),
                      row("A", "two", "Home", "false", "INBOX"), row("M", "two", "3", "-6,0E+2"), row("M", "two", "x", "-1"), row("E", "two", "-1712")].joined(separator: "\u{1E}") + "\n"
        let list = MailRules.list(answer, now: now)
        #expect(list.accounts.map(\.name) == ["Work", "Home"])
        #expect(list.accounts[0].archive == "Archive" && list.accounts[0].bin == .mailbox("Deleted Items"))
        #expect(list.accounts[1].archive == nil && list.accounts[1].bin == nil)
        #expect(list.heads.map(\.key.id) == [9, 7, 3])
        #expect(list.heads.first?.date == now.addingTimeInterval(-60))
        #expect(list.failed == 1)
        #expect(MailRules.list("", now: now) == MailList())
    }

    @Test func theArchiveDiffersByAccount() {
        #expect(MailRules.archive(["INBOX", "[Gmail]/All Mail", "[Gmail]/Trash"]) == "[Gmail]/All Mail")
        #expect(MailRules.archive(["INBOX", "Projects/Archive", "Archive"]) == "Archive")
        #expect(MailRules.archive(["INBOX", "Archived receipts"]) == nil)
        #expect(MailRules.bin(["INBOX", "Deleted Messages"], deleteGoesToBin: false) == .mailbox("Deleted Messages"))
        #expect(MailRules.bin(["INBOX"], deleteGoesToBin: true) == .delete)
        #expect(MailRules.bin(["INBOX"], deleteGoesToBin: false) == nil)
    }

    @Test func senders() {
        #expect(MailRules.sender("Ana Example <Ana@Example.org>") == ("Ana Example", "ana@example.org"))
        #expect(MailRules.sender("\"Example, Ana\" <ana@example.org>") == ("Example, Ana", "ana@example.org"))
        #expect(MailRules.sender("ana@example.org") == ("ana@example.org", "ana@example.org"))
        #expect(MailRules.sender("<ana@example.org>") == ("ana@example.org", "ana@example.org"))
        #expect(MailRules.sender("ana@example.org (Ana)") == ("Ana", "ana@example.org"))
        #expect(MailRules.sender("") == ("Unknown", ""))
    }

    @Test func details() {
        let answer = [row("D", "one", "7", "A <a@example.org>", "Hello\nthere", "1", "first\n\nsecond"), row("D", "one", "8", "b@example.org", "", "0", "")].joined(separator: "\u{1E}")
        let found = MailRules.details(answer)
        #expect(found[MailKey("one", 7)] == MailDetail(name: "A", address: "a@example.org", subject: "Hello there", preview: "first second"))
        #expect(found[MailKey("one", 8)] == MailDetail(name: "b@example.org", address: "b@example.org", subject: "No subject"))
    }

    @Test func bodiesWithoutGapsAndNeverTooLong() {
        #expect(MailRules.body("\n\nHello  \r\n\n\n\n\u{FFFC}\nBye\n\n") == "Hello\n\nBye")
        #expect(MailRules.body(String(repeating: "abcde\n", count: 1000), limit: 12) == "abcde\nabcde\n…")
        #expect(MailRules.body(String(repeating: "x", count: 100_000), limit: 10) == "xxxxxxxxxx\n…")
    }

    @Test func smallThings() {
        #expect(MailRules.badge(0) == nil && MailRules.badge(3) == "3" && MailRules.badge(120) == "99+")
        #expect(MailRules.initial("«ana»") == "A" && MailRules.initial("…") == "?")
        #expect(MailRules.colour("a@example.org", of: 4) == MailRules.colour("a@example.org", of: 4))
        #expect(MailRules.colour("a", of: 0) == 0)
        #expect(MailRules.addresses("A@Example.org, b@example.org;\n<a@example.org> nobody") == ["a@example.org", "b@example.org"])
    }

    @Test func nobodyOpensTheTileUntilThereArePeople() {
        #expect(MailAnnounce.chosen(nil, people: []) == .nobody)
        #expect(MailAnnounce.chosen(nil, people: ["a@example.org"]) == .people)
        #expect(MailAnnounce.chosen("nobody", people: ["a@example.org"]) == .nobody)
        #expect(MailAnnounce.people.wants("A@example.org", people: ["a@example.org"]))
        #expect(!MailAnnounce.people.wants("b@example.org", people: ["a@example.org"]))
        #expect(MailAnnounce.everyone.wants("b@example.org", people: []))
    }

    @Test func whatWasThereAtTheStartIsNotNews() {
        var news = MailNews()
        func head(_ id: Int, _ ago: Double) -> MailHead { MailHead(MailKey("one", id), now.addingTimeInterval(-ago)) }
        #expect(news.take([head(1, 10)], now: now).isEmpty)
        #expect(news.take([head(2, 5), head(1, 10), head(3, 90000)], now: now).map(\.key.id) == [2])
        #expect(news.take([], now: now).isEmpty)
        // Back after being read or moved: still not new.
        #expect(news.take([head(2, 5)], now: now).isEmpty)
    }
}
