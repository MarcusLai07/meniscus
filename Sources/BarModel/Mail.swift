// The Mail widget (docs/widgets/mail.md), as far as it can be worked out without Mail: the scripts it is asked with, what
// their answers mean, which mailbox is an account's archive or bin, and which message is news.

import Foundation

public struct MailKey: Hashable, Sendable {
    public var account: String
    /// Mail's own number for a message.
    public var id: Int
    public init(_ account: String, _ id: Int) { (self.account, self.id) = (account, id) }
}

/// Where a binned message goes, never to where it would be gone for good.
public enum MailBin: Equatable, Sendable {
    case mailbox(String)
    /// The account says that what is deleted goes to its bin.
    case delete
}

public struct MailAccount: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// Nil where none can be found: then nothing is offered to archive.
    public var archive: String?
    public var bin: MailBin?
    public init(id: String, name: String, archive: String? = nil, bin: MailBin? = nil) {
        (self.id, self.name, self.archive, self.bin) = (id, name, archive, bin)
    }
}

/// An unread message, before anything of it is read but when it came.
public struct MailHead: Equatable, Sendable {
    public var key: MailKey
    public var date: Date
    public init(_ key: MailKey, _ date: Date) { (self.key, self.date) = (key, date) }
}

public struct MailDetail: Equatable, Sendable {
    public var name: String
    public var address: String
    public var subject: String
    /// Nil until it was asked for.
    public var preview: String?
    public init(name: String, address: String, subject: String, preview: String? = nil) {
        (self.name, self.address, self.subject, self.preview) = (name, address, subject, preview)
    }
}

public struct MailList: Equatable, Sendable {
    public var accounts: [MailAccount] = []
    /// Newest first.
    public var heads: [MailHead] = []
    /// Accounts that didn't answer.
    public var failed = 0
    public init() {}
}

public enum MailRules {
    /// An account's mailbox of a kind, by the names the usual services give it, best first. Compared by the last part of a
    /// path, without regard to case. Names in other languages aren't known, and then there is none.
    static func mailbox(_ names: [String], of wanted: [String]) -> String? {
        for want in wanted {
            let found = names.filter { $0.split(separator: "/").last?.lowercased() == want }
            // The one at the top, if a folder of the person's own has the same name deeper down.
            if let best = found.min(by: { $0.split(separator: "/").count < $1.split(separator: "/").count }) { return best }
        }
        return nil
    }

    public static func archive(_ names: [String]) -> String? { mailbox(names, of: ["archive", "all mail", "archives"]) }

    public static func bin(_ names: [String], deleteGoesToBin: Bool) -> MailBin? {
        if let name = mailbox(names, of: ["trash", "deleted messages", "deleted items", "bin"]) { return .mailbox(name) }
        return deleteGoesToBin ? .delete : nil
    }

    /// "Name <name@place>", "name@place" or "name@place (Name)".
    public static func sender(_ text: String) -> (name: String, address: String) {
        let line = oneLine(text, limit: 200)
        var name = line, address = line
        if let open = line.lastIndex(of: "<"), let close = line[open...].lastIndex(of: ">") {
            address = String(line[line.index(after: open) ..< close])
            name = String(line[..<open])
        } else if let open = line.firstIndex(of: "("), line.hasSuffix(")") {
            address = String(line[..<open])
            name = String(line[line.index(after: open)...].dropLast())
        }
        address = address.trimmingCharacters(in: .whitespaces).lowercased()
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
        if name.isEmpty { name = address.isEmpty ? "Unknown" : address }
        return (String(name.prefix(60)), address)
    }

    public static func initial(_ name: String) -> String {
        name.first(where: { $0.isLetter || $0.isNumber }).map { String($0).uppercased() } ?? "?"
    }

    /// The same for the same sender from one run to the next.
    public static func colour(_ address: String, of count: Int) -> Int {
        count > 0 ? Int(address.unicodeScalars.reduce(UInt32(5381)) { $0 &* 33 &+ $1.value } % UInt32(count)) : 0
    }

    public static func badge(_ count: Int) -> String? { count <= 0 ? nil : count > 99 ? "99+" : "\(count)" }

    /// The addresses typed in: parted by commas, spaces or lines.
    public static func addresses(_ typed: String) -> [String] {
        var seen = Set<String>()
        return typed.lowercased().split(whereSeparator: { $0.isWhitespace || ",;<>".contains($0) })
            .map(String.init).filter { $0.contains("@") && $0.count <= 120 && seen.insert($0).inserted }
    }

    /// The text of a message as a card shows it: as it is, without the gaps a letter from a web page leaves, and no longer
    /// than `limit`.
    public static func body(_ text: String, limit: Int = 8000) -> String {
        var lines: [String] = [], length = 0, cut = text.utf16.count > limit * 2
        for raw in text.prefix(limit * 2).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            var line = String(raw).replacingOccurrences(of: "\u{FFFC}", with: "")
            while line.last?.isWhitespace == true { line.removeLast() }
            if line.isEmpty, lines.last?.isEmpty != false { continue }
            if length + line.count > limit {
                lines.append(String(line.prefix(max(limit - length, 0))))
                cut = true
                break
            }
            lines.append(line)
            length += line.count + 1
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.joined(separator: "\n") + (cut ? "\n…" : "")
    }

    public static func list(_ answer: String, now: Date) -> MailList {
        var list = MailList()
        for row in AppScripting.rows(answer) {
            switch row.first {
            case "A" where row.count >= 4:
                let boxes = Array(row.dropFirst(4).prefix(500))
                list.accounts.append(MailAccount(id: row[1], name: oneLine(row[2], limit: 30), archive: archive(boxes), bin: bin(boxes, deleteGoesToBin: row[3] == "true")))
            case "M" where row.count >= 4:
                guard let id = AppScripting.number(row[2]).flatMap(Int.init(exactly:)), let after = AppScripting.number(row[3]) else { continue }
                list.heads.append(MailHead(MailKey(row[1], id), now.addingTimeInterval(min(after, 0))))
            case "E": list.failed += 1
            default: continue
            }
        }
        list.heads.sort { ($0.date, $0.key.id) > ($1.date, $1.key.id) }
        return list
    }

    public static func details(_ answer: String) -> [MailKey: MailDetail] {
        var found: [MailKey: MailDetail] = [:]
        for row in AppScripting.rows(answer) where row.first == "D" && row.count >= 7 {
            guard let id = AppScripting.number(row[2]).flatMap(Int.init(exactly:)) else { continue }
            let from = sender(row[3]), subject = oneLine(row[4], limit: 150)
            found[MailKey(row[1], id)] = MailDetail(name: from.name, address: from.address, subject: subject.isEmpty ? "No subject" : subject,
                                                    preview: row[5] == "1" ? oneLine(row[6], limit: 160) : nil)
        }
        return found
    }
}

/// Whose new messages open the tile.
public enum MailAnnounce: String, CaseIterable, Sendable {
    case nobody, people, everyone

    /// Until one is chosen: nobody, or the people once there are some.
    public static func chosen(_ stored: String?, people: [String]) -> MailAnnounce {
        stored.flatMap(MailAnnounce.init) ?? (people.isEmpty ? .nobody : .people)
    }

    public func wants(_ address: String, people: [String]) -> Bool {
        switch self {
        case .nobody: false
        case .people: people.contains(address.lowercased())
        case .everyone: true
        }
    }
}

/// Which messages weren't there before. What is unread at the first look isn't news, nor is what is old but turns up late.
public struct MailNews: Sendable {
    private var seen: Set<MailKey>?
    public init() {}

    public mutating func take(_ heads: [MailHead], now: Date) -> [MailHead] {
        guard let before = seen else {
            seen = Set(heads.map(\.key))
            return []
        }
        let new = heads.filter { !before.contains($0.key) && now.timeIntervalSince($0.date) < 3600 }
        seen = before.union(heads.map(\.key))
        return new
    }
}

public enum MailScripts {
    public static let app = "com.apple.mail"
    static let inbox = "mailbox \"INBOX\" of (first account whose id is (item 1 of argv))"

    /// Every account with its mailboxes' names, and for each unread message of its inbox only its number and when it came.
    public static let list = AppScripting.script(for: app, handlers: """
    on heads(accountID, theIDs, theDates, startedAt)
    script held
    property heldIDs : theIDs
    property heldDates : theDates
    end script
    set out to {}
    repeat with n from 1 to count of held's heldIDs
    if n > (count of held's heldDates) then exit repeat
    set end of out to my row({"M", accountID, item n of held's heldIDs, (item n of held's heldDates) - startedAt})
    end repeat
    return my joined(out)
    end heads
    """, body: """
    set startedAt to current date
    set found to {}
    repeat with anAccount in (get every account)
    set theID to ""
    try
    if enabled of anAccount then
    set theID to id of anAccount
    set boxes to name of every mailbox of anAccount
    set end of found to my row({"A", theID, name of anAccount, move deleted messages to trash of anAccount} & boxes)
    set theInbox to mailbox "INBOX" of anAccount
    set unreadIDs to id of (every message of theInbox whose read status is false)
    set unreadDates to date received of (every message of theInbox whose read status is false)
    set end of found to my heads(theID, unreadIDs, unreadDates, startedAt)
    end if
    on error number problem
    if problem is -1743 or problem is -600 then error number problem
    set end of found to my row({"E", theID, problem})
    end try
    end repeat
    return my joined(found)
    """)

    /// For each three arguments, account, number and "1" for the first lines too: who and what.
    public static let details = AppScripting.script(for: app, body: """
    set found to {}
    repeat with n from 1 to (count of argv) by 3
    try
    set theAccount to item n of argv
    set theNumber to (item (n + 1) of argv) as integer
    set wantsText to item (n + 2) of argv
    set theMessage to first message of mailbox "INBOX" of (first account whose id is theAccount) whose id is theNumber
    set theText to ""
    if wantsText is "1" then
    set theText to (content of theMessage) as text
    if (length of theText) > 600 then set theText to text 1 thru 600 of theText
    end if
    set end of found to my row({"D", theAccount, theNumber, sender of theMessage, subject of theMessage, wantsText, theText})
    on error number problem
    if problem is -1743 or problem is -600 or problem is -1712 then error number problem
    end try
    end repeat
    return my joined(found)
    """)

    /// Argument 1 is the account, 2 the message.
    private static func one(_ body: String) -> String {
        AppScripting.script(for: app, body: """
        set theMessage to first message of \(inbox) whose id is ((item 2 of argv) as integer)
        \(body)
        """)
    }

    /// Its text, and it counts as read from here on.
    public static let open = one("""
    set theText to (content of theMessage) as text
    if (length of theText) > 20000 then set theText to text 1 thru 20000 of theText
    set read status of theMessage to true
    return my row({theText})
    """)
    public static let unread = one("set read status of theMessage to false")
    public static let reply = one("""
    reply theMessage opening window true
    activate
    """)
    /// Argument 3 is the mailbox of the same account.
    public static let move = one("move theMessage to mailbox (item 3 of argv) of (first account whose id is (item 1 of argv))")
    public static let delete = one("delete theMessage")

    /// Argument 1 is how many seconds ago the newest one listed came, so that what came since stays unread. The rest are
    /// accounts.
    public static let readAll = AppScripting.script(for: app, body: """
    set limit to (current date) - ((item 1 of argv) as integer)
    repeat with n from 2 to count of argv
    set read status of (every message of mailbox "INBOX" of (first account whose id is (item n of argv)) whose read status is false and date received is less than or equal to limit) to true
    end repeat
    """)

    /// All of them, for trying that they compile.
    public static let all = [list, details, open, unread, reply, move, delete, readAll]
}
