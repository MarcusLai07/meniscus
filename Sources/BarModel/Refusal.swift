// Apps that refuse to be read although the person allows it (docs/ENGINE.md 4.1, research/028). Pure.

import Foundation

/// An app asks macOS once whether we may read it, and keeps the answer for as long as we run. While macOS can't tell, as it
/// couldn't for half a minute after a login, that answer is no, and only a new process is asked about anew. So a second process of
/// ours asks the same apps every few seconds, and once they answer it, we start anew.
public struct Refusal: Equatable, Sendable {
    /// Those that refused, by process.
    public private(set) var by: Set<Int32> = []
    /// macOS says that we have no permission at all, which it doesn't take back while we run either.
    private let untrusted: Bool
    private var yeses = 0
    private var asked = 0

    /// The bad spell had a gap of some seconds, so one yes isn't enough.
    private static let enough = 2

    public init(untrusted: Bool = false) { self.untrusted = untrusted }

    /// All that refuse now: one that quit, or answers after all, isn't among them any more.
    public mutating func refused(by apps: Set<Int32>) {
        if !apps.isSubset(of: by) { yeses = 0 }
        by = apps
    }

    /// Seconds until the second process asks, or nil while nobody refuses.
    public var pause: Double? { by.isEmpty && !untrusted ? nil : asked < 12 ? 5 : 60 }

    /// What the second process was told, or nil if it couldn't ask. Whether to start anew now.
    public mutating func answered(_ yes: Bool?) -> Bool {
        guard pause != nil else { return false }
        asked += 1
        yeses = yes == true ? yeses + 1 : 0
        return yeses >= Self.enough
    }

    /// What the second process makes of the apps it asked; nil if none of them said anything. One that refuses everybody mustn't
    /// stand in the way of the others, and by itself it is no reason to start anew.
    public static func allows(answering: Int, refusing: Int) -> Bool? {
        answering + refusing == 0 ? nil : answering >= max(refusing, 1)
    }

    // MARK: Not again and again

    /// The starts of the last hour, of those that were kept.
    public static func recent(_ starts: [Date], now: Date) -> [Date] {
        starts.filter { (0 ..< 3600).contains(now.timeIntervalSince($0)) }
    }

    public static func mayRestart(_ starts: [Date], now: Date) -> Bool { recent(starts, now: now).count < 3 }
}
