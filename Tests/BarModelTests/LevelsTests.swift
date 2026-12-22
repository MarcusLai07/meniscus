import CoreGraphics
import Foundation
import Testing
@testable import BarModel

@Suite struct LevelsTests {
    /// As it is drawn: mixing rounds in the last place.
    private func same(_ one: RGBA?, _ other: RGBA) -> Bool { one?.hex == other.hex }

    @Test func aFullBatteryIsGreenAndAnEmptyOneRed() {
        func colour(_ charge: Double) -> RGBA { LevelColour.colour(LevelScale.charge.strain(charge)) }
        #expect(same(colour(1), LevelColour.green) && same(colour(0.8), LevelColour.green))
        #expect(same(colour(0.1), LevelColour.red))
        let half = LevelScale.charge.strain(0.425)
        #expect(abs(half - 0.5) < 0.001)
    }

    @Test func loadRunsTheOtherWay() {
        #expect(LevelScale.load.strain(0.14) == 0 && LevelScale.load.strain(1) == 1)
        #expect(abs(LevelScale.load.strain(0.7) - 0.5) < 0.001)
    }

    @Test func aSmallPeakOfAMacAtRestIsNotHardWork() {
        #expect(LevelScale.power(peak: 8).strain(8) == 0)
        #expect(LevelScale.power(peak: 90).strain(89) == 1)
    }

    @Test func wordsReadOnEveryColour() {
        for step in 0 ... 40 { #expect(LevelColour.colour(Double(step) / 40).contrast(with: LevelColour.ink) >= 4.5) }
    }

    @Test func aBarComesFromTheBetterEndAndAChargeFromTheWorse() {
        #expect(LevelColour.along(0.5).first == LevelColour.colour(0.2) && LevelColour.along(0.5).last == LevelColour.colour(0.5))
        #expect(LevelColour.along(0, fallsShort: true).first == LevelColour.colour(0.3))
    }

    @Test func eachMomentHasTheColourOfItsOwnValue() {
        let now = Date(timeIntervalSince1970: 1_797_501_600)
        let points = (0 ... 10).map { (time: now.addingTimeInterval(Double($0 - 10) * 30), value: $0 == 5 ? 1.0 : 0.1) }
        let colours = Past(points, until: now, span: 300, top: 1, columns: 60).colours(.load, top: 1)
        #expect(zip(colours, colours.dropFirst()).allSatisfy { $0.x <= $1.x })
        #expect(same(colours.first?.colour, LevelColour.green) && same(colours.last?.colour, LevelColour.green))
        let worst = colours.filter { same($0.colour, LevelColour.red) }
        #expect(worst.count == 1 && abs(worst[0].x - 0.5) < 0.05)
    }

    @Test func partsStandInTheirOwnOrderAndOneStays() {
        #expect(SystemPart.chosen(stored: nil) == SystemPart.usual && SystemPart.chosen(stored: ["fan"]) == SystemPart.usual)
        #expect(SystemPart.chosen(stored: ["memory", "cpu"]) == [.cpu, .memory])
        #expect(SystemPart.changed([.memory], .cpu, on: true) == [.cpu, .memory])
        #expect(SystemPart.changed([.memory], .memory, on: false) == [.memory])
    }
}
