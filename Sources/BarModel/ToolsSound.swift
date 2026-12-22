// Rain, sea and a fan, made of noise (docs/widgets/tools.md). Pure, and fit for the sound's own thread: nothing here
// allocates or locks.

import Foundation

public enum NoiseSound: Int, CaseIterable, Sendable {
    case rain, sea, fan

    public var name: String {
        switch self {
        case .rain: "Rain"
        case .sea: "Sea"
        case .fan: "Fan"
        }
    }
}

public struct NoiseMaker: Sendable {
    /// From nothing to all takes this long, in seconds.
    public static let fade: Float = 1.5

    private var seed: UInt32 = 0x9E37_79B9
    private var low: Float = 0, lower: Float = 0, drop: Float = 0
    private var swell: Float = 0, hum: Float = 0
    public private(set) var gain: Float = 0
    public private(set) var sound = NoiseSound.rain

    public init() {}

    /// -1 to 1.
    private mutating func white() -> Float {
        seed ^= seed << 13
        seed ^= seed >> 17
        seed ^= seed << 5
        return Float(Int32(bitPattern: seed)) / Float(Int32.max)
    }

    /// The next stretch of `wanted`, on its way to `volume`. Another sound comes after the one before has gone.
    public mutating func fill(_ out: UnsafeMutableBufferPointer<Float>, _ wanted: NoiseSound, volume: Float, rate: Float) {
        guard rate > 0 else { return }
        if gain == 0 { sound = wanted }
        let target = sound == wanted ? min(max(volume, 0), 1) : 0, step = 1 / (Self.fade * rate)
        for index in out.indices {
            gain = gain < target ? min(gain + step, target) : max(gain - step, target)
            out[index] = min(max(next(rate) * gain, -1), 1)
        }
    }

    private mutating func next(_ rate: Float) -> Float {
        let noise = white()
        switch sound {
        case .rain:
            low += 0.18 * (noise - low)
            // Drops now and then, over a steady hiss.
            if seed % 1500 == 0 { drop = 0.3 + 0.5 * abs(white()) }
            drop *= 0.994
            return (noise - low) * 0.22 + low * 0.12 + drop * noise * 0.6
        case .sea:
            low += 0.03 * (noise - low)
            lower += 0.15 * (low - lower)
            swell += 1 / (9 * rate)
            if swell >= 1 { swell -= 1 }
            let wave = 0.5 - 0.5 * cos(2 * .pi * swell), strength = 0.15 + 0.85 * wave * wave
            return lower * strength * 3.2 + noise * strength * strength * 0.07
        case .fan:
            low += 0.02 * (noise - low)
            lower += 0.06 * (low - lower)
            hum += 96 / rate
            if hum >= 1 { hum -= 1 }
            return lower * 4.5 + sin(2 * .pi * hum) * 0.025 + noise * 0.015
        }
    }
}
