// When a hidden item may be dragged (docs/ENGINE.md 4.9). A drag takes the pointer for up to two seconds, so it waits
// until nobody has used the Mac for a while, goes on from one drag to the next only while the pointer stays where the
// last one left it, and takes a break after a few. Pure: the times are the system's uptime, passed in.

import CoreGraphics
import Foundation

public struct GatherPace: Sendable {
    /// How long the pointer stays put, with no click, scroll or key, before the first drag.
    public static let still: TimeInterval = 2
    /// After our own drag, our own button let go is the latest input macOS knows of. For this long, the pointer where
    /// the drag left it says nobody touched the Mac since.
    static let after: TimeInterval = 1.5
    /// So many drags in `within` seconds, and the next waits for the first of them to be that old.
    public static let brake = 8
    public static let within: TimeInterval = 60

    private var pointer: CGPoint?
    private var since: TimeInterval = 0
    private var left: (pointer: CGPoint, at: TimeInterval)?
    private var drags: [TimeInterval] = []

    public init() {}

    /// Whether a drag may start now. Asked often: it notes where the pointer is and since when.
    public mutating func isQuiet(pointer: CGPoint, buttonDown: Bool, sinceInput: TimeInterval, now: TimeInterval) -> Bool {
        if pointer != self.pointer { (self.pointer, since) = (pointer, now) }
        drags.removeAll { now - $0 >= Self.within }
        guard !buttonDown, drags.count < Self.brake else { return false }
        if let left, now - left.at < Self.after, pointer == left.pointer { return true }
        return now - since >= Self.still && sinceInput >= Self.still
    }

    /// A drag of ours ended, with the pointer put back at `pointer`.
    public mutating func dragged(leaving pointer: CGPoint, at now: TimeInterval) {
        drags.append(now)
        left = (pointer, now)
        (self.pointer, since) = (pointer, now)
    }
}
