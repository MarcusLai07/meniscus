// An app's windows above its tile (docs/DOCK.md, "Previews"): which count, which of Accessibility's windows each is, the places
// they can be put, and when the panel opens, moves on and closes. And the badges of the tiles. Pure.

import CoreGraphics
import Foundation

/// One window, as the window list has it.
public struct AppWindow: Hashable, Sendable, Identifiable {
    /// The window list's number.
    public var id: Int
    /// Nil when macOS doesn't tell names, without Screen Recording.
    public var title: String?
    public var frame: CGRect
    public var onScreen: Bool
    /// The desktop it is on, where that is known.
    public var desktop: Int?

    public init(id: Int, title: String?, frame: CGRect, onScreen: Bool, desktop: Int? = nil) {
        self.id = id
        self.title = title
        self.frame = frame
        self.onScreen = onScreen
        self.desktop = desktop
    }

    /// Those a person would call windows, from everything an app has at the ordinary level, front to back: what is on screen,
    /// then what is on another desktop. `desktops`: the windows on each. `hidden`: the app is, and then none of its windows is
    /// anywhere. `minimised`: where those are that were, which the dock leaves to macOS.
    public static func shown(_ all: [AppWindow], desktops: [Int: Set<Int>], hidden: Bool, minimised: [CGRect]) -> [AppWindow] {
        let found = all.compactMap { window -> AppWindow? in
            var window = window
            window.desktop = desktops.filter { $0.value.contains(window.id) }.keys.min()
            guard window.frame.width >= 100, window.frame.height >= 60 else { return nil }
            if window.onScreen { return window }
            if minimised.contains(where: { $0.isClose(to: window.frame) }) { return nil }
            return window.desktop != nil || (hidden && window.title != "") ? window : nil
        }
        return found.filter(\.onScreen) + found.filter { !$0.onScreen }
    }

    /// Which of the app's windows, as Accessibility lists them, is the one with this number. `windows` and `others` both go from
    /// front to back. Nil when it isn't there, or when which of several it is can't be told: better none than the wrong one.
    public static func index(of id: Int, in windows: [AppWindow], among others: [(title: String, frame: CGRect)]) -> Int? {
        guard let window = windows.first(where: { $0.id == id }) else { return nil }
        func alike(_ title: String?) -> Bool { window.title == nil || title == window.title }
        let twins = windows.filter { $0.frame.isClose(to: window.frame) && alike($0.title) }
        let found = others.indices.filter { others[$0].frame.isClose(to: window.frame) && alike(others[$0].title) }
        if found.count == twins.count { return twins.firstIndex { $0.id == id }.map { found[$0] } }
        guard found.isEmpty, let title = window.title else { return nil }
        // Where the window list has it somewhere else, as in Stage Manager's strip.
        let named = others.indices.filter { others[$0].title == title }
        if !title.isEmpty, named.count == 1, windows.filter({ $0.title == title }).count == 1 { return named[0] }
        // Some apps tell Accessibility another name than the window list has.
        let there = others.indices.filter { others[$0].frame.isClose(to: window.frame) }, beside = windows.filter { $0.frame.isClose(to: window.frame) }
        if there.count == 1, beside.count == 1 { return there[0] }
        // Of several in one place, the only one whose name begins as this one's does.
        func kin(_ one: String?, _ other: String) -> Bool { one.map { !$0.isEmpty && !other.isEmpty && ($0.hasPrefix(other) || other.hasPrefix($0)) } ?? false }
        let begins = there.filter { kin(title, others[$0].title) }
        return begins.count == 1 && beside.filter { kin($0.title, others[begins[0]].title) }.count == 1 ? begins[0] : nil
    }
}

/// Where a window can be put from its preview.
public enum DockPlace: String, CaseIterable, Sendable {
    case left, right, top, bottom, topLeft, topRight, bottomLeft, bottomRight, full

    /// The parts of a screen it takes: from where, and how much, across and down.
    public var part: CGRect {
        let half = 0.5
        return switch self {
        case .left: CGRect(x: 0, y: 0, width: half, height: 1)
        case .right: CGRect(x: half, y: 0, width: half, height: 1)
        case .top: CGRect(x: 0, y: 0, width: 1, height: half)
        case .bottom: CGRect(x: 0, y: half, width: 1, height: half)
        case .topLeft: CGRect(x: 0, y: 0, width: half, height: half)
        case .topRight: CGRect(x: half, y: 0, width: half, height: half)
        case .bottomLeft: CGRect(x: 0, y: half, width: half, height: half)
        case .bottomRight: CGRect(x: half, y: half, width: half, height: half)
        case .full: CGRect(x: 0, y: 0, width: 1, height: 1)
        }
    }

    public var name: String {
        switch self {
        case .left: "Left half"
        case .right: "Right half"
        case .top: "Top half"
        case .bottom: "Bottom half"
        case .topLeft: "Top left corner"
        case .topRight: "Top right corner"
        case .bottomLeft: "Bottom left corner"
        case .bottomRight: "Bottom right corner"
        case .full: "Full size"
        }
    }

    /// In what the bar and the dock leave free. Whole points, and two beside each other touch.
    public func frame(in room: CGRect) -> CGRect {
        func cut(_ from: CGFloat, _ length: CGFloat, _ at: CGFloat) -> CGFloat { at >= 1 ? from + length : from + (length * at).rounded(.down) }
        let left = cut(room.minX, room.width, part.minX), right = cut(room.minX, room.width, part.maxX)
        let top = cut(room.minY, room.height, part.minY), bottom = cut(room.minY, room.height, part.maxY)
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}

/// Which tile's windows show, as the pointer rests and leaves.
public struct DockResting: Hashable, Sendable {
    public enum At: Hashable, Sendable {
        case away, panel
        /// On a tile whose app runs.
        case tile(String)
    }

    /// How long it rests before the first, before the next while one is open, and how long it may be gone.
    public static let open = 0.45, next = 0.15, close = 0.35

    public private(set) var showing: String?
    /// When to ask again (`tick`); nil while nothing is to come.
    public private(set) var due: Double?
    private var at = At.away
    /// Clicked: nothing for this tile until the pointer has left it.
    private var quiet: String?

    public init() {}

    public mutating func pointer(_ at: At, now: Double) {
        guard at != self.at else { return }
        self.at = at
        if case .tile(quiet) = at {} else { quiet = nil }
        due = switch at {
        case let .tile(id) where id == showing || id == quiet: nil
        case .tile: now + (showing == nil ? Self.open : Self.next)
        case .panel: nil
        case .away: showing == nil ? nil : now + Self.close
        }
    }

    public mutating func tick(now: Double) {
        guard let due, now >= due - 0.001 else { return }
        self.due = nil
        if case let .tile(id) = at { showing = id } else { showing = nil }
    }

    /// A click, a drag, a menu, or nothing to show.
    public mutating func stop() {
        if case let .tile(id) = at { quiet = id }
        (showing, due) = (nil, nil)
    }
}

extension Dock {
    /// Where the dock's own panel opens: over the middle of its tile, at `x`, `gap` above the capsule, within the display's sides,
    /// and no higher than the bar. Global, from the top left.
    public static func panel(_ size: CGSize, over x: CGFloat, above layout: DockLayout, gap: CGFloat, on display: DisplayInfo) -> CGRect {
        let bottom = layout.capsule.minY - gap, top = max(bottom - size.height, display.barRect.maxY + 8)
        let left = min(max(x - size.width / 2, display.frame.minX + margin), display.frame.maxX - margin - size.width)
        return CGRect(x: left.rounded(), y: top, width: size.width, height: bottom - top)
    }

    /// What the macOS Dock has on an app's item, as it is drawn: no more than a few letters.
    public static func badge(_ label: String?) -> String? {
        guard let label = label?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty else { return nil }
        // "1,234", however the language groups it.
        let digits = (label.hasSuffix("+") ? String(label.dropLast()) : label).filter { !",.’' \u{00A0}\u{202F}".contains($0) }
        if let number = Int(digits) { return number > 999 ? "999+" : label }
        return label.count <= 4 ? label : "•"
    }

    /// An app folder's: the sum of its apps', or a mark where one isn't a number.
    public static func badge(of badges: [String: String], for apps: [String]) -> String? {
        let own = apps.compactMap { badges[$0] }
        guard own.count > 1 else { return own.first }
        let numbers = own.compactMap { Int($0) }
        return numbers.count == own.count ? badge(String(numbers.reduce(0, +))) : "•"
    }
}
