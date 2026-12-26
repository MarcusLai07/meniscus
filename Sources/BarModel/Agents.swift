// Developer and agents (docs/widgets/agents.md): what Claude Code's hooks, its status line and the shell's line say, and what
// the widget makes of it. All of it comes from outside, so every length and count has a limit. Pure.

import Foundation

public enum AgentLimits {
    /// Of one message. A tool's result can be long.
    public static let message = 4 * 1_048_576
    /// Of everything a question shows. A longer one is left to Claude Code, as it may never be cut short.
    public static let shown = 60_000
    public static let questions = 20, sessions = 40, commands = 10
    /// The script gives up after 600 seconds.
    public static let question: TimeInterval = 590
    public static let session: TimeInterval = 6 * 3600
    /// A session that has waited for longer may be gone without a word.
    public static let waiting: TimeInterval = 3600
    public static let command: TimeInterval = 2 * 3600
}

/// Text from elsewhere, so that nothing in it can hide or turn round what stands beside it.
public enum AgentText {
    public static func visible(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        // A stretch of spaces and line ends, as the lengths of the spaces between the ends.
        var blank = [0]
        func add(_ words: String) { out.append(contentsOf: words.unicodeScalars) }
        // A long run would push what follows out of sight, so it is counted instead. A space at a line's end stays: after
        // a backslash it changes what a command does.
        func flush() {
            func spaces(_ count: Int) -> String { count >= 24 ? "⟨\(count) spaces⟩" : String(repeating: " ", count: count) }
            if blank.count > 5 { add("\(spaces(blank[0]))\n⟨\(blank.count - 2) empty lines⟩\n\(spaces(blank[blank.count - 1]))") } else { add(blank.map(spaces).joined(separator: "\n")) }
            blank = [0]
        }
        for scalar in text.unicodeScalars {
            if scalar == " " { blank[blank.count - 1] += 1; continue }
            if scalar == "\n" { blank.append(0); continue }
            flush()
            if scalar == "\t" { add("⇥   "); continue }
            if isHidden(scalar) { add("⟨U+\(String(format: "%04X", scalar.value))⟩") } else { out.append(scalar) }
        }
        flush()
        return String(out)
    }

    private static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        let properties = scalar.properties
        switch properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned, .surrogate, .spaceSeparator: return true
        default:
            // Letters and marks that draw nothing; the blank braille cell too.
            return properties.isDefaultIgnorableCodePoint && !(0xFE00...0xFE0F).contains(scalar.value) || scalar.value == 0x2800
        }
    }

    /// One line of at most so many characters, for a name. Says where it was cut.
    public static func name(_ text: String, _ most: Int = 48) -> String {
        let line = visible(String(text.prefix(most + 1)).replacingOccurrences(of: "\n", with: " "))
        return text.count > most ? String(line.prefix(most)) + "…" : line
    }

    /// Of a project: the folder's own name, never the way to it.
    public static func folder(_ path: String) -> String {
        let last = path.split(separator: "/").last.map(String.init) ?? ""
        return last.isEmpty ? "a folder" : name(last, 40)
    }
}

/// What a command is called where there is no room, and in what the shell tells: the program, and for one that has
/// subcommands the word after it. Never an argument, which may be a secret.
public enum CommandLabel {
    public static let subcommands: Set<String> = ["brew", "bun", "cargo", "docker", "gh", "git", "go", "kubectl", "make", "npm", "pip", "pip3", "pnpm", "swift", "terraform", "uv", "xcodebuild", "yarn"]
    private static let wrappers: Set<String> = ["sudo", "env", "time", "nice", "nohup", "command", "noglob", "caffeinate"]

    public static func of(_ line: String) -> String {
        // Past a first step into a folder.
        var rest = Substring(line.prefix(400))
        if rest.hasPrefix("cd "), let and = rest.range(of: "&&") { rest = rest[and.upperBound...] }
        var words = rest.split(whereSeparator: \.isWhitespace).map(String.init)[...]
        while let first = words.first, wrappers.contains(first) || isAssignment(first) { words = words.dropFirst() }
        guard let first = words.first, let program = program(first) else { return "a command" }
        guard subcommands.contains(program), let next = words.dropFirst().first, isSubcommand(next) else { return program }
        return "\(program) \(next)"
    }

    static func program(_ word: String) -> String? {
        let name = String(word.split(separator: "/").last ?? "")
        return (1...30).contains(name.count) && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "_.+-".contains($0)) } ? name : nil
    }

    static func isSubcommand(_ word: String) -> Bool {
        (1...16).contains(word.count) && word.first != "-" && word.allSatisfy { $0.isASCII && ($0.isLowercase || $0 == "-") }
    }

    private static func isAssignment(_ word: String) -> Bool { word.contains("=") && word.first != "-" }
}

public struct AgentQuestion: Identifiable, Equatable, Sendable {
    public struct Part: Equatable, Sendable {
        /// Nil for the command itself.
        public var label: String?
        public var text: String
    }

    /// Which connection waits for the answer.
    public var id: Int
    public var session: String
    public var project: String
    public var tool: String
    /// The tool and all it was given, to know the same call again.
    public var call: String
    public var asks: String
    public var parts: [Part]
    /// Claude's own words about why.
    public var quoted: String?
    /// For the tile.
    public var short: String
    public var at: Date

    /// Roughly how many lines it takes on the card, erring on the long side.
    public var lines: Int {
        parts.reduce(0) { sum, part in
            sum + (part.label == nil ? 0 : 1) + part.text.split(separator: "\n", omittingEmptySubsequences: false).reduce(0) { $0 + max(1, ($1.unicodeScalars.reduce(0) { $0 + ($1.isASCII ? 1 : 2) } + 33) / 34) }
        }
    }
}

public struct AgentEvent: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case started, prompted, ranTool(call: String), stopped, failed, interrupted, waiting, ended, other
    }

    public var kind: Kind
    public var session: String
    public var project: String

    public init(_ kind: Kind, session: String, project: String) { (self.kind, self.session, self.project) = (kind, session, project) }
}

public struct AgentUsage: Equatable, Sendable {
    public struct Window: Equatable, Sendable {
        /// Percent; over 100 past the limit.
        public var used: Double
        public var resets: Date?
        public init(used: Double, resets: Date?) { (self.used, self.resets) = (used, resets) }
    }

    public var fiveHours: Window?
    public var week: Window?
    public init(fiveHours: Window? = nil, week: Window? = nil) { (self.fiveHours, self.week) = (fiveHours, week) }

    /// What a mod of Claude Code's keeps in `AgentPaths.usage`. Nil: nothing in it that still holds.
    public static func file(_ data: Data, now: Date) -> AgentUsage? {
        guard let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let limits = all["limits"] as? [[String: Any]] else { return nil }
        func window(_ kind: String) -> Window? {
            guard let one = limits.first(where: { $0["kind"] as? String == kind }) else { return nil }
            let resets = one["resetsAt"] as? String
            let date = resets.flatMap { text in [true, false].lazy.compactMap { try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: $0)) }.first }
            // A time that can't be read would keep the reading for ever.
            if resets != nil, date == nil { return nil }
            return Window(percent: one["percentUsed"], resets: date, now: now)
        }
        let usage = AgentUsage(fiveHours: window("five_hour"), week: window("seven_day"))
        return usage == AgentUsage() ? nil : usage
    }
}

extension AgentUsage.Window {
    /// From elsewhere: nil for what is no percentage, or has reset since.
    init?(percent: Any?, resets: Date?, now: Date) {
        guard let used = AgentMessage.number(percent), used >= 0 else { return nil }
        if let resets, resets <= now || resets > now.addingTimeInterval(40 * 86400) { return nil }
        self.init(used: min(used, 999), resets: resets)
    }
}

public struct LongCommand: Equatable, Sendable {
    public var label: String
    public var seconds: Int
    public var failed: Bool
    public var at: Date
    public init(label: String, seconds: Int, failed: Bool, at: Date) { (self.label, self.seconds, self.failed, self.at) = (label, seconds, failed, at) }
}

/// One message on the socket.
public enum AgentMessage: Equatable, Sendable {
    case ping
    /// Its `id` is for the bridge to fill in.
    case question(AgentQuestion)
    case event(AgentEvent)
    case usage(AgentUsage)
    case command(LongCommand)
    case ignored

    /// Tools that ask the person something else than "may I": a yes without their answer does nothing.
    static let notAQuestion: Set<String> = ["AskUserQuestion", "ExitPlanMode"]

    public static func read(_ data: Data, now: Date) -> AgentMessage {
        guard data.count <= AgentLimits.message, let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return .ignored }
        if let kind = all["meniscus"] as? String {
            if kind == "ping" { return .ping }
            guard kind == "command", let program = (all["program"] as? String).flatMap(CommandLabel.program), let seconds = number(all["seconds"]),
                  let status = number(all["status"]), (10...604_800).contains(seconds) else { return .ignored }
            let word = (all["word"] as? String).flatMap { CommandLabel.subcommands.contains(program) && CommandLabel.isSubcommand($0) ? " \($0)" : nil } ?? ""
            return .command(LongCommand(label: program + word, seconds: Int(seconds), failed: status != 0, at: now))
        }
        guard let event = all["hook_event_name"] as? String else { return usage(all, now: now) }
        guard let session = all["session_id"] as? String, !session.isEmpty, session.count <= 200 else { return .ignored }
        let project = AgentText.folder(all["cwd"] as? String ?? "")
        func said(_ kind: AgentEvent.Kind) -> AgentMessage { .event(AgentEvent(kind, session: session, project: project)) }
        let tool = all["tool_name"] as? String ?? "", input = all["tool_input"] as? [String: Any] ?? [:]
        switch event {
        case "PermissionRequest":
            if notAQuestion.contains(tool) { return said(.waiting) }
            return question(tool, all["tool_input"], session: session, project: project, now: now).map(AgentMessage.question) ?? said(.waiting)
        case "SessionStart": return said(.started)
        case "UserPromptSubmit": return said(.prompted)
        case "PostToolUse", "PostToolUseFailure": return said(.ranTool(call: call(tool, input)))
        case "Stop": return said(.stopped)
        case "StopFailure": return said(.failed)
        case "Interrupt": return said(.interrupted)
        case "SessionEnd": return said(.ended)
        case "Notification":
            let waits = ["permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input"]
            return said(waits.contains(all["notification_type"] as? String ?? "") ? .waiting : .other)
        default: return .ignored
        }
    }

    static func number(_ value: Any?) -> Double? {
        guard let value = value as? NSNumber, value.doubleValue.isFinite else { return nil }
        return value.doubleValue
    }

    private static func usage(_ all: [String: Any], now: Date) -> AgentMessage {
        guard let limits = all["rate_limits"] as? [String: Any] else { return .ignored }
        func window(_ key: String) -> AgentUsage.Window? {
            guard let one = limits[key] as? [String: Any] else { return nil }
            return AgentUsage.Window(percent: one["used_percentage"], resets: number(one["resets_at"]).map { Date(timeIntervalSince1970: $0) }, now: now)
        }
        let usage = AgentUsage(fiveHours: window("five_hour"), week: window("seven_day"))
        return usage == AgentUsage() ? .ignored : .usage(usage)
    }

    static func call(_ tool: String, _ input: [String: Any]) -> String {
        let data = try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys, .withoutEscapingSlashes])
        return tool + "\n" + (data.map { String(decoding: $0, as: UTF8.self) } ?? "")
    }

    /// Everything the tool was given, the telling part first. Nil if it can't all be shown: Claude Code asks then, alone.
    static func question(_ tool: String, _ raw: Any?, session: String, project: String, now: Date) -> AgentQuestion? {
        guard !tool.isEmpty, tool.count <= 120, let input = raw as? [String: Any], input.count <= 40 else { return nil }
        func words(_ value: Any) -> String {
            if let text = value as? String { return text }
            if let number = value as? NSNumber { return CFGetTypeID(number) == CFBooleanGetTypeID() ? (number.boolValue ? "true" : "false") : number.stringValue }
            let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes])
            return data.map { String(decoding: $0, as: UTF8.self) } ?? "?"
        }
        let asks: String, first: String
        switch tool {
        case "Bash": (asks, first) = ("Run this command?", "command")
        case "PowerShell", "Monitor": (asks, first) = ("Run this command?", "command")
        case "Write": (asks, first) = ("Write this file?", "file_path")
        case "Edit", "MultiEdit", "NotebookEdit": (asks, first) = ("Change this file?", tool == "NotebookEdit" ? "notebook_path" : "file_path")
        case "Read": (asks, first) = ("Read this file?", "file_path")
        case "WebFetch": (asks, first) = ("Fetch this page?", "url")
        default: (asks, first) = ("Use \(AgentText.name(tool, 60))?", "")
        }
        let isCommand = first == "command"
        let quoted = isCommand ? input["description"] as? String : nil
        let names: [String: String] = ["old_string": "Take out", "new_string": "Put in", "content": "With this in it"]
        let order = [first, "old_string", "new_string", "content"]
        var keys = input.keys.filter { quoted == nil || $0 != "description" }.sorted()
        keys = order.filter(keys.contains) + keys.filter { !order.contains($0) }
        var size = quoted?.utf8.count ?? 0
        var parts: [AgentQuestion.Part] = []
        for key in keys {
            let text = words(input[key]!)
            size += text.utf8.count + key.utf8.count
            guard size <= AgentLimits.shown, key.count <= 60 else { return nil }
            parts.append(AgentQuestion.Part(label: key == first ? nil : names[key] ?? AgentText.name(key, 60), text: AgentText.visible(text)))
        }
        guard size <= AgentLimits.shown else { return nil }
        let short: String
        switch tool {
        case "Bash", "PowerShell", "Monitor": short = CommandLabel.of(input["command"] as? String ?? "")
        case "Write", "Edit", "MultiEdit", "Read", "NotebookEdit":
            short = "\(tool) \(AgentText.name(String((input[first] as? String ?? "").split(separator: "/").last ?? "a file"), 24))"
        case "WebFetch": short = AgentText.name(URL(string: input["url"] as? String ?? "")?.host() ?? "a page", 30)
        default: short = AgentText.name(String(tool.split(separator: "_").last ?? "a tool"), 24)
        }
        return AgentQuestion(id: 0, session: session, project: project, tool: tool, call: call(tool, input), asks: asks, parts: parts,
                             quoted: quoted.map(AgentText.visible), short: short, at: now)
    }
}

public struct AgentSession: Identifiable, Equatable, Sendable {
    public enum State: Equatable, Sendable { case open, working, waiting, finished }

    public var id: String
    public var project: String
    public var state: State
    /// Since when it is so.
    public var since: Date
    /// When it last said anything.
    public var heard: Date

    public init(id: String, project: String, state: State, since: Date, heard: Date) {
        (self.id, self.project, self.state, self.since, self.heard) = (id, project, state, since, heard)
    }
}

/// What the widget knows. The questions stand oldest first, and only the first can be answered.
public struct AgentState: Equatable, Sendable {
    public private(set) var questions: [AgentQuestion] = []
    public private(set) var sessions: [AgentSession] = []
    public private(set) var usage = AgentUsage()
    public private(set) var commands: [LongCommand] = []

    public init() {}

    /// False if there is no room for one more: it is left to Claude Code.
    public mutating func ask(_ question: AgentQuestion) -> Bool {
        guard questions.count < AgentLimits.questions else { return false }
        questions.append(question)
        set(question.session, question.project, .waiting, at: question.at)
        return true
    }

    /// The sessions that wait in Claude Code itself, the latest first: for a choice, a plan's approval, or a question left to it.
    public func waiting(now: Date) -> [AgentSession] {
        sessions.filter { session in
            session.state == .waiting && now.timeIntervalSince(session.since) < AgentLimits.waiting && !questions.contains { $0.session == session.id }
        }.sorted { $0.since > $1.since }
    }

    /// All that waits on the person, each under a name it keeps. A question's session is among them from the start, so that a question
    /// left to Claude Code isn't something new.
    public func waits(now: Date) -> Set<String> {
        let asking = sessions.filter { session in questions.contains { $0.session == session.id } }
        return Set(questions.map { "question \($0.id)" } + (asking + waiting(now: now)).map { "session \($0.id) \($0.since.timeIntervalSince1970)" })
    }

    public mutating func remove(question id: Int) { questions.removeAll { $0.id == id } }

    /// Answered here, or in Claude Code, which then ends its script: its session goes on, unless it asks something else too.
    public mutating func answered(_ id: Int, now: Date) {
        guard let question = questions.first(where: { $0.id == id }) else { return }
        remove(question: id)
        if !questions.contains(where: { $0.session == question.session }) { set(question.session, question.project, .working, at: now) }
    }

    /// Answers with the questions that are no longer asked, as far as the event lets it be known.
    public mutating func take(_ event: AgentEvent, now: Date) -> [Int] {
        var gone: [Int] = []
        func drop(_ which: (AgentQuestion) -> Bool) {
            gone = questions.filter(which).map(\.id)
            questions.removeAll(where: which)
        }
        switch event.kind {
        case .started: set(event.session, event.project, nil, at: now)
        case .prompted:
            drop { $0.session == event.session }
            set(event.session, event.project, .working, at: now)
        case let .ranTool(call):
            // Answered in Claude Code itself. One at a time: the same call may be asked for twice.
            if let first = questions.first(where: { $0.session == event.session && $0.call == call }) { drop { $0.id == first.id } }
            set(event.session, event.project, questions.contains { $0.session == event.session } ? .waiting : .working, at: now)
        case .stopped, .failed, .interrupted:
            drop { $0.session == event.session }
            set(event.session, event.project, .finished, at: now)
        case .waiting: set(event.session, event.project, .waiting, at: now)
        case .ended:
            drop { $0.session == event.session }
            sessions.removeAll { $0.id == event.session }
        case .other: set(event.session, event.project, nil, at: now)
        }
        return gone
    }

    /// `state` nil: it is heard of, and stays as it is.
    private mutating func set(_ id: String, _ project: String, _ state: AgentSession.State?, at now: Date) {
        if let index = sessions.firstIndex(where: { $0.id == id }) {
            if let state, sessions[index].state != state { (sessions[index].state, sessions[index].since) = (state, now) }
            (sessions[index].project, sessions[index].heard) = (project, now)
        } else {
            sessions.append(AgentSession(id: id, project: project, state: state ?? .open, since: now, heard: now))
            if sessions.count > AgentLimits.sessions, let oldest = sessions.indices.min(by: { sessions[$0].heard < sessions[$1].heard }) { sessions.remove(at: oldest) }
        }
    }

    /// A window that isn't in the new reading keeps its old one until it resets.
    public mutating func take(_ new: AgentUsage) {
        usage = AgentUsage(fiveHours: new.fiveHours ?? usage.fiveHours, week: new.week ?? usage.week)
    }

    public mutating func take(_ command: LongCommand) { commands = Array(([command] + commands).prefix(AgentLimits.commands)) }

    /// Lets go of what is too old, and answers with the questions among it.
    public mutating func expire(now: Date) -> [Int] {
        let gone = questions.filter { now.timeIntervalSince($0.at) >= AgentLimits.question }.map(\.id)
        questions.removeAll { gone.contains($0.id) }
        sessions.removeAll { now.timeIntervalSince($0.heard) >= AgentLimits.session }
        commands.removeAll { now.timeIntervalSince($0.at) >= AgentLimits.command }
        if let resets = usage.fiveHours?.resets, resets <= now { usage.fiveHours = nil }
        if let resets = usage.week?.resets, resets <= now { usage.week = nil }
        return gone
    }
}

/// A click meant for what stood there before must not allow anything: a question is answered only once it has been in sight
/// for half a second.
public struct AnswerGuard: Equatable, Sendable {
    public static let wait: TimeInterval = 0.5
    private var shown: (id: Int, at: TimeInterval)?

    public init() {}

    /// `uptime` never jumps, as a clock that is set does.
    public mutating func show(_ id: Int, uptime: TimeInterval) { if shown?.id != id { shown = (id, uptime) } }
    public mutating func hide() { shown = nil }
    public func allows(_ id: Int, uptime: TimeInterval) -> Bool { shown.map { $0.id == id && uptime - $0.at >= Self.wait } ?? false }

    public static func == (one: Self, other: Self) -> Bool { one.shown?.id == other.shown?.id && one.shown?.at == other.shown?.at }
}

public enum AgentWords {
    /// How long something has been so: "4 min".
    public static func since(_ date: Date, now: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
        if minutes < 1 { return "now" }
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }

    /// How long something took: "41 s", "1:12".
    public static func took(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) s" }
        if seconds < 3600 { return "\(seconds / 60):\(String(format: "%02d", seconds % 60))" }
        return "\(seconds / 3600) h \(seconds / 60 % 60) min"
    }

    /// "until 14:10", or the day if that is not today.
    public static func until(_ date: Date, now: Date, calendar: Calendar) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_GB")
        format.timeZone = calendar.timeZone
        format.dateFormat = calendar.isDate(date, inSameDayAs: now) ? "HH:mm" : "EEEE"
        return "until \(format.string(from: date))"
    }
}
