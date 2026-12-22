// What the Tools widget works out without macOS (docs/widgets/tools.md): which tools there are, colours, habits, screenshot
// arguments and the words for times and files. Pure.

import Foundation

public enum ToolKind: String, CaseIterable, Sendable {
    case mic, colour, shot, convert, memo, sounds, habits

    public var title: String {
        switch self {
        case .mic: "Microphone"
        case .colour: "Colour"
        case .shot: "Screenshot"
        case .convert: "Convert"
        case .memo: "Voice memo"
        case .sounds: "Sounds"
        case .habits: "Habits"
        }
    }

    public var symbol: String {
        switch self {
        case .mic: "mic"
        case .colour: "eyedropper"
        case .shot: "camera.viewfinder"
        case .convert: "arrow.left.arrow.right"
        case .memo: "waveform"
        case .sounds: "speaker.wave.2"
        case .habits: "drop"
        }
    }

    /// Those in the grid, in their order.
    public static func shown(hidden: [String]) -> [ToolKind] { allCases.filter { !hidden.contains($0.rawValue) } }
}

// MARK: Colours

public struct ToolColour: Equatable, Sendable {
    public let red: Int, green: Int, blue: Int

    /// Parts from 0 to 1, as a screen gives them; a wider gamut is cut to what HEX can say.
    public init(red: Double, green: Double, blue: Double) {
        func byte(_ part: Double) -> Int { part.isFinite ? Int((min(max(part, 0), 1) * 255).rounded()) : 0 }
        (self.red, self.green, self.blue) = (byte(red), byte(green), byte(blue))
    }

    /// "#3E7BFA"; nil for anything else.
    public init?(hex: String) {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : hex[...]
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let value = Int(digits, radix: 16) else { return nil }
        (red, green, blue) = (value >> 16, value >> 8 & 255, value & 255)
    }

    public var hex: String { "#" + [red, green, blue].map { ($0 < 16 ? "0" : "") + String($0, radix: 16, uppercase: true) }.joined() }
    public var rgb: String { "rgb \(red) \(green) \(blue)" }

    public var hsl: String {
        let r = Double(red) / 255, g = Double(green) / 255, b = Double(blue) / 255
        let most = max(r, g, b), least = min(r, g, b), span = most - least, light = (most + least) / 2
        var hue = 0.0, saturation = 0.0
        if span > 0 {
            saturation = span / (1 - abs(2 * light - 1))
            if most == r { hue = (g - b) / span } else if most == g { hue = (b - r) / span + 2 } else { hue = (r - g) / span + 4 }
            if hue < 0 { hue += 6 }
        }
        return "hsl \(Int((hue * 60).rounded()) % 360) \(Int((saturation * 100).rounded())) \(Int((light * 100).rounded()))"
    }

    /// The newest first, none twice, seven at most.
    public static func kept(_ colours: [ToolColour], adding colour: ToolColour) -> [ToolColour] {
        Array(([colour] + colours.filter { $0 != colour }).prefix(7))
    }
}

// MARK: Habits

public struct Habit: Codable, Equatable, Sendable, Identifiable {
    public var id: Int
    public var name: String
    public var days: Set<String>

    public init(id: Int, name: String, days: Set<String> = []) { (self.id, self.name, self.days) = (id, name, days) }
}

public struct Habits: Codable, Equatable, Sendable {
    public static let most = 5, longestName = 24
    public private(set) var all: [Habit]

    public init(_ all: [Habit] = []) { self.all = all }

    /// What was stored, whatever it was.
    public init(stored: Data?) {
        let read = stored.flatMap { try? JSONDecoder().decode([Habit].self, from: $0) } ?? []
        var seen = Set<Int>()
        all = read.filter { seen.insert($0.id).inserted }.prefix(Self.most).map {
            Habit(id: $0.id, name: String($0.name.prefix(Self.longestName)), days: $0.days)
        }
    }

    public var stored: Data? { try? JSONEncoder().encode(all) }
    public var isFull: Bool { all.count >= Self.most }

    private static func clean(_ name: String) -> String? {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(longestName))
        return name.isEmpty ? nil : name
    }

    @discardableResult public mutating func add(_ name: String) -> Bool {
        guard !isFull, let name = Self.clean(name) else { return false }
        var id = 1
        while all.contains(where: { $0.id == id }) { id += 1 }
        all.append(Habit(id: id, name: name))
        return true
    }

    /// An empty name leaves the old one.
    public mutating func rename(_ id: Int, _ name: String) {
        guard let at = all.firstIndex(where: { $0.id == id }), let name = Self.clean(name) else { return }
        all[at].name = name
    }

    public mutating func remove(_ id: Int) { all.removeAll { $0.id == id } }

    /// Fills today's drop, or empties it. Only the days that can still be seen are kept.
    public mutating func toggle(_ id: Int, now: Date, calendar: Calendar) {
        guard let at = all.firstIndex(where: { $0.id == id }) else { return }
        let week = Self.week(now, calendar), today = week[week.count - 1]
        all[at].days = all[at].days.symmetricDifference([today]).intersection(week)
    }

    /// The last seven days, today last.
    public static func week(_ now: Date, _ calendar: Calendar) -> [String] {
        // From noon, so that a day that is an hour short or long is still one day.
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now) ?? now
        return (0 ..< 7).reversed().map { back in
            let day = calendar.date(byAdding: .day, value: -back, to: noon) ?? noon
            let parts = calendar.dateComponents([.era, .year, .month, .day], from: day)
            return "\(parts.era ?? 0)-\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
        }
    }
}

// MARK: Screenshots and files

public enum ShotKind: String, CaseIterable, Sendable {
    case area, window, screen

    public var name: String { rawValue.capitalized }

    /// What `screencapture` is given.
    public func arguments(_ path: String) -> [String] {
        let kind: [String] = switch self {
        case .area: ["-i"]
        case .window: ["-i", "-w"]
        case .screen: []
        }
        return kind + ["-tpng", path]
    }

    /// The person is choosing, which takes as long as it takes.
    public var waits: Bool { self != .screen }
}

public enum ToolsWords {
    /// "0:24", "1:02:03".
    public static func clock(_ seconds: TimeInterval) -> String {
        let all = seconds.isFinite ? Int(min(max(seconds, 0), 360_000)) : 0
        func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
        return all < 3600 ? "\(all / 60):\(two(all % 60))" : "\(all / 3600):\(two(all / 60 % 60)):\(two(all % 60))"
    }

    /// "Memo 2026-12-22 at 10.09.26.m4a", with a number after it where that is taken.
    public static func file(_ prefix: String, _ type: String, now: Date, timeZone: TimeZone, taken: (String) -> Bool) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: now)
        func two(_ n: Int?) -> String { (n ?? 0) < 10 ? "0\(n ?? 0)" : "\(n ?? 0)" }
        let stem = "\(prefix) \(c.year ?? 0)-\(two(c.month))-\(two(c.day)) at \(two(c.hour)).\(two(c.minute)).\(two(c.second))"
        var name = "\(stem).\(type)", number = 2
        while taken(name), number < 100 { (name, number) = ("\(stem) \(number).\(type)", number + 1) }
        return name
    }
}
