// The dock's notices (docs/DOCK.md, "Notices"): what each says, how long it shows, which of two that come together is kept, which
// of them the person wants, and where on the screen. Pure.

import CoreGraphics

public enum DockNotice: Hashable, Sendable {
    /// 0 to 1.
    case volume(Double, muted: Bool)
    case connected(String), output(String)
    case capsLock(Bool)
    case input(String)
    case battery(Int)
    /// Something we were asked for and couldn't do.
    case trouble(String)
    /// Shows a place that was just chosen in Settings.
    case sample

    public var text: String {
        switch self {
        case let .volume(level, muted): muted ? "Muted" : "\(Int((level * 100).rounded()))%"
        case let .connected(name): "\(name) connected"
        case let .output(name): "Sound goes to \(name)"
        case let .capsLock(on): on ? "Caps Lock on" : "Caps Lock off"
        case let .input(name): name
        case let .battery(percent): "Battery at \(percent)%"
        case let .trouble(text): text
        case .sample: "Notices show here"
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
        case .sample: "bubble.middle.bottom.fill"
        }
    }

    /// For the one with a scale.
    public var level: Double? {
        if case let .volume(level, muted) = self { muted ? 0 : min(max(level, 0), 1) } else { nil }
    }

    /// What Settings calls it. Nil for what answers something the person just did: that always shows.
    public var kind: NoticeKind? {
        switch self {
        case .volume: .volume
        case .connected, .output: .sound
        case .capsLock: .capsLock
        case .input: .input
        case .battery: .battery
        case .trouble, .sample: nil
        }
    }

    /// Where the battery's notice comes.
    public static let low = 20

    /// `from`: what it was when last read, nil the first time.
    public static func batteryLow(from: Int?, to: Int, charging: Bool) -> Bool {
        guard let from, !charging else { return false }
        return from > low && to <= low
    }
}

/// The notices that can be left out, one switch each.
public enum NoticeKind: String, CaseIterable, Sendable {
    case volume, sound, capsLock, input, battery

    public var title: String {
        switch self {
        case .volume: "Volume"
        case .sound: "Headphones and speakers"
        case .capsLock: "Caps Lock"
        case .input: "Input source"
        case .battery: "Low battery"
        }
    }
}

/// Where on the display they come: three rows of three.
public enum NoticePlace: String, CaseIterable, Sendable {
    case topLeft, top, topRight, left, middle, right, bottomLeft, bottom, bottomRight

    /// -1 at the left, 1 at the right.
    public var column: Int { Self.allCases.firstIndex(of: self)! % 3 - 1 }
    /// -1 at the top, 1 at the bottom.
    public var row: Int { Self.allCases.firstIndex(of: self)! / 3 - 1 }

    public var title: String {
        switch self {
        case .topLeft: "Top left"
        case .top: "Top"
        case .topRight: "Top right"
        case .left: "Left"
        case .middle: "Middle"
        case .right: "Right"
        case .bottomLeft: "Bottom left"
        case .bottom: "Bottom"
        case .bottomRight: "Bottom right"
        }
    }

    /// Under the menu bar, and over `foot`: the dock's top, or the screen's edge while it is away. Global, from the top left.
    public func frame(_ size: CGSize, on display: DisplayInfo, foot: CGFloat) -> CGRect {
        let side: CGFloat = 20, gap: CGFloat = 10, screen = display.frame
        let x = column < 0 ? screen.minX + side : column > 0 ? screen.maxX - side - size.width : screen.midX - size.width / 2
        let y = row < 0 ? display.barRect.maxY + gap : row > 0 ? foot - gap - size.height : screen.midY - size.height / 2
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }
}

/// Settings › Dock › Notices.
public struct NoticeChoice: Equatable, Sendable {
    public var on = true
    /// Left out, so that a new kind shows until it is turned off.
    public var off: Set<NoticeKind> = []
    public var place = NoticePlace.bottom

    public init(on: Bool = true, off: Set<NoticeKind> = [], place: NoticePlace = .bottom) { (self.on, self.off, self.place) = (on, off, place) }

    public func shows(_ notice: DockNotice) -> Bool { notice.kind.map { on && !off.contains($0) } ?? true }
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
