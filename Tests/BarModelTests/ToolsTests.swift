import Foundation
import Testing
@testable import BarModel

@Suite struct ToolsTests {
    @Test func aColourSaysItselfThreeWays() {
        let blue = ToolColour(hex: "#3E7BFA")
        #expect(blue?.hex == "#3E7BFA")
        #expect(blue?.rgb == "rgb 62 123 250")
        #expect(blue?.hsl == "hsl 221 95 61")
        #expect(ToolColour(red: 2, green: -1, blue: .nan).hex == "#FF0000")
        #expect(ToolColour(hex: "000000")?.hsl == "hsl 0 0 0")
        #expect(ToolColour(hex: "#FFFFFF")?.hsl == "hsl 0 0 100")
        #expect(ToolColour(hex: "#12345") == nil && ToolColour(hex: "#GGGGGG") == nil && ToolColour(hex: "+12345") == nil)
    }

    @Test func sevenColoursAreKeptNewestFirst() {
        var kept: [ToolColour] = []
        for n in 0 ..< 9 { kept = ToolColour.kept(kept, adding: ToolColour(red: Double(n) / 10, green: 0, blue: 0)) }
        #expect(kept.count == 7)
        let again = ToolColour.kept(kept, adding: kept[3])
        #expect(again.first == kept[3] && again.count == 7)
    }

    @Test func unitsByTheirExactFactors() {
        #expect(ToolQuantity.length.convert(1, from: "in", to: "cm")! == 2.54)
        #expect(abs(ToolQuantity.length.convert(1, from: "mi", to: "m")! - 1609.344) < 1e-9)
        #expect(abs(ToolQuantity.length.convert(1, from: "yd", to: "ft")! - 3) < 1e-9)
        #expect(abs(ToolQuantity.weight.convert(1, from: "st", to: "lb")! - 14) < 1e-9)
        #expect(abs(ToolQuantity.weight.convert(1, from: "lb", to: "oz")! - 16) < 1e-9)
        #expect(ToolQuantity.temperature.convert(100, from: "c", to: "f")! == 212)
        #expect(ToolQuantity.temperature.convert(-40, from: "f", to: "c")! == -40)
        #expect(ToolQuantity.temperature.convert(0, from: "c", to: "k")! == 273.15)
        #expect(ToolQuantity.length.convert(1, from: "kg", to: "m") == nil)
        #expect(ToolQuantity.length.convert(.greatestFiniteMagnitude, from: "km", to: "mm") == nil)
        #expect(ToolQuantity.money.convert(1, from: "EUR", to: "USD") == nil)
    }

    @Test func numbersAsTypedAndSaid() {
        #expect(ToolNumber.parse("180", decimal: ".") == 180)
        #expect(ToolNumber.parse("1,000", decimal: ".") == 1000)
        #expect(ToolNumber.parse("1,234.5", decimal: ".") == 1234.5)
        #expect(ToolNumber.parse("2,5", decimal: ".") == 2.5)
        #expect(ToolNumber.parse("0,125", decimal: ".") == 0.125)
        #expect(ToolNumber.parse("1.000,5", decimal: ",") == 1000.5)
        #expect(ToolNumber.parse("1.5", decimal: ",") == 1.5)
        #expect(ToolNumber.parse("−40", decimal: ".") == -40)
        #expect(ToolNumber.parse("", decimal: ".") == nil)
        #expect(ToolNumber.parse("nan", decimal: ".") == nil)
        #expect(ToolNumber.parse("1e9", decimal: ".") == nil)
        #expect(ToolNumber.parse("12a", decimal: ".") == nil)
        #expect(ToolNumber.words(5.905511811, money: false, decimal: ".") == "5.91")
        #expect(ToolNumber.words(180, money: false, decimal: ".") == "180")
        #expect(ToolNumber.words(0.000621371, money: false, decimal: ".") == "0.0006214")
        #expect(ToolNumber.words(108, money: true, decimal: ",") == "108,00")
        #expect(ToolNumber.words(0, money: false, decimal: ".") == "0")
        #expect(ToolNumber.words(.infinity, money: false, decimal: ".") == "")
    }

    @Test func ratesAreOnlyWhatWasPublished() {
        let answer = Data("""
        [{"date":"2026-12-21","base":"EUR","quote":"USD","rate":1.25},{"date":"2026-12-21","base":"EUR","quote":"GBP","rate":0.8},
         {"date":"2022-03-01","base":"EUR","quote":"RUB","rate":117},{"date":"2026-12-21","base":"EUR","quote":"XXXX","rate":2},
         {"date":"2026-12-21","base":"EUR","quote":"JPY","rate":0},{"date":"2026-12-21","base":"USD","quote":"CHF","rate":1}]
        """.utf8)
        let now = Date(timeIntervalSince1970: 1_797_900_000)
        let rates = MoneyRates(answer: answer, fetched: now)
        #expect(rates?.currencies == ["EUR", "GBP", "USD"])
        #expect(rates?.day == "2026-12-21")
        #expect(ToolQuantity.money.convert(10, from: "USD", to: "GBP", rates: rates) == 6.4)
        #expect(ToolQuantity.money.convert(10, from: "USD", to: "RUB", rates: rates) == nil)
        #expect(rates?.dayWords(now) == "21 Dec")
        #expect(rates?.isOld(now.addingTimeInterval(86399)) == false)
        #expect(rates?.isOld(now.addingTimeInterval(86400)) == true)
        #expect(rates?.isOld(now.addingTimeInterval(-60)) == true)
        #expect(MoneyRates(answer: Data("{}".utf8), fetched: now) == nil)
        #expect(MoneyRates(answer: Data("[]".utf8), fetched: now) == nil)
    }

    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func date(_ calendar: Calendar, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    @Test func aDayEndsAtThePersonsMidnight() {
        let here = calendar("Europe/London")
        var habits = Habits()
        habits.add("Walk")
        habits.toggle(1, now: date(here, 12, 21, 23, 59), calendar: here)
        let before = Habits.week(date(here, 12, 21, 23, 59), here), after = Habits.week(date(here, 12, 22, 0, 1), here)
        #expect(before.last == after[5])
        #expect(habits.all[0].days.contains(after[5]) && !habits.all[0].days.contains(after[6]))
        // Elsewhere it is already the next day.
        #expect(Habits.week(date(here, 12, 21, 23, 59), calendar("Asia/Tokyo")).last == after.last)
    }

    @Test func aShortDayIsStillOneDay() {
        // The clocks go forward at midnight there.
        let santiago = calendar("America/Santiago")
        for day in 1 ... 12 { #expect(Set(Habits.week(date(santiago, 9, day, 0, 30), santiago)).count == 7) }
    }

    @Test func fiveHabitsNamedByThePerson() {
        var habits = Habits()
        let blank = habits.add("   ")
        #expect(!blank)
        let five = ["a", "b", "c", "d", "e"].map { habits.add($0) }, sixth = habits.add("f")
        #expect(five == [true, true, true, true, true] && !sixth)
        habits.remove(2)
        let long = habits.add(String(repeating: "x", count: 80))
        #expect(long)
        #expect(habits.all.last?.id == 2 && habits.all.last?.name.count == 24)
        habits.rename(1, "  Read  ")
        habits.rename(3, " ")
        #expect(habits.all[0].name == "Read" && habits.all[1].name == "c")
        #expect(Habits(stored: habits.stored) == habits)
        #expect(Habits(stored: Data("junk".utf8)).all.isEmpty)
        #expect(Habits(stored: nil).all.isEmpty)
    }

    @Test func todayFillsAndEmptiesAndOldDaysGo() {
        let here = calendar("Europe/London"), now = date(here, 12, 22, 10)
        var habits = Habits([Habit(id: 1, name: "Walk", days: ["old"])])
        habits.toggle(1, now: now, calendar: here)
        #expect(habits.all[0].days == [Habits.week(now, here)[6]])
        habits.toggle(1, now: now, calendar: here)
        #expect(habits.all[0].days.isEmpty)
    }

    @Test func screencaptureAndFiles() {
        #expect(ShotKind.area.arguments("/a.png") == ["-i", "-tpng", "/a.png"])
        #expect(ShotKind.window.arguments("/a.png") == ["-i", "-w", "-tpng", "/a.png"])
        #expect(ShotKind.screen.arguments("/a.png") == ["-tpng", "/a.png"])
        #expect(ToolsWords.clock(24.9) == "0:24")
        #expect(ToolsWords.clock(3723) == "1:02:03")
        #expect(ToolsWords.clock(.nan) == "0:00")
        let now = Date(timeIntervalSince1970: 0), utc = TimeZone(identifier: "UTC")!
        let first = "Memo 1970-01-01 at 00.00.00.m4a"
        #expect(ToolsWords.file("Memo", "m4a", now: now, timeZone: utc) { _ in false } == first)
        #expect(ToolsWords.file("Memo", "m4a", now: now, timeZone: utc) { $0 == first } == "Memo 1970-01-01 at 00.00.00 2.m4a")
        #expect(ToolKind.shown(hidden: ["mic", "nonsense"]).count == ToolKind.allCases.count - 1)
    }

    @Test func noiseFadesInAndOutAndStaysInBounds() {
        for sound in NoiseSound.allCases {
            var maker = NoiseMaker()
            var buffer = [Float](repeating: 0, count: 8000)
            func play(_ volume: Float, seconds: Int, _ wanted: NoiseSound) -> Float {
                var peak: Float = 0
                for _ in 0 ..< seconds {
                    buffer.withUnsafeMutableBufferPointer { maker.fill($0, wanted, volume: volume, rate: 8000) }
                    peak = max(peak, buffer.map(abs).max() ?? 0)
                }
                return peak
            }
            buffer.withUnsafeMutableBufferPointer { maker.fill(UnsafeMutableBufferPointer(rebasing: $0[0 ..< 80]), sound, volume: 1, rate: 8000) }
            #expect(maker.gain < 0.02)
            let peak = play(1, seconds: 12, sound)
            #expect(peak > 0.05 && peak <= 1)
            #expect(maker.gain == 1)
            _ = play(0, seconds: 2, sound)
            #expect(maker.gain == 0 && play(0, seconds: 1, sound) == 0)
        }
    }

    @Test func anotherSoundComesAfterTheFirstHasGone() {
        var maker = NoiseMaker()
        var buffer = [Float](repeating: 0, count: 8000)
        for _ in 0 ..< 2 { buffer.withUnsafeMutableBufferPointer { maker.fill($0, .rain, volume: 1, rate: 8000) } }
        buffer.withUnsafeMutableBufferPointer { maker.fill($0, .fan, volume: 1, rate: 8000) }
        #expect(maker.sound == .rain && maker.gain < 1)
        for _ in 0 ..< 3 { buffer.withUnsafeMutableBufferPointer { maker.fill($0, .fan, volume: 1, rate: 8000) } }
        #expect(maker.sound == .fan && maker.gain == 1)
    }
}
