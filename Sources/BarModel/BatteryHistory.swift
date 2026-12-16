// The battery's history for the consumption curve. macOS keeps none we can read
// (research 003 E), so we record our own. Pure.

import Foundation

public struct BatterySample: Codable, Hashable, Sendable {
    public var time: Date
    public var percent: Int
    /// What the whole Mac draws, in watts.
    public var watts: Double
    public var charging: Bool
    public var pluggedIn: Bool
    /// Minutes to empty or to full, as macOS estimates it; nil while it's still working it out.
    public var minutesLeft: Int?
    /// In degrees Celsius; nil in samples from before it was recorded.
    public var temperature: Double?

    public init(time: Date, percent: Int, watts: Double, charging: Bool, pluggedIn: Bool, minutesLeft: Int? = nil, temperature: Double? = nil) {
        self.time = time
        self.percent = percent
        self.watts = watts
        self.charging = charging
        self.pluggedIn = pluggedIn
        self.minutesLeft = minutesLeft
        self.temperature = temperature
    }
}

public struct BatteryHistory: Codable, Hashable, Sendable {
    public private(set) var samples: [BatterySample] = []
    /// How much history is kept.
    public var span: TimeInterval = 24 * 3600
    /// A sample closer than this to the last point updates that point's values and keeps its
    /// time, so points stay evenly spaced however often macOS reports a change.
    public var spacing: TimeInterval = 50

    public init() {}

    public mutating func append(_ sample: BatterySample) {
        if let last = samples.last {
            if sample.time < last.time { return }
            if sample.time.timeIntervalSince(last.time) < spacing {
                var updated = sample
                updated.time = last.time
                samples[samples.count - 1] = updated
                return
            }
        }
        samples.append(sample)
        let cutoff = sample.time.addingTimeInterval(-span)
        if let keep = samples.firstIndex(where: { $0.time >= cutoff }), keep > 0 {
            samples.removeFirst(keep)
        }
    }

    public func samples(since start: Date) -> [BatterySample] {
        samples.filter { $0.time >= start }
    }
}
