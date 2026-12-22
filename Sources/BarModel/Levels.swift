// Red, yellow and green for what has a good end and a bad one (docs/THEMES.md, "Colours by level"): the battery's charge, and
// how hard the Mac works. Pure.

import CoreGraphics

/// Where something begins to be less than good, and where it is bad. The bad end may be the lower one, as for a charge.
public struct LevelScale: Hashable, Sendable {
    public var good: Double, bad: Double
    public init(good: Double, bad: Double) { (self.good, self.bad) = (good, bad) }

    /// 0 for good, 0.5 halfway, 1 for bad.
    public func strain(_ value: Double) -> Double { min(max((value - good) / (bad - good), 0), 1) }

    /// The battery, from 0 to 1.
    public static let charge = LevelScale(good: 0.7, bad: 0.15)
    /// How much of its first charge a battery still takes.
    public static let health = LevelScale(good: 0.88, bad: 0.65)
    /// The processors' and the graphics', from 0 to 1.
    public static let load = LevelScale(good: 0.45, bad: 0.95)
    /// How full a disk is.
    public static let disk = LevelScale(good: 0.75, bad: 0.97)
    /// In degrees Celsius.
    public static let chip = LevelScale(good: 60, bad: 100)
    public static let battery = LevelScale(good: 30, bad: 42)

    /// What the Mac draws, in watts, against the most it drew lately. A Mac at rest has small peaks too, which aren't hard work.
    public static func power(peak: Double) -> LevelScale {
        let most = max(peak, 40)
        return LevelScale(good: load.good * most, bad: load.bad * most)
    }
}

public enum LevelColour {
    static let green = RGBA(0x30D158), yellow = RGBA(0xFFD60A), red = RGBA(0xFF453A)
    /// Reads on every one of them.
    public static let ink = RGBA(0x000000)

    public static func colour(_ strain: Double) -> RGBA {
        let strain = min(max(strain, 0), 1)
        return strain < 0.5 ? green.mixed(with: yellow, strain * 2) : yellow.mixed(with: red, strain * 2 - 1)
    }

    /// Along a bar that ends at `strain`: it comes from a little less of it, or from a little more where less is worse.
    public static func along(_ strain: Double, fallsShort: Bool = false) -> [RGBA] {
        let from = strain + (fallsShort ? 0.3 : -0.3)
        return [colour(from), colour((from + strain) / 2), colour(strain)]
    }
}

extension Past {
    /// Each moment in the colour of its own value. `top`: what 1 stands for.
    public func colours(_ scale: LevelScale, top: Double) -> [(x: Double, colour: RGBA)] {
        stretches.flatMap(\.points).map { (Double($0.x), LevelColour.colour(scale.strain(Double($0.y) * top))) }
    }
}
