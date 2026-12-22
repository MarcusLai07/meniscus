// What the Weather widget works out from Open-Meteo's answers (docs/widgets/weather.md): the places, the forecast, when rain
// begins, and when to ask again. Pure.

import Foundation

/// A city, as it is chosen and kept.
public struct WeatherPlace: Codable, Equatable, Sendable {
    public var name: String
    /// The state or province, and the country; either may be empty.
    public var region: String, country: String
    public var latitude: Double, longitude: Double
    /// The city's time zone, by its name: "Europe/London".
    public var zone: String

    /// Rounded to about a kilometre: no finer than a forecast is.
    public init(name: String, region: String = "", country: String = "", latitude: Double, longitude: Double, zone: String) {
        (self.name, self.region, self.country, self.zone) = (name, region, country, zone)
        (self.latitude, self.longitude) = (Self.rounded(latitude), Self.rounded(longitude))
    }

    public static func rounded(_ degrees: Double) -> Double { (degrees * 100).rounded() / 100 }

    /// "England, United Kingdom".
    public var area: String { [region, country].filter { !$0.isEmpty && $0 != name }.joined(separator: ", ") }

    /// The geocoding answer's matches. Nil: it isn't an answer. No matches comes without `results`.
    public static func matches(from data: Data, most: Int = 5) -> [WeatherPlace]? {
        guard let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], all["error"] == nil else { return nil }
        let found = (all["results"] as? [Any] ?? []).prefix(50).compactMap { entry -> WeatherPlace? in
            guard let one = entry as? [String: Any], let name = text(one["name"]),
                  let latitude = Forecast.number(one["latitude"], in: -90 ... 90), let longitude = Forecast.number(one["longitude"], in: -180 ... 180),
                  let zone = text(one["timezone"]), TimeZone(identifier: zone) != nil else { return nil }
            return WeatherPlace(name: name, region: text(one["admin1"]) ?? "", country: text(one["country"]) ?? "", latitude: latitude, longitude: longitude, zone: zone)
        }
        return Array(found.prefix(most))
    }

    private static func text(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return String(text.prefix(60))
    }
}

/// The forecast's answer, in Celsius. Whatever is missing, null or odd is nil.
public struct Forecast: Equatable, Sendable {
    public struct Now: Equatable, Sendable {
        public var temperature: Double?, feels: Double?, code: Int?
        public var isDay: Bool

        public init(temperature: Double? = nil, feels: Double? = nil, code: Int? = nil, isDay: Bool) {
            (self.temperature, self.feels, self.code, self.isDay) = (temperature, feels, code, isDay)
        }
    }

    /// An hour or a quarter of one. `precipitation` fell in the time that ends at `time`.
    public struct Step: Equatable, Sendable {
        public var time: Date
        public var temperature: Double?, code: Int?, precipitation: Double?
        /// Of precipitation, 0 to 100.
        public var chance: Int?
        public var isDay: Bool

        public init(time: Date, temperature: Double? = nil, code: Int? = nil, precipitation: Double? = nil, chance: Int? = nil, isDay: Bool = true) {
            (self.time, self.temperature, self.code, self.precipitation, self.chance, self.isDay) = (time, temperature, code, precipitation, chance, isDay)
        }
    }

    public struct Day: Equatable, Sendable {
        /// The city's midnight at its start.
        public var time: Date
        public var code: Int?, low: Double?, high: Double?

        public init(time: Date, code: Int? = nil, low: Double? = nil, high: Double? = nil) { (self.time, self.code, self.low, self.high) = (time, code, low, high) }
    }

    public var now: Now
    public var quarters: [Step], hours: [Step], days: [Day]

    public init(now: Now, quarters: [Step] = [], hours: [Step] = [], days: [Day] = []) {
        (self.now, self.quarters, self.hours, self.days) = (now, quarters, hours, days)
    }

    /// Nil when there is nothing to show in it.
    public init?(data: Data) {
        guard let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let current = all["current"] as? [String: Any] ?? [:]
        now = Now(temperature: Self.degrees(current["temperature_2m"]), feels: Self.degrees(current["apparent_temperature"]),
                  code: Self.code(current["weather_code"]), isDay: Self.number(current["is_day"], in: 0 ... 1) != 0)
        quarters = Self.steps(all["minutely_15"])
        hours = Self.steps(all["hourly"])
        let daily = all["daily"] as? [String: Any] ?? [:]
        days = Self.column(daily, "time").prefix(16).enumerated().compactMap { index, value in
            guard let time = Self.time(value) else { return nil }
            func at(_ key: String) -> Any? { Self.column(daily, key).dropFirst(index).first }
            return Day(time: time, code: Self.code(at("weather_code")), low: Self.degrees(at("temperature_2m_min")), high: Self.degrees(at("temperature_2m_max")))
        }
        guard now.temperature != nil || hours.contains(where: { $0.temperature != nil }) else { return nil }
    }

    private static func steps(_ value: Any?) -> [Step] {
        guard let all = value as? [String: Any] else { return [] }
        let temperature = column(all, "temperature_2m"), code = column(all, "weather_code"), precipitation = column(all, "precipitation")
        let chance = column(all, "precipitation_probability"), day = column(all, "is_day")
        return column(all, "time").prefix(200).enumerated().compactMap { index, value in
            guard let time = time(value) else { return nil }
            func at(_ list: [Any]) -> Any? { list.indices.contains(index) ? list[index] : nil }
            return Step(time: time, temperature: degrees(at(temperature)), code: Self.code(at(code)), precipitation: number(at(precipitation), in: 0 ... 1000),
                        chance: number(at(chance), in: 0 ... 100).map { Int($0.rounded()) }, isDay: number(at(day), in: 0 ... 1) != 0)
        }
    }

    private static func column(_ all: [String: Any], _ key: String) -> [Any] { all[key] as? [Any] ?? [] }
    static func number(_ value: Any?, in range: ClosedRange<Double>) -> Double? {
        guard let number = (value as? NSNumber)?.doubleValue, range.contains(number) else { return nil }
        return number
    }
    private static func degrees(_ value: Any?) -> Double? { number(value, in: -100 ... 70) }
    private static func code(_ value: Any?) -> Int? { number(value, in: 0 ... 99).map(Int.init) }
    /// Seconds since 1970, asked for as `timeformat=unixtime`.
    private static func time(_ value: Any?) -> Date? { number(value, in: 1 ... 1e11).map { Date(timeIntervalSince1970: $0) } }

    /// The hours that are still to come, each with its own temperature and what falls in the hour that begins then, which
    /// Open-Meteo files under the hour after: or the rain would be said to start an hour before the column that shows it.
    public func hours(after date: Date, most: Int) -> [Step] {
        hours.indices.filter { hours[$0].time > date }.prefix(most).map { index in
            var hour = hours[index]
            if hours.indices.contains(index + 1) {
                let next = hours[index + 1]
                (hour.code, hour.precipitation, hour.chance) = (next.code, next.precipitation, next.chance)
            }
            return hour
        }
    }

    /// Today and those after it, in the city.
    public func days(from date: Date, in zone: TimeZone, most: Int) -> [Day] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let today = calendar.startOfDay(for: date)
        return Array(days.filter { $0.time >= today }.prefix(most))
    }
}

/// The WMO code Open-Meteo gives for the weather, as words and a symbol.
public enum WeatherSky {
    public static func words(_ code: Int?) -> String {
        switch code {
        case 0: "Clear"
        case 1: "Mostly clear"
        case 2: "Partly cloudy"
        case 3: "Cloudy"
        case 45, 48: "Fog"
        case 51, 53, 55: "Drizzle"
        case 56, 57: "Freezing drizzle"
        case 61: "Light rain"
        case 63: "Rain"
        case 65: "Heavy rain"
        case 66, 67: "Freezing rain"
        case 71: "Light snow"
        case 73, 77: "Snow"
        case 75: "Heavy snow"
        case 80, 81: "Showers"
        case 82: "Heavy showers"
        case 85, 86: "Snow showers"
        case 95, 96, 97, 99: "Thunderstorm"
        default: ""
        }
    }

    /// SF Symbols' names.
    public static func symbol(_ code: Int?, isDay: Bool) -> String {
        switch code {
        case 0, 1: isDay ? "sun.max" : "moon.stars"
        case 2: isDay ? "cloud.sun" : "cloud.moon"
        case 45, 48: "cloud.fog"
        case 51, 53, 55: "cloud.drizzle"
        case 56, 57, 66, 67: "cloud.sleet"
        case 61, 63: "cloud.rain"
        case 65, 82: "cloud.heavyrain"
        case 71, 73, 75, 77, 85, 86: "cloud.snow"
        case 80, 81: isDay ? "cloud.sun.rain" : "cloud.moon.rain"
        case 95, 96, 97, 99: "cloud.bolt.rain"
        default: "cloud"
        }
    }

    public static func isWet(_ code: Int?) -> Bool { code.map { 51 ... 67 ~= $0 || 71 ... 86 ~= $0 || $0 >= 95 } ?? false }
    public static func isSnow(_ code: Int?) -> Bool { code.map { [71, 73, 75, 77, 85, 86].contains($0) } ?? false }
}

/// One run of rain or snow.
public struct RainSpell: Equatable, Sendable {
    public var start: Date, end: Date
    public var isSnow: Bool

    public init(start: Date, end: Date, isSnow: Bool = false) { (self.start, self.end, self.isSnow) = (start, end, isSnow) }

    public var name: String { isSnow ? "Snow" : "Rain" }

    /// The one that is on now, or the next. From the quarters as far as they go, and the hours after them; a place without
    /// quarters has the hours alone.
    public static func next(in forecast: Forecast, at now: Date) -> RainSpell? {
        var periods: [(start: Date, end: Date, step: Forecast.Step)] = []
        for step in forecast.quarters where step.precipitation != nil || step.code != nil { periods.append((step.time.addingTimeInterval(-900), step.time, step)) }
        let reach = periods.last?.end
        for step in forecast.hours where reach.map({ step.time > $0 }) ?? true {
            periods.append((max(step.time.addingTimeInterval(-3600), reach ?? .distantPast), step.time, step))
        }
        var spell: RainSpell?
        for period in periods where period.end > now {
            let wet = (period.step.precipitation ?? 0) >= 0.1 || WeatherSky.isWet(period.step.code)
            if wet {
                if spell == nil { spell = RainSpell(start: period.start, end: period.end, isSnow: WeatherSky.isSnow(period.step.code)) } else { spell?.end = period.end }
            } else if spell != nil {
                break
            }
        }
        return spell
    }
}

/// Which rain the tile still has to tell of: each once, until it begins or the card was opened.
public struct RainWatch: Equatable, Sendable {
    /// How soon it has to begin, and how close to the last one it counts as the same.
    public static let soon: TimeInterval = 75 * 60, same: TimeInterval = 3600
    private var told: Date?

    public init() {}

    public mutating func news(_ spell: RainSpell?, rainingNow: Bool, at now: Date) -> RainSpell? {
        guard let spell else { return nil }
        // The same one: what was seen reaches as far as it now does.
        if let told, spell.start <= told.addingTimeInterval(Self.same) {
            self.told = max(told, spell.end)
            return nil
        }
        if rainingNow || spell.start <= now {
            told = spell.end
            return nil
        }
        return spell.start.timeIntervalSince(now) <= Self.soon ? spell : nil
    }

    /// The card showed it.
    public mutating func saw(_ spell: RainSpell?, at now: Date) {
        guard let spell, spell.start.timeIntervalSince(now) <= Self.soon else { return }
        told = max(told ?? spell.end, spell.end)
    }
}

/// When to ask for the forecast again.
public enum WeatherPace {
    public static let every: TimeInterval = 30 * 60, onOpen: TimeInterval = 10 * 60

    /// After failures: a minute, then twice as long each time, up to half an hour.
    public static func wait(after failures: Int) -> TimeInterval { min(60 * pow(2, Double(min(max(failures, 1), 10) - 1)), every) }

    /// `fetched`: the last answer. `tried`: the last time of asking.
    public static func isDue(at now: Date, fetched: Date?, tried: Date?, failures: Int, isOpen: Bool = false) -> Bool {
        if failures > 0, let tried { return now.timeIntervalSince(tried) >= (isOpen ? 30 : wait(after: failures)) }
        guard let fetched else { return true }
        // Also when the clock was set back.
        return abs(now.timeIntervalSince(fetched)) >= (isOpen ? onOpen : every)
    }
}

public enum WeatherWords {
    /// "31°", from Celsius.
    public static func degrees(_ celsius: Double?, fahrenheit: Bool) -> String {
        guard let celsius else { return "–" }
        return "\(Int((fahrenheit ? celsius * 9 / 5 + 32 : celsius).rounded()))°"
    }

    /// "Updated 3 hours ago".
    public static func updated(_ age: TimeInterval) -> String {
        if age < 60 { return "Updated just now" }
        let (count, unit) = age >= 86400 ? (Int(age / 86400), "day") : age >= 3600 ? (Int(age / 3600), "hour") : (Int(age / 60), "minute")
        return "Updated \(count) \(unit)\(count == 1 ? "" : "s") ago"
    }

    /// "40 min", to a time that is still to come.
    public static func until(_ start: Date, from now: Date) -> String { "\(max(Int((start.timeIntervalSince(now) / 60).rounded()), 1)) min" }
}
