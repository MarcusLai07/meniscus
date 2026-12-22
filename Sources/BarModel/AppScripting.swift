// What talking to Mail and Notes by script needs that can be worked out without them: how a script is put together, how its
// answer is read, and what went wrong. A script's source is fixed. What comes from a mail, a note or the person is only ever
// handed to it as an argument, so nothing in it can be taken for script.

import Foundation

/// Whether an app can be asked anything just now.
public enum AppAccess: Equatable, Sendable {
    /// It isn't open. It is never opened to be asked.
    case closed
    /// macOS hasn't asked the person yet.
    case ask
    case denied, allowed
}

public enum ScriptFault: Error, Equatable, Sendable {
    case closed, unasked, denied, slow
    /// macOS's own number for it, if it gave one. Its words are left out: they can hold names.
    case failed(Int?)

    public init(stderr: String) {
        switch Self.number(in: stderr) {
        case -600, -609: self = .closed
        case -1743: self = .denied
        case -1744: self = .unasked
        case -1712: self = .slow
        case let number: self = .failed(number)
        }
    }

    /// The last number in brackets: "… execution error: … (-1712)".
    static func number(in text: String) -> Int? {
        guard let open = text.lastIndex(of: "("), let close = text[open...].firstIndex(of: ")") else { return nil }
        return Int(text[text.index(after: open) ..< close])
    }

    public var access: AppAccess? {
        switch self {
        case .closed: .closed
        case .unasked: .ask
        case .denied: .denied
        case .slow, .failed: nil
        }
    }

    public func words(_ app: String) -> String {
        switch self {
        case .closed: "\(app) is closed."
        case .unasked, .denied: "Meniscus isn’t allowed to ask \(app)."
        case .slow: "\(app) is slow to answer."
        case .failed: "\(app) couldn’t do that."
        }
    }
}

public enum AppScripting {
    static let field: Character = "\u{1F}", record: Character = "\u{1E}"

    /// A whole script: `body` runs in the app, with the arguments in `argv`, only while the app is open and never for longer
    /// than `seconds` an event. `handlers` are its own, beside those every script has.
    static func script(for app: String, seconds: Int = 12, handlers: String = "", body: String) -> String {
        """
        on run argv
        if application id "\(app)" is not running then error "closed" number -600
        with timeout of \(seconds) seconds
        tell application id "\(app)"
        \(body)
        end tell
        end timeout
        end run
        \(handlers)
        \(shared)
        """
    }

    /// Makes rows of values, and takes the two marks that part them out of every value.
    static let shared = """
    on cleaned(v)
    if v is missing value then return ""
    set t to v as text
    set AppleScript's text item delimiters to {character id 30, character id 31}
    set parts to text items of t
    set AppleScript's text item delimiters to " "
    set t to parts as text
    set AppleScript's text item delimiters to ""
    return t
    end cleaned
    on row(values)
    set out to {}
    repeat with v in values
    set end of out to my cleaned(contents of v)
    end repeat
    set AppleScript's text item delimiters to character id 31
    set t to out as text
    set AppleScript's text item delimiters to ""
    return t
    end row
    on joined(rows)
    set AppleScript's text item delimiters to character id 30
    set t to rows as text
    set AppleScript's text item delimiters to ""
    return t
    end joined
    """

    /// Hands its arguments back as rows, and asks no app anything: for trying that they arrive as they are.
    public static let echo = """
    on run argv
    with timeout of 5 seconds
    set out to {}
    repeat with a in argv
    set end of out to my row({"v", contents of a})
    end repeat
    return my joined(out)
    end timeout
    end run
    \(shared)
    """

    /// For `osascript`, with the script on its input. A NUL can't be part of an argument.
    public static func arguments(_ values: [String]) -> [String] {
        ["-"] + values.map { $0.replacingOccurrences(of: "\0", with: "") }
    }

    /// The rows of an answer. `osascript` ends it with a line end of its own.
    public static func rows(_ answer: String) -> [[String]] {
        var text = answer[...]
        if text.last == "\n" { text = text.dropLast() }
        return text.split(separator: record).map { $0.split(separator: field, omittingEmptySubsequences: false).map(String.init) }
    }

    /// AppleScript writes a large number as "-6.0E+8", with a comma for the point in some regions.
    static func number(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: ".")).flatMap { $0.isFinite ? $0 : nil }
    }
}

/// One line of something that came from outside: no line ends or runs of spaces, and no longer than `limit`.
public func oneLine(_ text: String, limit: Int) -> String {
    String(text.prefix(limit * 4).split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(limit))
}

/// When something was, shortly: "10:02", "yesterday", "Monday", "3 December".
public enum StampWords {
    public static func stamp(_ date: Date, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if days <= 0 { return date.formatted(style.hour().minute()) }
        if days == 1 { return "yesterday" }
        if days < 7 { return date.formatted(style.weekday(.wide)) }
        style = style.day().month(.wide)
        if calendar.component(.year, from: date) != calendar.component(.year, from: now) { style = style.year() }
        return date.formatted(style)
    }
}
