// Our lines in Claude Code's settings: put in and taken out again by cutting into the text, so that everything else in the
// file stays as it was, to the space. A file that can't be read for certain is never changed. Pure.

import Foundation

public enum AgentSettings {
    public enum Trouble: Error, Equatable, Sendable {
        case notJSON, unexpected(String)

        public var words: String {
            switch self {
            case .notJSON: "settings.json isn’t valid JSON, so it was left as it is."
            case let .unexpected(key): "“\(key)” in settings.json isn’t what was expected, so the file was left as it is."
            }
        }
    }

    /// What to do with the status line that is kept for the script to run.
    public enum Previous: Equatable, Sendable {
        case keep, clear, store(String)
    }

    public struct Change: Equatable, Sendable {
        public var text: String
        public var previous: Previous
    }

    public enum Connection: Equatable, Sendable { case none, partly, whole }

    /// The events, and whether Claude Code waits for the script. `PostToolUse` and the others after it are how a question
    /// that was answered in Claude Code goes from the widget too.
    static let events: [(name: String, asks: Bool, waits: Bool)] = [
        ("PermissionRequest", true, true), ("SessionStart", false, false), ("UserPromptSubmit", false, false), ("Stop", false, false),
        ("StopFailure", false, false), ("Notification", false, false), ("SessionEnd", false, true), ("PostToolUse", false, false),
        ("PostToolUseFailure", false, false), ("Interrupt", false, false),
    ]

    static func group(_ event: (name: String, asks: Bool, waits: Bool), _ paths: AgentPaths) -> Node {
        var hook: [(String, Node)] = [("type", .string("command")), ("command", .string(event.asks ? AgentScripts.askCommand(paths) : AgentScripts.tellCommand(paths)))]
        if event.asks { hook.append(("timeout", .number(600))) } else if !event.waits { hook.append(("async", .bool(true))) }
        return .object([("hooks", .array([.object(hook)]))])
    }

    static func statusLine(_ paths: AgentPaths) -> Node { .object([("type", .string("command")), ("command", .string(AgentScripts.statusCommand(paths)))]) }

    /// What goes into the file, to be shown before it does.
    public static func preview(_ paths: AgentPaths) -> String {
        let hooks = Node.object(events.map { ($0.name, .array([group($0, paths)])) })
        return Node.object([("hooks", hooks), ("statusLine", statusLine(paths))]).text(indent: "", unit: "  ")
    }

    public static func connection(_ text: String?, _ paths: AgentPaths) -> Connection {
        guard let text, let root = try? Tree(text).root, case .object = root.kind else { return .none }
        let ours = [AgentScripts.askCommand(paths), AgentScripts.tellCommand(paths)]
        let there = events.filter { event in
            root["hooks"]?[event.name]?.elements.contains { $0["hooks"]?.elements.contains { ours.contains($0["command"]?.string ?? "") } ?? false } ?? false
        }.count
        let line = root["statusLine"]?["command"]?.string == AgentScripts.statusCommand(paths)
        if there == events.count { return .whole }
        return there > 0 || line ? .partly : .none
    }

    /// Whether the file itself turns all hooks off.
    public static func hooksAreOff(_ text: String?) -> Bool {
        guard let text, let root = try? Tree(text).root, case .bool(true)? = root["disableAllHooks"]?.kind else { return false }
        return true
    }

    // MARK: Putting in

    public static func connect(_ text: String?, _ paths: AgentPaths) throws -> Change {
        var text = text ?? ""
        if text.allSatisfy(\.isWhitespace) { text = "{}\n" }
        guard case .object = try Tree(text).root.kind else { throw Trouble.unexpected("the whole file") }
        for event in events {
            let command = event.asks ? AgentScripts.askCommand(paths) : AgentScripts.tellCommand(paths)
            let tree = try Tree(text)
            if let hooks = tree.root["hooks"] {
                guard case .object = hooks.kind else { throw Trouble.unexpected("hooks") }
                if let list = hooks[event.name] {
                    guard case .array = list.kind else { throw Trouble.unexpected(event.name) }
                    if list.elements.contains(where: { $0["hooks"]?.elements.contains { $0["command"]?.string == command } ?? false }) { continue }
                    text = tree.add(group(event, paths), to: list)
                } else {
                    text = tree.add(.array([group(event, paths)]), key: event.name, to: hooks)
                }
            } else {
                text = tree.add(.object([(event.name, .array([group(event, paths)]))]), key: "hooks", to: tree.root)
            }
        }
        var previous = Previous.keep
        let tree = try Tree(text), ours = AgentScripts.statusCommand(paths)
        if let line = tree.root["statusLine"] {
            // One of another kind is left alone: there is then no reading of the usage.
            // Nor is one that already runs ours somewhere in it: each would call the other for ever.
            if case .object = line.kind, let command = line["command"], let old = command.string, !old.contains("Meniscus/agents/statusline.sh"), line["type"]?.string ?? "command" == "command" {
                previous = .store(old)
                text = tree.replace(command, with: .string(ours))
            }
        } else {
            previous = .clear
            text = tree.add(statusLine(paths), key: "statusLine", to: tree.root)
        }
        try check(text)
        return Change(text: text, previous: previous)
    }

    // MARK: Taking out

    /// Takes out what is ours and nothing else. `previous` is the status line's command from before.
    public static func disconnect(_ text: String, _ paths: AgentPaths, previous: String?) throws -> String {
        var text = text
        if text.allSatisfy(\.isWhitespace) { return text }
        let ours: Set<String> = [AgentScripts.askCommand(paths), AgentScripts.tellCommand(paths)]
        guard case .object = try Tree(text).root.kind else { throw Trouble.unexpected("the whole file") }
        // One at a time, with whatever held nothing else.
        var isCutting = true
        while isCutting {
            let tree = try Tree(text), cut = find(ours, in: tree.root)
            if let cut { text = tree.remove(cut.value, from: cut.parent) }
            isCutting = cut != nil
        }
        let tree = try Tree(text)
        if let line = tree.root["statusLine"], let command = line["command"], command.string == AgentScripts.statusCommand(paths) {
            if let previous, !previous.isEmpty, previous != command.string { text = tree.replace(command, with: .string(previous)) }
            else { text = tree.remove(line, from: tree.root) }
        }
        try check(text)
        return text
    }

    /// The next thing to cut: our hook, or all that would be left empty without it.
    private static func find(_ ours: Set<String>, in root: Value) -> (value: Value, parent: Value)? {
        guard let hooks = root["hooks"], case .object = hooks.kind else { return nil }
        for member in hooks.members {
            let list = member.value
            for group in list.elements {
                guard let inner = group["hooks"] else { continue }
                for hook in inner.elements where ours.contains(hook["command"]?.string ?? "") {
                    // A group that says more than a matcher is the person's: only the hook goes.
                    if inner.count > 1 || !group.members.allSatisfy({ $0.key == "hooks" || $0.key == "matcher" }) { return (hook, inner) }
                    if list.count > 1 { return (group, list) }
                    if hooks.count > 1 { return (list, hooks) }
                    return (hooks, root)
                }
            }
        }
        return nil
    }

    /// The last look before anything is written.
    private static func check(_ text: String) throws {
        guard case .object = try Tree(text).root.kind else { throw Trouble.notJSON }
    }

    // MARK: The text as a tree

    /// What is put in.
    indirect enum Node {
        case string(String), number(Int), bool(Bool), array([Node]), object([(String, Node)])

        static func quoted(_ text: String) -> String {
            let data = try? JSONSerialization.data(withJSONObject: text, options: [.fragmentsAllowed, .withoutEscapingSlashes])
            return data.map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
        }

        /// `indent` is that of the line it starts on; `unit` empty writes it on one line.
        func text(indent: String, unit: String) -> String {
            let inner = indent + unit, open = unit.isEmpty ? "" : "\n" + inner, next = unit.isEmpty ? "," : ",\n" + inner, close = unit.isEmpty ? "" : "\n" + indent
            switch self {
            case let .string(value): return Self.quoted(value)
            case let .number(value): return String(value)
            case let .bool(value): return String(value)
            case let .array(all): return "[" + open + all.map { $0.text(indent: inner, unit: unit) }.joined(separator: next) + close + "]"
            case let .object(all):
                return "{" + open + all.map { Self.quoted($0.0) + (unit.isEmpty ? ":" : ": ") + $0.1.text(indent: inner, unit: unit) }.joined(separator: next) + close + "}"
            }
        }
    }

    /// A value of the file, and where it stands in its bytes.
    struct Value {
        enum Kind { case object, array, string(String), bool(Bool), other }
        struct Member {
            var key: String
            var start: Int
            var value: Value
        }

        var kind: Kind
        var range: Range<Int>
        var members: [Member] = []
        var items: [Value] = []

        var elements: [Value] { items }
        var count: Int { members.count + items.count }
        var string: String? { if case let .string(text) = kind { text } else { nil } }
        subscript(key: String) -> Value? { members.first { $0.key == key }?.value }
    }

    struct Tree {
        var bytes: [UInt8]
        var root = Value(kind: .other, range: 0..<0)
        private var at = 0

        init(_ text: String) throws {
            bytes = Array(text.utf8)
            // The system's reading first: what it refuses is not touched.
            var start = 0
            if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { start = 3 }
            guard bytes.count <= 4 * 1_048_576, (try? JSONSerialization.jsonObject(with: Data(bytes[start...]), options: .fragmentsAllowed)) != nil else { throw Trouble.notJSON }
            at = start
            root = try value(0)
            space()
            guard at == bytes.count else { throw Trouble.notJSON }
        }

        private mutating func space() {
            while at < bytes.count, [0x20, 0x0A, 0x0D, 0x09].contains(bytes[at]) { at += 1 }
        }

        private mutating func take(_ byte: Character) throws {
            space()
            guard at < bytes.count, bytes[at] == byte.asciiValue else { throw Trouble.notJSON }
            at += 1
        }

        private func next(_ byte: Character) -> Bool { at < bytes.count && bytes[at] == byte.asciiValue }

        private mutating func string() throws -> String {
            space()
            let start = at
            try take("\"")
            while at < bytes.count, bytes[at] != UInt8(ascii: "\"") { at += bytes[at] == UInt8(ascii: "\\") ? 2 : 1 }
            try take("\"")
            guard let text = (try? JSONSerialization.jsonObject(with: Data(bytes[start..<at]), options: .fragmentsAllowed)) as? String else { throw Trouble.notJSON }
            return text
        }

        private mutating func value(_ depth: Int) throws -> Value {
            guard depth < 100 else { throw Trouble.notJSON }
            space()
            let start = at
            var found = Value(kind: .other, range: start..<start)
            if next("{") {
                found.kind = .object
                at += 1
                space()
                var keys = Set<String>(), comma = false
                while !next("}") || comma {
                    space()
                    let memberStart = at, key = try string()
                    // Which of two would count is anyone's guess.
                    guard keys.insert(key).inserted else { throw Trouble.unexpected(key) }
                    try take(":")
                    found.members.append(Value.Member(key: key, start: memberStart, value: try value(depth + 1)))
                    space()
                    comma = next(",")
                    if comma { at += 1; space() } else { break }
                }
                try take("}")
            } else if next("[") {
                found.kind = .array
                at += 1
                space()
                var comma = false
                while !next("]") || comma {
                    found.items.append(try value(depth + 1))
                    space()
                    comma = next(",")
                    if comma { at += 1; space() } else { break }
                }
                try take("]")
            } else if next("\"") {
                found.kind = .string(try string())
            } else {
                while at < bytes.count, ![0x20, 0x0A, 0x0D, 0x09, 0x2C, 0x5D, 0x7D].contains(bytes[at]) { at += 1 }
                let word = String(decoding: bytes[start..<at], as: UTF8.self)
                if word == "true" || word == "false" { found.kind = .bool(word == "true") }
                else if word != "null", word.wholeMatch(of: /-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?/) == nil { throw Trouble.notJSON }
            }
            found.range = start..<at
            return found
        }

        // MARK: Cutting

        private var newline: String { bytes.contains(0x0D) ? "\r\n" : "\n" }
        private var isOneLine: Bool { !bytes.dropLast().contains(0x0A) && bytes.count > 3 }

        private func indent(at place: Int) -> String {
            var start = place
            while start > 0, bytes[start - 1] != 0x0A { start -= 1 }
            var end = start
            while end < bytes.count, bytes[end] == 0x20 || bytes[end] == 0x09 { end += 1 }
            return String(decoding: bytes[start..<end], as: UTF8.self)
        }

        /// What one step inward is in this file.
        private var unit: String {
            if isOneLine { return "" }
            let first = root.members.first.map { indent(at: $0.start) } ?? ""
            return first.isEmpty ? "  " : first
        }

        private func splice(_ range: Range<Int>, _ text: String) -> String {
            var out = bytes
            out.replaceSubrange(range, with: Array(text.replacingOccurrences(of: "\n", with: newline).utf8))
            return String(decoding: out, as: UTF8.self)
        }

        /// At the end of an object (with `key`) or of a list.
        func add(_ node: Node, key: String? = nil, to parent: Value) -> String {
            let unit = unit
            let name = key.map { Node.quoted($0) + (unit.isEmpty ? ":" : ": ") } ?? ""
            let last = parent.members.last.map { ($0.start, $0.value.range.upperBound) } ?? parent.items.last.map { ($0.range.lowerBound, $0.range.upperBound) }
            if let (start, end) = last {
                let inner = indent(at: start)
                return splice(end..<end, "," + (unit.isEmpty ? "" : "\n" + inner) + name + node.text(indent: inner, unit: unit))
            }
            let outer = indent(at: parent.range.lowerBound), inner = outer + unit, inside = parent.range.lowerBound + 1..<parent.range.upperBound - 1
            let text = name + node.text(indent: inner, unit: unit)
            return splice(inside, unit.isEmpty ? text : "\n" + inner + text + "\n" + outer)
        }

        func replace(_ value: Value, with node: Node) -> String { splice(value.range, node.text(indent: "", unit: "")) }

        /// A member or an element with its comma: exactly what `add` put in.
        func remove(_ value: Value, from parent: Value) -> String {
            let all: [Range<Int>] = parent.members.isEmpty ? parent.items.map(\.range) : parent.members.map { $0.start..<$0.value.range.upperBound }
            guard let index = all.firstIndex(where: { $0.upperBound == value.range.upperBound }) else { return String(decoding: bytes, as: UTF8.self) }
            if index > 0 { return splice(all[index - 1].upperBound..<all[index].upperBound, "") }
            if all.count > 1 { return splice(all[0].lowerBound..<all[1].lowerBound, "") }
            return splice(parent.range.lowerBound + 1..<parent.range.upperBound - 1, "")
        }
    }
}
