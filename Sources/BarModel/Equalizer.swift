// The music player's equalizer as data (docs/MUSIC.md §2): ten bands an octave apart, and the
// filters they make. Pure: touches no sound.

import Foundation

public struct Equalizer: Codable, Equatable, Sendable {
    /// The middle of each band, in Hz.
    public static let bands: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    /// How far a band goes up or down, in dB.
    public static let limit = 12.0

    public var on: Bool
    /// One per band, in dB.
    public private(set) var gains: [Double]

    public init(on: Bool = false, gains: [Double] = []) {
        self.on = on
        self.gains = Self.bands.indices.map { gains.indices.contains($0) ? Self.held(gains[$0]) : 0 }
    }

    /// Saved values go through the same checks as any others.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(on: values.decode(Bool.self, forKey: .on), gains: values.decode([Double].self, forKey: .gains))
    }

    private static func held(_ gain: Double) -> Double { gain.isFinite ? min(max(gain, -limit), limit) : 0 }

    public subscript(band: Int) -> Double {
        get { gains[band] }
        set { gains[band] = Self.held(newValue) }
    }

    public struct Preset: Identifiable, Sendable {
        public let name: String
        public let gains: [Double]
        public var id: String { name }
    }

    public static let presets = [
        Preset(name: "Flat", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        Preset(name: "Bass", gains: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        Preset(name: "Vocal", gains: [-3, -2, -1, 1, 3, 4, 3, 1, 0, -1]),
        Preset(name: "Treble", gains: [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]),
        Preset(name: "Full", gains: [5, 4, 2, 0, -1, -1, 0, 2, 4, 5]),
    ]

    public var preset: Preset? { Self.presets.first { $0.gains == gains } }

    /// Whether it changes anything. If not, the sound is left alone.
    public var shapes: Bool { on && gains.contains { abs($0) >= 0.1 } }

    /// One filter per band. The first also turns everything down by as much as the bands add
    /// up to at most, so that loud music isn't cut off.
    public func filters(rate: Double) -> [Biquad] {
        var filters = zip(Self.bands, gains).map { Biquad.bell(at: $0, gain: $1, rate: rate) }
        // Near the top of what the rate can hold the bells get narrow, so the bands' middles count too.
        let steps = stride(from: 0.0, through: 1, by: 0.005).map { 20 * pow(min(20000, rate / 2) / 20, $0) }
        let highest = (steps + Self.bands.filter { $0 < rate / 2 }).map { frequency in
            filters.reduce(0) { $0 + $1.gain(at: frequency, rate: rate) }
        }.max() ?? 0
        if highest > 0 { filters[0] = filters[0].scaled(by: pow(10, -highest / 20)) }
        return filters
    }
}

/// A second-order filter, as y = b0·x + b1·x₁ + b2·x₂ − a1·y₁ − a2·y₂.
public struct Biquad: Equatable, Sendable {
    public var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0

    public var values: [Double] { [b0, b1, b2, a1, a2] }

    /// Raises or lowers the octave around a frequency (the well-known "cookbook" peaking filter).
    static func bell(at frequency: Double, gain: Double, rate: Double) -> Biquad {
        // A headset on a call runs so slowly that the top bands don't exist.
        guard gain != 0, frequency < rate * 0.45 else { return Biquad() }
        let a = pow(10, gain / 40), angle = 2 * Double.pi * frequency / rate
        let width = sin(angle) / (2 * 1.41), top = 1 + width / a
        return Biquad(b0: (1 + width * a) / top, b1: -2 * cos(angle) / top, b2: (1 - width * a) / top,
                      a1: -2 * cos(angle) / top, a2: (1 - width / a) / top)
    }

    func scaled(by factor: Double) -> Biquad {
        Biquad(b0: b0 * factor, b1: b1 * factor, b2: b2 * factor, a1: a1, a2: a2)
    }

    /// What it does to one frequency, in dB.
    public func gain(at frequency: Double, rate: Double) -> Double {
        let angle = 2 * Double.pi * frequency / rate
        func size(_ zero: Double, _ one: Double, _ two: Double) -> Double {
            hypot(zero + one * cos(angle) + two * cos(2 * angle), one * sin(angle) + two * sin(2 * angle))
        }
        return 20 * log10(size(b0, b1, b2) / size(1, a1, a2))
    }
}
