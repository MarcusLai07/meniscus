// The notices above the dock's middle (docs/DOCK.md, "Notices"): what each says, how long it shows, and which of two that come
// together is kept. Pure.

public enum DockNotice: Hashable, Sendable {
    /// 0 to 1.
    case volume(Double, muted: Bool)
    case connected(String), output(String)
    case capsLock(Bool)
    case input(String)
    case battery(Int)
    /// Something we were asked for and couldn't do.
    case trouble(String)

    public var text: String {
        switch self {
        case let .volume(level, muted): muted ? "Muted" : "\(Int((level * 100).rounded()))%"
        case let .connected(name): "\(name) connected"
        case let .output(name): "Sound goes to \(name)"
        case let .capsLock(on): on ? "Caps Lock on" : "Caps Lock off"
        case let .input(name): name
        case let .battery(percent): "Battery at \(percent)%"
        case let .trouble(text): text
        }
    }

    /// SF Symbols' name.
    public var symbol: String {
        switch self {
        case let .volume(level, muted): muted || level <= 0 ? "speaker.slash.fill" : level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        case .connected: "headphones"
        case .output: "hifispeaker.fill"
        case let .capsLock(on): on ? "capslock.fill" : "capslock"
        case .input: "keyboard"
        case .battery: "battery.25percent"
        case .trouble: "exclamationmark.triangle.fill"
        }
    }

    /// For the one with a scale.
    public var level: Double? {
        if case let .volume(level, muted) = self { muted ? 0 : min(max(level, 0), 1) } else { nil }
    }

    /// Where the battery's notice comes.
    public static let low = 20

    /// `from`: what it was when last read, nil the first time.
    public static func batteryLow(from: Int?, to: Int, charging: Bool) -> Bool {
        guard let from, !charging else { return false }
        return from > low && to <= low
    }
}

public struct DockNotices: Sendable {
    public static let lasts = 2.0
    /// How close together two are that come from one thing.
    private static let together = 1.0

    public private(set) var showing: DockNotice?
    /// When it goes; nil without one.
    public private(set) var ends: Double?
    private var since = 0.0

    public init() {}

    public mutating func show(_ notice: DockNotice, now: Double) {
        if let showing, now - since <= Self.together, case let .connected(name) = showing {
            switch notice {
            // The sound goes to what has just connected, and its volume is read.
            case .output(name), .volume: return
            default: break
            }
        }
        (showing, since, ends) = (notice, now, now + Self.lasts)
    }

    public mutating func tick(now: Double) {
        guard let ends, now >= ends - 0.001 else { return }
        (showing, self.ends) = (nil, nil)
    }
}

/// One of the sound system's devices.
public struct SoundDevice: Hashable, Sendable {
    public var id: UInt32
    public var name: String
    /// Made by a program, as Meniscus's own equalizer makes one.
    public var isOurs: Bool

    public init(id: UInt32, name: String, isOurs: Bool = false) {
        self.id = id
        self.name = name
        self.isOurs = isOurs
    }

    /// The names that are new, once each: headphones are two devices, one to hear and one to speak.
    public static func connected(before: [SoundDevice], now: [SoundDevice]) -> [String] {
        var seen = Set(before.map(\.name))
        return now.filter { !$0.isOurs && !$0.name.isEmpty && seen.insert($0.name).inserted }.map(\.name)
    }
}
