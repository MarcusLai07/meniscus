// Which microphone we muted, for Calls and Tools (docs/WIDGETS.md): what is ours to unmute, and what isn't any more. The
// microphone itself is the Engine's `Microphone`. Pure.

public struct MicrophoneHold: Equatable, Sendable {
    /// The one that is muted by us.
    public private(set) var device: UInt32?

    public enum Step: Equatable, Sendable {
        case nothing
        /// The first is to be unmuted, and the second muted in its place.
        case move(from: UInt32, to: UInt32?)
    }

    public init(_ device: UInt32? = nil) { self.device = device }

    /// We muted this one. Answers with another that we had muted, to be unmuted.
    public mutating func muted(_ now: UInt32) -> UInt32? {
        defer { device = now }
        return device == now ? nil : device
    }

    /// We unmuted this one. The same answer.
    public mutating func unmuted(_ now: UInt32) -> UInt32? {
        defer { device = nil }
        return device == now ? nil : device
    }

    /// A look at which one is in use. `stillMuted`: whether ours still is; nil if it can't say, as one that was pulled out.
    public mutating func look(now: UInt32?, stillMuted: Bool?) -> Step {
        guard let held = device else { return .nothing }
        // Unmuted elsewhere: from then on it is no business of ours, and no other is muted for it.
        if stillMuted == false {
            device = nil
            return .nothing
        }
        guard held != now else { return .nothing }
        // It isn't left muted, where nobody would look for it.
        device = now
        return .move(from: held, to: now)
    }

    /// Nothing of ours shows it any more: the one to unmute.
    public mutating func letGo() -> UInt32? {
        defer { device = nil }
        return device
    }
}
