// What the Visualizer moves to (docs/VISUALIZER.md §2): how loud each part of the sound is, from bass to
// treble, as smooth values between 0 and 1. Pure: is given loudness, and touches no sound.

import Foundation

public struct Spectrum: Equatable, Sendable {
    /// Bands of equal width to the ear, from `lowest` to `highest` Hz.
    public static let count = 32
    static let lowest = 40.0, highest = 14000.0
    /// From silent to full, in dB under the loudest.
    private static let depth = 34.0
    /// What counts as the loudest at least, so that a hiss stays dark.
    private static let floor = -52.0

    public private(set) var bands = [Double](repeating: 0, count: count)
    /// How much is playing at all: 0 at rest, 1 a moment after music starts.
    public private(set) var presence = 0.0
    /// Jumps on a beat and falls off.
    public private(set) var beat = 0.0
    /// Bass, middle and treble, which swell and sink more slowly than the bands.
    public private(set) var thirds = [0.0, 0, 0]
    private static let ranges = [0 ..< 10, 10 ..< 21, 21 ..< count]
    /// How high the sea of Tide stands, as a part of the display's height: low at rest, and never past a third with its waves.
    public var sea: Double { 0.07 + 0.23 * swell }
    /// How much there is of everything, the bass most. The slowest of all to come and go.
    private var swell = 0.0
    private var loudest = floor
    private var bass = 0.0

    public init() {}

    public var isResting: Bool { presence < 0.004 && beat < 0.004 && (bands + thirds + [swell]).allSatisfy { $0 < 0.004 } }

    /// Which of a transform's steps belong to each band, at least one each.
    public static func steps(rate: Double, size: Int) -> [Range<Int>] {
        let step = rate / Double(size), last = size / 2
        func edge(_ band: Int) -> Int { Int((lowest * pow(highest / lowest, Double(band) / Double(count)) / step).rounded()) }
        return (0 ..< count).map { band in
            let from = min(max(edge(band), 1), last - 1)
            return from ..< min(max(edge(band + 1), from + 1), last)
        }
    }

    /// The next moment: each band's mean power, where a full-scale tone is about 1, or nil while nothing is heard.
    public mutating func take(_ powers: [Double]?, after seconds: Double) {
        let seconds = min(max(seconds, 0), 0.25)
        func toward(_ value: Double, _ goal: Double, rise: Double, fall: Double) -> Double {
            goal + (value - goal) * exp(-seconds / (goal > value ? rise : fall))
        }
        // Music is weaker the higher it goes, by about as much as this makes up for.
        let heights = (powers ?? []).prefix(Self.count).enumerated().map { 10 * log10(max($1, 1e-12)) + 0.55 * Double($0) }
        let top = heights.max() ?? -120, heard = top > Self.floor - 12
        loudest = max(top, loudest - 2.5 * seconds, Self.floor)
        for band in bands.indices {
            let goal = band < heights.count && heard ? min(max((heights[band] - loudest + Self.depth) / Self.depth, 0), 1) : 0
            bands[band] = toward(bands[band], goal, rise: 0.025, fall: heard ? 0.2 : 0.5)
        }
        for (index, range) in Self.ranges.enumerated() {
            // One clear note counts for as much as many faint ones.
            let part = bands[range], goal = (part.reduce(0, +) / Double(part.count) + (part.max() ?? 0)) / 2
            thirds[index] = toward(thirds[index], goal, rise: 0.07, fall: 0.7)
        }
        presence = toward(presence, heard ? 1 : 0, rise: 0.5, fall: 1)
        swell = toward(swell, presence * (0.5 * thirds[0] + 0.3 * thirds[1] + 0.2 * thirds[2]), rise: 1, fall: 1.2)
        let now = bands[0 ..< 7].reduce(0, +) / 7
        beat = max(beat * exp(-seconds / 0.22), min((now - bass) * 2.4, 1))
        bass = toward(bass, now, rise: 0.25, fall: 0.25)
    }
}
