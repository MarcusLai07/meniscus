// Opening or closing the system's overflow (docs/ENGINE.md 4.9). One press does either, so what it is
// now is asked before each press and again after: this says when to press, until it stays as wanted.

import Foundation

public struct OverflowChange {
    public enum Step: Equatable {
        case press, wait
        /// Over, and whether it is as wanted.
        case done(Bool)
    }

    public let open: Bool
    private let start: TimeInterval
    private var last: Bool?
    private var since: TimeInterval
    private var pressed = -TimeInterval.infinity

    /// Its arrow changes within a tenth of a second, its icons take half a second (006 D).
    static let between: TimeInterval = 0.9
    /// Closed only counts once it stays so: an earlier press may still be opening it.
    static let calm: TimeInterval = 0.4
    static let limit: TimeInterval = 6

    public init(open: Bool, at time: TimeInterval) {
        self.open = open
        (start, since) = (time, time)
    }

    /// What to do now that it is open, or not, or doesn't say.
    public mutating func step(isOpen: Bool?, at time: TimeInterval) -> Step {
        if isOpen != last { (last, since) = (isOpen, time) }
        if isOpen == open { return open || time - since >= Self.calm ? .done(true) : .wait }
        if time - start >= Self.limit { return .done(false) }
        guard isOpen != nil else { return .wait }
        guard time - pressed >= Self.between else { return .wait }
        pressed = time
        return .press
    }
}
