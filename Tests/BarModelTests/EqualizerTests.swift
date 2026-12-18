// Tests for the music player's equalizer.

import Foundation
import Testing
@testable import BarModel

@Suite struct EqualizerTests {
    private func total(_ equalizer: Equalizer, at frequency: Double, rate: Double = 48000) -> Double {
        equalizer.filters(rate: rate).reduce(0) { $0 + $1.gain(at: frequency, rate: rate) }
    }

    @Test func oneBandMovesItsOwnOctave() {
        let filter = Biquad.bell(at: 1000, gain: 6, rate: 48000)
        #expect(abs(filter.gain(at: 1000, rate: 48000) - 6) < 0.001)
        #expect(abs(filter.gain(at: 60, rate: 48000)) < 0.1 && abs(filter.gain(at: 15000, rate: 48000)) < 0.1)
        #expect(abs(Biquad.bell(at: 1000, gain: -6, rate: 48000).gain(at: 1000, rate: 48000) + 6) < 0.001)
    }

    @Test(arguments: [44100.0, 48000, 96000, 16000]) func nothingGetsLouderThanItWas(rate: Double) {
        var loudest = -Double.infinity
        for gains in Equalizer.presets.map(\.gains) + [Array(repeating: 12, count: 10), [12, -12, 12, -12, 12, -12, 12, -12, 12, -12]] {
            let equalizer = Equalizer(on: true, gains: gains)
            for step in 0 ... 300 {
                let frequency = 20 * pow(min(20000, rate / 2 * 0.99) / 20, Double(step) / 300)
                loudest = max(loudest, total(equalizer, at: frequency, rate: rate))
            }
        }
        #expect(loudest < 0.05)
    }

    @Test func loweringABandLeavesTheRestAsLoudAsItWas() {
        let equalizer = Equalizer(on: true, gains: [0, 0, 0, 0, 0, 0, 0, 0, -12, 0])
        #expect(abs(total(equalizer, at: 100)) < 0.1 && total(equalizer, at: 8000) < -11)
    }

    @Test func filtersAreStable() {
        for rate in [16000.0, 44100, 192_000] {
            for filter in Equalizer(on: true, gains: Array(repeating: -12, count: 10)).filters(rate: rate) {
                #expect(abs(filter.a2) < 1 && abs(filter.a1) < 1 + filter.a2)
            }
        }
    }

    @Test func leavesTheSoundAloneWhenItChangesNothing() {
        #expect(!Equalizer().shapes && !Equalizer(on: true).shapes && !Equalizer(gains: [6]).shapes)
        #expect(Equalizer(on: true, gains: [6]).shapes)
        #expect(Equalizer().preset?.name == "Flat" && Equalizer(gains: [1.5]).preset == nil)
    }

    @Test func oddValuesAreHeldBack() throws {
        var equalizer = Equalizer(gains: [99, -99, .nan])
        #expect(equalizer.gains == [12, -12, 0, 0, 0, 0, 0, 0, 0, 0])
        equalizer[4] = 40
        #expect(equalizer[4] == 12)
        let saved = try JSONDecoder().decode(Equalizer.self, from: JSONEncoder().encode(equalizer))
        #expect(saved == equalizer)
        #expect(try JSONDecoder().decode(Equalizer.self, from: Data(#"{"on":true,"gains":[50,1]}"#.utf8)).gains == [12, 1, 0, 0, 0, 0, 0, 0, 0, 0])
    }

    private let tank = CGSize(width: 380, height: 150)

    @Test func theSurfaceGoesThroughEveryFloatAndStaysInTheTank() {
        for gains in Equalizer.presets.map(\.gains) + [[12, -12, 12, -12, 12, -12, 12, -12, 12, -12], Array(repeating: 12, count: 10)] {
            let equalizer = Equalizer(on: true, gains: gains), box = equalizer.surface(in: tank).boundingBoxOfPath
            #expect(box.minY >= 0 && box.maxY <= 150 && box.minX <= 0 && box.maxX >= 380)
            for band in gains.indices {
                let float = Equalizer.float(band, gain: gains[band], in: tank)
                #expect(abs(equalizer.height(at: float.x, in: tank) - float.y) <= 0.5)
            }
        }
    }

    @Test func theSurfaceNeverSwingsPastTheFloatsBesideIt() {
        for gains in Equalizer.presets.map(\.gains) + [[12, -12, 12, -12, 0, 0, 0, 12, 12, -3]] {
            let equalizer = Equalizer(on: true, gains: gains), floats = gains.indices.map { Equalizer.float($0, gain: gains[$0], in: tank) }
            for (one, next) in zip(floats, floats.dropFirst()) {
                for x in stride(from: one.x, through: next.x, by: 1) {
                    let y = equalizer.height(at: x, in: tank)
                    #expect(y >= min(one.y, next.y) - 0.01 && y <= max(one.y, next.y) + 0.01)
                }
            }
            // Level outside them.
            #expect(equalizer.height(at: 0, in: tank) == floats[0].y && equalizer.height(at: 380, in: tank) == floats[9].y)
        }
    }

    @Test func theFloatsLieInTheMiddleOfTheirTenthAndKeepOffTheEnds() {
        #expect(Equalizer.float(0, gain: 0, in: tank) == CGPoint(x: 19, y: 75))
        #expect(Equalizer.float(9, gain: 12, in: tank) == CGPoint(x: 361, y: 8) && Equalizer.float(4, gain: -12, in: tank).y == 142)
    }

    @Test func aPullFindsItsBandAndItsGain() {
        #expect(Equalizer.band(at: 19, in: tank) == 0 && Equalizer.band(at: 361, in: tank) == 9 && Equalizer.band(at: -20, in: tank) == 0)
        #expect(Equalizer.band(at: 37.9, in: tank) == 0 && Equalizer.band(at: 38, in: tank) == 1 && Equalizer.band(at: 900, in: tank) == 9)
        #expect(Equalizer.gain(at: 75, in: tank) == 0 && Equalizer.gain(at: 8, in: tank) == 12 && Equalizer.gain(at: 400, in: tank) == -12)
        // 3 pt above the middle is 0.54 dB, which is still 0.
        #expect(Equalizer.gain(at: 72, in: tank) == 0 && Equalizer.gain(at: 71, in: tank) == 0.5)
    }
}
