// Other apps' windows kept clear of a dock that is always shown (docs/DOCK.md, "Windows kept clear"): where one that ends under
// it must go, when to look at it, and which get their height back. Pure: `DockClearer` reads and moves the windows.

import CoreGraphics

/// A display, and its dock while windows have to keep clear of it.
public struct DockRoom: Hashable, Sendable {
    public var display: DisplayInfo
    public var layout: DockLayout?

    public init(display: DisplayInfo, layout: DockLayout?) {
        self.display = display
        self.layout = layout
    }
}

public struct DockClearing<ID: Hashable> {
    /// How long a window is left alone after it last moved: a zoom sends its notices over some 350 ms, a few ms apart.
    public static var still: Double { 0.2 }

    /// Moved or resized, since when, and not looked at yet.
    private var waiting: [ID: (resized: Bool, last: Double)] = [:]
    /// Where one ended that didn't go where it was told: left there until it is somewhere else.
    private var stubborn: [ID: CGRect] = [:]
    /// Where one was before we moved it, and when: an app may put it back a moment later.
    private var before: [ID: (frame: CGRect, at: Double)] = [:]
    /// How often an app hasn't answered about one since it moved.
    private var silences: [ID: Int] = [:]
    /// What we shortened: how high it was, and where we left it.
    private var kept: [ID: (height: CGFloat, left: CGRect)] = [:]

    public init() {}

    /// Told by the app, also while it is dragged.
    public mutating func changed(_ id: ID, resized: Bool, now: Double) {
        waiting[id] = (resized || waiting[id]?.resized == true, now)
        silences[id] = nil
    }

    /// Its app didn't answer, as one that is still loading: looked at again, five times at most.
    public mutating func silent(_ id: ID, resized: Bool, now: Double) {
        let count = (silences[id] ?? 0) + 1
        guard count <= 5 else { return silences[id] = nil }
        changed(id, resized: resized, now: now)
        silences[id] = count
    }

    /// The windows to look at now, and whether each was resized. `pressed`: the pointer's button is down, so one may be held.
    public mutating func due(now: Double, pressed: Bool) -> [ID: Bool] {
        guard !pressed else { return [:] }
        let ready = waiting.filter { now - $0.value.last >= Self.still }
        ready.keys.forEach { waiting[$0] = nil }
        return ready.mapValues(\.resized)
    }

    public var isWaiting: Bool { !waiting.isEmpty }

    /// Where a window that came to rest must go; nil to leave it.
    public mutating func settle(_ id: ID, at frame: CGRect, resized: Bool, rooms: [DockRoom], now: Double) -> CGRect? {
        silences[id] = nil
        // Back where it was within a moment: its app wants it there, and so does it keep it.
        if let was = before[id], now - was.at < 3, was.frame.isClose(to: frame) { stubborn[id] = frame }
        if let place = stubborn[id], place.isClose(to: frame) { return nil }
        return DockClearing<Int>.cleared(frame, resized: resized, rooms: rooms)
    }

    /// We told it to go, and this is where it went.
    public mutating func went(_ id: ID, from: CGRect, to: CGRect, now: Double) {
        before[id] = (from, now)
        // Wherever it ended, it isn't pushed again there.
        stubborn[id] = to
        guard to.height < from.height - 1 else {
            // Only moved: what it is owed goes along.
            if let before = kept[id], before.left.isClose(to: from) { kept[id] = (before.height, to) } else { kept[id] = nil }
            return
        }
        // Still as high as we left it, it is owed what it had before that.
        let owed = kept[id].flatMap { abs($0.left.height - from.height) <= 2 ? $0.height : nil }
        kept[id] = (max(owed ?? 0, from.height), to)
    }

    public var shortened: Set<ID> { Set(kept.keys) }

    /// The dock went away: its height again, if nobody has touched it since; as far as the display goes. Once.
    public mutating func givingBack(_ id: ID, at frame: CGRect, on display: DisplayInfo) -> CGRect? {
        guard let owed = kept.removeValue(forKey: id), owed.left.isClose(to: frame) else { return nil }
        stubborn[id] = nil
        let height = min(owed.height, display.frame.maxY - frame.minY)
        return height > frame.height + 1 ? CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: height) : nil
    }

    public mutating func closed(_ id: ID) {
        (waiting[id], stubborn[id], kept[id], before[id], silences[id]) = (nil, nil, nil, nil, nil)
    }
}

extension DockClearing where ID == Int {
    /// Less than this isn't a window any more.
    static var least: CGFloat { 120 }

    /// Where a window has to go that reaches under the capsule of the display most of it is on, or nil. Resized there, it is
    /// shortened; else it moves up, and is shortened if it is too tall for that. Beside the capsule it is left, and so is one
    /// that goes on onto a display below.
    public static func cleared(_ window: CGRect, resized: Bool, rooms: [DockRoom], gap: CGFloat = 8) -> CGRect? {
        func part(_ room: DockRoom) -> CGFloat {
            let shared = room.display.frame.intersection(window)
            return shared.isNull ? 0 : shared.width * shared.height
        }
        guard let room = rooms.max(by: { part($0) < part($1) }), part(room) > 0, let capsule = room.layout?.capsule else { return nil }
        let floor = capsule.minY - gap, top = room.display.barRect.maxY
        guard window.maxY > floor + 0.5, window.maxX > capsule.minX, window.minX < capsule.maxX else { return nil }
        if rooms.contains(where: { $0.display.id != room.display.id && $0.display.frame.minY >= room.display.frame.maxY && part($0) > 0 }) { return nil }
        var window = window
        if resized, floor - window.minY >= min(least, window.height) {
            window.size.height = floor - window.minY
        } else if window.height <= floor - top {
            window.origin.y = floor - window.height
        } else {
            window.origin.y = top
            window.size.height = floor - top
        }
        return window
    }
}

extension CGRect {
    /// The same place, but for what an app rounds.
    func isClose(to other: CGRect) -> Bool {
        abs(minX - other.minX) <= 2 && abs(minY - other.minY) <= 2 && abs(width - other.width) <= 2 && abs(height - other.height) <= 2
    }
}
