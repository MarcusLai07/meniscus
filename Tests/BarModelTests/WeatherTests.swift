import Foundation
import Testing
@testable import BarModel

@Suite struct WeatherTests {
    /// Ten in the morning, at a made-up day.
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func data(_ json: String) -> Data { Data(json.utf8) }
    private func at(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }
    private func quarters(_ rain: [Double]) -> [Forecast.Step] { rain.indices.map { .init(time: at(Double($0 + 1) * 15), precipitation: rain[$0]) } }

    @Test func aMadeUpAnswerWithHolesIsRead() throws {
        let forecast = try #require(Forecast(data: data("""
        {"current": {"temperature_2m": 21.4, "apparent_temperature": null, "weather_code": 3, "is_day": 0},
         "hourly": {"time": [1800000000, null, 1800007200], "temperature_2m": [20, 21], "weather_code": ["x", 1, 61], "precipitation_probability": [null, 10, 500]},
         "daily": {"time": [1799970000], "temperature_2m_max": [null]}}
        """)))
        #expect(forecast.now == .init(temperature: 21.4, feels: nil, code: 3, isDay: false))
        #expect(forecast.quarters.isEmpty)
        #expect(forecast.hours.count == 2)
        #expect(forecast.hours[0].temperature == 20 && forecast.hours[0].code == nil && forecast.hours[0].isDay)
        #expect(forecast.hours[1].temperature == nil && forecast.hours[1].code == 61 && forecast.hours[1].chance == nil)
        #expect(forecast.days == [.init(time: Date(timeIntervalSince1970: 1_799_970_000))])
    }

    @Test func anAnswerWithNothingToShowIsNone() {
        #expect(Forecast(data: data("{}")) == nil)
        #expect(Forecast(data: data("[1, 2]")) == nil)
        #expect(Forecast(data: data("<html>")) == nil)
        #expect(Forecast(data: data(#"{"current": {"temperature_2m": 9000}}"#)) == nil)
    }

    @Test func matchesAreRoundedAndOddOnesLeftOut() throws {
        let found = try #require(WeatherPlace.matches(from: data("""
        {"results": [{"name": "Sampletown", "admin1": "North", "country": "Nowhere", "latitude": 12.34567, "longitude": -1.005, "timezone": "Europe/London"},
                     {"name": "No zone", "latitude": 1, "longitude": 1}, 7,
                     {"name": "Far", "latitude": 200, "longitude": 1, "timezone": "Europe/London"}]}
        """)))
        #expect(found.count == 1)
        #expect(found[0].latitude == 12.35 && found[0].area == "North, Nowhere")
        #expect(WeatherPlace.matches(from: data(#"{"generationtime_ms": 0.1}"#)) == [])
        #expect(WeatherPlace.matches(from: data(#"{"error": true}"#)) == nil)
        #expect(WeatherPlace.matches(from: data("no")) == nil)
    }

    @Test func rainBeginsWhenTheQuarterItFellInDid() {
        let forecast = Forecast(now: .init(isDay: true), quarters: quarters([0, 0, 0.4, 0.2, 0]))
        #expect(RainSpell.next(in: forecast, at: now) == RainSpell(start: at(30), end: at(60)))
        #expect(RainSpell.next(in: Forecast(now: .init(isDay: true), quarters: quarters([0, 0])), at: now) == nil)
    }

    @Test func withoutQuartersTheHoursSay() {
        let hours: [Forecast.Step] = [.init(time: at(60), precipitation: 0), .init(time: at(120), code: 73)]
        // Quarters that are all null count as none.
        let forecast = Forecast(now: .init(isDay: true), quarters: [.init(time: at(15))], hours: hours)
        #expect(RainSpell.next(in: forecast, at: now) == RainSpell(start: at(60), end: at(120), isSnow: true))
    }

    @Test func theHoursGoOnWhereTheQuartersEnd() {
        let forecast = Forecast(now: .init(isDay: true), quarters: quarters([0, 0]), hours: [.init(time: at(60), precipitation: 1)])
        #expect(RainSpell.next(in: forecast, at: now) == RainSpell(start: at(30), end: at(60)))
    }

    @Test func eachSpellIsToldOfOnce() {
        var watch = RainWatch()
        let spell = RainSpell(start: at(40), end: at(100))
        #expect(watch.news(spell, rainingNow: false, at: now) == spell)
        #expect(watch.news(spell, rainingNow: false, at: at(10)) == spell)
        watch.saw(spell, at: at(10))
        #expect(watch.news(spell, rainingNow: false, at: at(15)) == nil)
        // The forecast moved it a little: still the same rain.
        #expect(watch.news(RainSpell(start: at(55), end: at(110)), rainingNow: false, at: at(30)) == nil)
        let later = RainSpell(start: at(300), end: at(330))
        #expect(watch.news(later, rainingNow: false, at: at(120)) == nil)
        #expect(watch.news(later, rainingNow: false, at: at(250)) == later)
    }

    @Test func itIsGoneOnceItBegins() {
        var watch = RainWatch()
        let spell = RainSpell(start: at(40), end: at(100))
        _ = watch.news(spell, rainingNow: false, at: now)
        #expect(watch.news(spell, rainingNow: false, at: at(41)) == nil)
        // A dry quarter in it doesn't make it new.
        #expect(watch.news(RainSpell(start: at(120), end: at(150)), rainingNow: false, at: at(105)) == nil)
    }

    @Test func askingAgain() {
        #expect(WeatherPace.isDue(at: now, fetched: nil, tried: nil, failures: 0))
        #expect(!WeatherPace.isDue(at: now, fetched: at(-20), tried: at(-20), failures: 0))
        #expect(WeatherPace.isDue(at: now, fetched: at(-20), tried: at(-20), failures: 0, isOpen: true))
        #expect(WeatherPace.isDue(at: now, fetched: at(-30), tried: at(-30), failures: 0))
        #expect(!WeatherPace.isDue(at: now, fetched: nil, tried: at(-3), failures: 3))
        #expect(WeatherPace.isDue(at: now, fetched: nil, tried: at(-4), failures: 3))
        #expect(WeatherPace.wait(after: 1) == 60 && WeatherPace.wait(after: 40) == 1800)
    }

    @Test func hoursAndDaysThatPassedAreLeftOut() {
        let zone = TimeZone(identifier: "UTC")!, midnight = Date(timeIntervalSince1970: 1_800_000_000 - 1_800_000_000.truncatingRemainder(dividingBy: 86400))
        let forecast = Forecast(now: .init(isDay: true), hours: [.init(time: at(-60)), .init(time: at(60))],
                                days: [.init(time: midnight.addingTimeInterval(-86400)), .init(time: midnight)])
        #expect(forecast.hours(after: now, most: 6).map(\.time) == [at(60)])
        #expect(forecast.days(from: now, in: zone, most: 4).map(\.time) == [midnight])
    }

    @Test func anHourShowsWhatFallsFromThenOn() {
        let forecast = Forecast(now: .init(isDay: true), hours: [.init(time: at(60), temperature: 20, code: 0, chance: 5), .init(time: at(120), temperature: 18, code: 63, precipitation: 2, chance: 80)])
        let shown = forecast.hours(after: now, most: 6)
        #expect(shown[0] == .init(time: at(60), temperature: 20, code: 63, precipitation: 2, chance: 80))
        #expect(shown[1] == .init(time: at(120), temperature: 18, code: 63, precipitation: 2, chance: 80))
        #expect(RainSpell.next(in: forecast, at: now)?.start == at(60))
    }

    @Test func words() {
        #expect(WeatherWords.degrees(30.6, fahrenheit: false) == "31°")
        #expect(WeatherWords.degrees(-0.2, fahrenheit: false) == "0°")
        #expect(WeatherWords.degrees(20, fahrenheit: true) == "68°")
        #expect(WeatherWords.degrees(nil, fahrenheit: true) == "–")
        #expect(WeatherWords.updated(3 * 3600 + 5) == "Updated 3 hours ago")
        #expect(WeatherWords.updated(70) == "Updated 1 minute ago")
        #expect(WeatherWords.until(at(40), from: now) == "40 min")
        #expect(WeatherSky.symbol(0, isDay: false) == "moon.stars" && WeatherSky.words(63) == "Rain")
    }
}
