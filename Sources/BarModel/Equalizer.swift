// The music player's equalizer as data (docs/MUSIC.md §2): ten bands an octave apart, and the
// filters they make, and the surface they float on in Liquid. Pure: touches no sound.

import CoreGraphics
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

/// As one surface in a tank (docs/THEMES.md), with a float on it for each band. From the tank's top left corner.
extension Equalizer {
    /// The floats stay this far from the top and the bottom.
    private static let rest: CGFloat = 8

    /// The middle of one. 0 dB is half way up.
    public static func float(_ band: Int, gain: Double, in size: CGSize) -> CGPoint {
        CGPoint(x: (CGFloat(band) + 0.5) * size.width / CGFloat(bands.count), y: size.height / 2 - held(gain) / limit * (size.height / 2 - rest))
    }

    /// The band whose tenth of the tank that is in, or the nearest.
    public static func band(at x: CGFloat, in size: CGSize) -> Int {
        min(max(Int((x / size.width * CGFloat(bands.count)).rounded(.down)), 0), bands.count - 1)
    }

    /// What a float pulled there stands for: in half steps, and the middle is easy to find again.
    public static func gain(at y: CGFloat, in size: CGSize) -> Double {
        let gain = held((size.height / 2 - y) / (size.height / 2 - rest) * limit)
        return abs(gain) < 0.6 ? 0 : (gain * 2).rounded() / 2
    }

    /// Where the surface is: through every float, never past the two beside it, and level outside the first and the last.
    public func height(at x: CGFloat, in size: CGSize) -> CGFloat {
        let step = size.width / CGFloat(gains.count), along = x / step - 0.5
        guard along > 0 else { return place(0, size) }
        guard along < CGFloat(gains.count - 1) else { return place(gains.count - 1, size) }
        // A cubic between two floats, with a slope at each that keeps it between them.
        let band = Int(along), t = along - CGFloat(band), from = place(band, size), to = place(band + 1, size)
        return from + (to - from) * t * t * (3 - 2 * t) + slope(band, size) * t * (1 - t) * (1 - t) - slope(band + 1, size) * t * t * (1 - t)
    }

    /// What lies under it, from side to side.
    public func surface(in size: CGSize) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: size.height))
        for x in stride(from: 0, to: size.width, by: 1) { path.addLine(to: CGPoint(x: x, y: height(at: x, in: size))) }
        path.addLine(to: CGPoint(x: size.width, y: height(at: size.width, in: size)))
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.closeSubpath()
        return path
    }

    private func place(_ band: Int, _ size: CGSize) -> CGFloat { Self.float(band, gain: gains[band], in: size).y }

    /// How steep it is at a float, for each band's width: level at a top, a bottom and both ends, and otherwise
    /// between its two sides, nearer to the gentler one.
    private func slope(_ band: Int, _ size: CGSize) -> CGFloat {
        guard band > 0, band < gains.count - 1 else { return 0 }
        let before = place(band, size) - place(band - 1, size), after = place(band + 1, size) - place(band, size)
        return before * after > 0 ? 2 * before * after / (before + after) : 0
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
