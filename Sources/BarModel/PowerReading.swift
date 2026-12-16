// Where the Mac's power comes from at one moment, and the battery's state (docs/ENGINE.md 4.3). Pure.

import Foundation

public struct PowerReading: Hashable, Sendable {
    public struct Adapter: Hashable, Sendable {
        /// What it delivers now.
        public var watts: Double
        /// The most it can, when it says so.
        public var limit: Int?

        public init(watts: Double, limit: Int? = nil) {
            self.watts = watts
            self.limit = limit
        }
    }

    public enum Source: Hashable, Sendable {
        case adapter, battery
        /// Plugged in, but the Mac uses more than the adapter gives.
        case both
    }

    /// What the whole Mac uses, in watts.
    public var system: Double
    /// Nil while it is unplugged.
    public var adapter: Adapter?
    /// Into the battery, or out of it below zero, in watts.
    public var battery: Double
    public var charging: Bool
    /// In degrees Celsius.
    public var temperature: Double?
    public var cycles: Int?

    public init(system: Double, adapter: Adapter?, battery: Double, charging: Bool, temperature: Double? = nil, cycles: Int? = nil) {
        self.system = system
        self.adapter = adapter
        self.battery = battery
        self.charging = charging
        self.temperature = temperature
        self.cycles = cycles
    }

    public var source: Source {
        guard adapter != nil else { return .battery }
        // Less than half a watt comes and goes with nothing behind it.
        return battery < -0.5 ? .both : .adapter
    }
}
