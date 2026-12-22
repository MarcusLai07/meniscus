// The Notes widget (docs/widgets/notes.md), as far as it can be worked out without Notes: the scripts it is asked with, what
// their answers mean, and a note's body to and from plain text.

import Foundation

public struct NoteItem: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var changed: Date
    /// Then only its name is shown.
    public var locked: Bool
    public init(id: String, name: String, changed: Date, locked: Bool = false) { (self.id, self.name, self.changed, self.locked) = (id, name, changed, locked) }
}

public enum NoteRules {
    /// Newest first. No note's text is read for this.
    public static func list(_ answer: String, now: Date) -> [NoteItem] {
        AppScripting.rows(answer).compactMap { row -> NoteItem? in
            guard row.count >= 5, row[0] == "N", let after = AppScripting.number(row[3]) else { return nil }
            let name = oneLine(row[2], limit: 90)
            return NoteItem(id: row[1], name: name.isEmpty ? "New Note" : name, changed: now.addingTimeInterval(min(after, 0)), locked: row[4] == "true")
        }
        .sorted { ($0.changed, $0.id) > ($1.changed, $1.id) }
    }

    /// The newest beside the pinned one.
    public static func latest(_ notes: [NoteItem], pinned: String?, count: Int = 4) -> [NoteItem] {
        Array(notes.lazy.filter { $0.id != pinned }.prefix(count))
    }

    /// The body of a note, which is HTML, as plain text. Only what notes are made of is known; other tags are dropped.
    public static func plain(_ html: String, limit: Int = 2000) -> String {
        var out = String.UnicodeScalarView(), count = 0
        var rest = html.unicodeScalars[...]
        /// Inside one of these nothing is text.
        var hidden: String?

        func write(_ scalar: Unicode.Scalar) {
            if scalar == " " {
                guard let last = out.last, last != " ", last != "\n" else { return }
            }
            out.append(scalar)
            count += 1
        }
        /// A new line, unless there is one already.
        func end() {
            while out.last == " " { out.removeLast() }
            if !out.isEmpty, out.last != "\n" { write("\n") }
        }

        while let next = rest.first, count < limit {
            if next == "<" {
                rest = rest.dropFirst()
                let closing = rest.first == "/"
                if closing { rest = rest.dropFirst() }
                let name = String(String.UnicodeScalarView(rest.prefix { $0.properties.isAlphabetic || ("0" ... "9").contains($0) })).lowercased()
                // To the end of the tag, past any ">" in quotes.
                var quote: Unicode.Scalar?
                while let inside = rest.popFirst() {
                    if let open = quote {
                        if inside == open { quote = nil }
                    } else if inside == "\"" || inside == "'" {
                        quote = inside
                    } else if inside == ">" { break }
                }
                if let tag = hidden {
                    if closing, name == tag { hidden = nil }
                    continue
                }
                switch name {
                case "style", "script", "head": if !closing { hidden = name }
                case "br":
                    while out.last == " " { out.removeLast() }
                    write("\n")
                case "li":
                    end()
                    if !closing { "• ".unicodeScalars.forEach { out.append($0) } }
                case "div", "p", "h1", "h2", "h3", "ul", "ol", "tr", "table", "blockquote", "pre": end()
                case "td", "th": write(" ")
                default: break
                }
                continue
            }
            rest = rest.dropFirst()
            if hidden != nil { continue }
            if next == "&", let semicolon = rest.prefix(10).firstIndex(of: ";"), let scalar = entity(String(String.UnicodeScalarView(rest[..<semicolon]))) {
                rest = rest[rest.index(after: semicolon)...]
                // A space that was asked for stays one.
                if scalar == "\u{A0}" { out.append(" ") } else { write(scalar) }
            } else if next == "\n" || next == "\r" || next == "\t" || next == " " {
                write(" ")
            } else if next != "\u{FFFC}" {
                write(next)
            }
        }
        var text = String(out)
        while text.contains("\n\n\n") { text = text.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func entity(_ name: String) -> Unicode.Scalar? {
        switch name {
        case "amp": "&"
        case "lt": "<"
        case "gt": ">"
        case "quot": "\""
        case "apos": "'"
        case "nbsp": "\u{A0}"
        default:
            name.hasPrefix("#x") || name.hasPrefix("#X") ? UInt32(name.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init)
                : name.hasPrefix("#") ? UInt32(name.dropFirst()).flatMap(Unicode.Scalar.init) : nil
        }
    }

    /// The text under a note's title, which its body begins with.
    public static func under(_ text: String, name: String) -> String {
        guard let first = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first, !name.isEmpty,
              oneLine(String(first), limit: 90) == name else { return text }
        return String(text.dropFirst(first.count)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A body for a new note of what was typed: the first line is its title. Nil if there is nothing.
    public static func html(_ typed: String) -> String? {
        let text = String(typed.prefix(5000)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated().map { index, line in
            let safe = String(line).replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            return index == 0 ? "<div><h1>\(safe)</h1></div>" : "<div>\(safe.isEmpty ? "<br>" : safe)</div>"
        }
        .joined(separator: "\n")
    }
}

public enum NoteScripts {
    public static let app = "com.apple.Notes"

    /// What the folder of deleted notes is called, in the languages most used. In another, deleted notes are listed too.
    public static let binNames = ["Recently Deleted", "Zuletzt gelöscht", "Suppressions récentes", "Eliminados recientemente", "Eliminati di recente",
                                  "Apagadas recentemente", "Onlangs verwijderd", "最近删除", "最近刪除", "最近削除した項目", "최근 삭제된 항목"]

    /// Every note's id, name, time and lock, without those in a folder named by an argument.
    public static let list = AppScripting.script(for: app, handlers: """
    on listed(theIDs, theNames, theDates, theLocks, binned, startedAt)
    script held
    property heldIDs : theIDs
    property heldNames : theNames
    property heldDates : theDates
    property heldLocks : theLocks
    property heldGone : binned
    end script
    set out to {}
    repeat with n from 1 to count of held's heldIDs
    if n > (count of held's heldNames) or n > (count of held's heldDates) or n > (count of held's heldLocks) then exit repeat
    set theID to item n of held's heldIDs
    if held's heldGone does not contain theID then set end of out to my row({"N", theID, item n of held's heldNames, (item n of held's heldDates) - startedAt, item n of held's heldLocks})
    end repeat
    return my joined(out)
    end listed
    """, body: """
    set startedAt to current date
    set binned to {}
    repeat with n from 1 to count of argv
    repeat with theFolder in (get every folder whose name is (item n of argv))
    set binned to binned & (id of every note of theFolder)
    end repeat
    end repeat
    set noteIDs to id of every note
    set noteNames to name of every note
    set noteDates to modification date of every note
    set noteLocks to password protected of every note
    return my listed(noteIDs, noteNames, noteDates, noteLocks, binned, startedAt)
    """)

    /// The body of the note that argument 1 names; nothing for a locked one.
    public static let body = AppScripting.script(for: app, body: """
    set theNote to note id (item 1 of argv)
    if password protected of theNote then return ""
    set theBody to body of theNote
    if (length of theBody) > 200000 then set theBody to text 1 thru 200000 of theBody
    return my row({theBody})
    """)

    public static let show = AppScripting.script(for: app, body: """
    show note id (item 1 of argv)
    activate
    """)

    /// Argument 1 is its body.
    public static let add = AppScripting.script(for: app, body: "make new note with properties {body:(item 1 of argv)}")

    public static let all = [list, body, show, add]
}
