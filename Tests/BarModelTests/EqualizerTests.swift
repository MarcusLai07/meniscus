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
}
