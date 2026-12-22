import Foundation
import Testing
@testable import BarModel

@Suite struct SystemLoadTests {
    @Test func loadIsWhatWasBusySince() {
        let before = CPUTicks(busy: 100, idle: 300)
        #expect(CPUTicks(busy: 134, idle: 366).load(since: before) == 0.34)
        #expect(before.load(since: before) == nil)
        #expect(CPUTicks(busy: 5, idle: 5).load(since: before) == nil)
    }

    @Test func aRateNeedsTimeAndCountersThatOnlyGrow() {
        let before = NetworkBytes(received: 1000, sent: 500)
        let rate = NetworkBytes(received: 5000, sent: 1500).rate(since: before, over: 2)
        #expect(rate?.down == 2000 && rate?.up == 500)
        #expect(NetworkBytes(received: 10, sent: 1500).rate(since: before, over: 2) == nil)
        #expect(NetworkBytes(received: 5000, sent: 1500).rate(since: before, over: 0) == nil)
    }

    @Test func wordsForSizes() {
        #expect(SystemWords.bytes(12_240_656_794, by: 1024) == "11.4 GB")
        #expect(SystemWords.bytes(212_400_000_000, by: 1000) == "212 GB")
        #expect(SystemWords.bytes(999_700_000, by: 1000) == "1.0 GB")
        #expect(SystemWords.bytes(0, by: 1000) == "0 B")
        #expect(SystemWords.rate(3_100_000) == ("3.1", "MB/s"))
        #expect(SystemWords.rate(45_200) == ("45", "KB/s"))
        #expect(SystemWords.rate(12) == ("0", "KB/s"))
        #expect(SystemWords.up(4 * 86400 + 70) == "up 4 days")
        #expect(SystemWords.up(3700) == "up 1 hour")
    }

    @Test func aRatesLevelGrowsTenfoldAtATime() {
        #expect(SystemWords.level(ofRate: 500) == 0)
        #expect(abs(SystemWords.level(ofRate: 1_000_000) - 0.6) < 0.001)
        #expect(SystemWords.level(ofRate: 1e12) == 1)
    }

    @Test func sensorsThatSleepDontCount() {
        let heat = Temperatures([("PMU tdie1", 41.2), ("PMU tdie7", 45.4), ("PMU tdev1", -22), ("PMU tcal", 52), ("gas gauge battery", 27.5), ("gas gauge battery", 28)])
        #expect(heat == Temperatures(chip: 45.4, battery: 28))
        #expect(Temperatures([("PMU tdie1", -22)]) == Temperatures())
    }

    @Test func busyOnlyAfterAWhile() {
        var spell = BusySpell()
        let start = Date(timeIntervalSince1970: 0)
        let steps: [(Double, TimeInterval)] = [(0.95, 0), (0.85, 60), (0.92, 121), (0.5, 125), (0.95, 130)]
        let long = steps.map { spell.isLong($0.0, at: start + $0.1) }
        #expect(long == [false, false, true, false, false])
    }
}
