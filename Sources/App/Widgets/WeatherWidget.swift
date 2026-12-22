// Weather (docs/widgets/weather.md): now, the next hours and four days for a city the person types, from Open-Meteo. The
// reading is the Engine's `WeatherReader`, what is worked out is BarModel's, and the card is in `WeatherViews.swift`.

import AppKit
import BarModel
import Engine
import SwiftUI

final class WeatherWidget: Widget {
    /// What the open tile says.
    struct Coming: Equatable {
        var title: String, line: String, isSnow: Bool
    }

    enum Trouble { case offline, unanswered }

    /// The number on the tile is left out after this long: it says little about now.
    private static let stale: TimeInterval = 6 * 3600

    @Published var place: WeatherPlace?
    @Published var forecast: Forecast?
    @Published var fetched: Date?
    @Published var trouble: Trouble?
    @Published var coming: Coming?
    /// The minute the card was last drawn for.
    @Published var minute = Date()
    /// The city being looked for, in the card or in Settings.
    @Published var query = ""
    @Published var matches: [WeatherPlace]?
    @Published var isSearching = false
    @Published var searchProblem: String?
    /// The card shows the search though there is a city.
    @Published var isChoosing = false
    /// For pictures.
    var fixedNow: Date?
    var now: Date { fixedNow ?? Date() }

    private var watch = RainWatch()
    private var tried: Date?, failures = 0
    private var fetching: Task<Void, Never>?, searching: Task<Void, Never>?, waking: Task<Void, Never>?
    private var timer: Timer?, wake: NSObjectProtocol?
    private var isLoaded = false

    init(_ host: WidgetHost) { super.init(.weather, host: host, symbol: "cloud.sun") }

    override func start() {
        load()
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.update() } }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        wake = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.woke() }
        }
        update()
    }

    override func stop() {
        timer?.invalidate()
        if let wake { NSWorkspace.shared.notificationCenter.removeObserver(wake) }
        [fetching, searching, waking].forEach { $0?.cancel() }
        (timer, wake, fetching, searching, waking) = (nil, nil, nil, nil, nil)
        (coming, isSearching, isChoosing, matches, query, searchProblem) = (nil, false, false, nil, "", nil)
    }

    override func opened() {
        minute = now
        // What the card shows, the tile needn't say again.
        watch.saw(spell, at: now)
        say()
        if place != nil, WeatherPace.isDue(at: now, fetched: fetched, tried: tried, failures: failures, isOpen: true) { fetch() }
    }

    override func closed() {
        (isChoosing, query, matches, searchProblem) = (false, "", nil, nil)
        say()
    }

    // MARK: Kept between runs

    func load() {
        guard !isLoaded else { return }
        isLoaded = true
        guard let data = host.defaults.data(forKey: "weatherPlace"), let place = try? JSONDecoder().decode(WeatherPlace.self, from: data) else { return }
        self.place = place
        if let last = host.defaults.data(forKey: "weatherLast"), let forecast = Forecast(data: last) {
            self.forecast = forecast
            fetched = host.defaults.object(forKey: "weatherFetched") as? Date
        }
    }

    func choose(_ chosen: WeatherPlace) {
        fetching?.cancel()
        fetching = nil
        searching?.cancel()
        (forecast, fetched, trouble, tried, failures, watch) = (nil, nil, nil, nil, 0, RainWatch())
        place = chosen
        (query, matches, isChoosing, isSearching, searchProblem) = ("", nil, false, false, nil)
        host.defaults.set(try? JSONEncoder().encode(chosen), forKey: "weatherPlace")
        ["weatherLast", "weatherFetched"].forEach(host.defaults.removeObject)
        say()
        fetch()
    }

    // MARK: Asking

    private func update() {
        guard isOn else { return }
        if isOpen { minute = now }
        say()
        if place != nil, WeatherPace.isDue(at: now, fetched: fetched, tried: tried, failures: failures) { fetch() }
    }

    /// The network takes a moment to come back.
    private func woke() {
        waking?.cancel()
        waking = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, let self else { return }
            failures = 0
            if place != nil, WeatherPace.isDue(at: now, fetched: fetched, tried: tried, failures: 0, isOpen: true) { fetch() }
            say()
        }
    }

    func fetch() {
        guard isOn, fetching == nil, let place else { return }
        tried = now
        fetching = Task { [weak self] in
            do {
                let data = try await WeatherReader.forecast(latitude: place.latitude, longitude: place.longitude, zone: place.zone)
                if !Task.isCancelled { self?.take(data) }
            } catch {
                if !Task.isCancelled { self?.failed(offline: (error as? WeatherReader.Failure)?.offline == true) }
            }
        }
    }

    private func take(_ data: Data) {
        guard isOn else { return }
        guard let next = Forecast(data: data) else { return failed(offline: false) }
        fetching = nil
        (failures, fetched) = (0, now)
        if trouble != nil { trouble = nil }
        if next != forecast { forecast = next }
        host.defaults.set(data, forKey: "weatherLast")
        host.defaults.set(now, forKey: "weatherFetched")
        if isOpen {
            minute = now
            watch.saw(spell, at: now)
        }
        say()
    }

    private func failed(offline: Bool) {
        guard isOn else { return }
        fetching = nil
        failures += 1
        let next: Trouble = offline ? .offline : .unanswered
        if trouble != next { trouble = next }
        say()
    }

    func search() {
        let name = query.trimmingCharacters(in: .whitespacesAndNewlines)
        searching?.cancel()
        guard name.count >= 2 else { return (matches, searchProblem, isSearching) = (nil, "Type at least two letters.", false) }
        (matches, searchProblem, isSearching) = (nil, nil, true)
        searching = Task { [weak self] in
            do {
                let found = try await WeatherReader.search(name)
                guard !Task.isCancelled, let self else { return }
                (matches, isSearching) = (found, false)
                if found.isEmpty { searchProblem = "No city by that name." }
            } catch {
                guard !Task.isCancelled, let self else { return }
                let offline = (error as? WeatherReader.Failure)?.offline == true
                (searchProblem, isSearching) = (offline ? "There is no internet just now." : "Open-Meteo didn’t answer. Try again.", false)
            }
        }
    }

    // MARK: What it says

    var spell: RainSpell? { forecast.flatMap { RainSpell.next(in: $0, at: now) } }
    var age: TimeInterval? { fetched.map { max(now.timeIntervalSince($0), 0) } }

    var zone: TimeZone { place.flatMap { TimeZone(identifier: $0.zone) } ?? .current }

    /// A time as the city's clocks show it.
    func time(_ date: Date, minutes: Bool = true) -> String {
        var style = Date.FormatStyle(timeZone: zone).hour()
        if minutes { style = style.minute() }
        return date.formatted(style)
    }

    func degrees(_ celsius: Double?) -> String { WeatherWords.degrees(celsius, fahrenheit: Degrees.areFahrenheit) }

    override func faceChanged() { say() }

    /// What the chosen face says of a forecast that is fresh enough.
    private func glance(_ current: Forecast.Now?, _ symbol: String) -> WidgetGlance {
        switch face {
        case "feels": return WidgetGlance(symbol: symbol, text: current?.feels.map(degrees))
        case "range":
            // The last that has begun, by the city's own midnights.
            guard let today = forecast?.days.last(where: { $0.time <= now }), let high = today.high, let low = today.low else { break }
            return WidgetGlance(symbol: symbol, text: "\(degrees(high)) / \(degrees(low))")
        case "rain": return WidgetGlance(symbol: "umbrella", text: forecast?.chance(after: now).map { "\($0)%" })
        default: break
        }
        return WidgetGlance(symbol: symbol, text: current?.temperature.map(degrees))
    }

    func say() {
        let current = forecast?.now, known = age.map { $0 < Self.stale } ?? false
        let symbol = known ? current.map { WeatherSky.symbol($0.code, isDay: $0.isDay) } ?? "cloud.sun" : "cloud.sun"
        let next = known ? glance(current, symbol) : WidgetGlance(symbol: symbol)
        if next != glance { glance = next }
        var coming: Coming?
        // The current weather counts only while it is fresh.
        let raining = (age ?? .infinity) < 20 * 60 && WeatherSky.isWet(current?.code)
        if let age, age < 3 * 3600, let spell = watch.news(spell, rainingNow: raining, at: now), !isOpen {
            coming = Coming(title: "\(spell.name) at \(time(spell.start))", line: WeatherWords.until(spell.start, from: now), isSnow: spell.isSnow)
        }
        if coming != self.coming { self.coming = coming }
        let width = coming.map { TileLine<EmptyView>.width($0.title, $0.line, mark: 18, Theme(.named("meniscus"), style: .liquid)) }
        if width != live { live = width }
    }

    // MARK: Drawing

    override var cardTakesKeys: Bool { true }
    override var opensUp: String? { "Open up when rain is about to start" }
    override var note: String {
        "Weather data by Open-Meteo.com, places from GeoNames. It is sent the city you look for, or its coordinates to about a kilometre. Your Mac’s location is never asked for."
    }

    override func tile(_ look: TileLook) -> AnyView {
        // Two figures have no room beside each other.
        if face == "range", let both = glance.text?.components(separatedBy: " / "), both.count == 2 { return AnyView(TileWords(large: both[0], small: both[1], look: look)) }
        return AnyView(VStack(spacing: look.size(2)) {
            Image(systemName: glance.symbol).font(.system(size: look.size(glance.text == nil ? 20 : 15), weight: .semibold))
            if let text = glance.text { Text(text).font(look.font(15, .bold)).lineLimit(1).minimumScaleFactor(0.6) }
        }
        .padding(.horizontal, look.size(2)).accessibilityHidden(true))
    }

    override func liveTile(_ look: TileLook) -> AnyView {
        guard let coming else { return tile(look) }
        return AnyView(TileLine(title: coming.title, line: coming.line, look: look) {
            Image(systemName: coming.isSnow ? "cloud.snow" : "cloud.rain").font(.system(size: look.size(17), weight: .semibold)).frame(width: look.size(18))
        })
    }

    override func card(_ theme: Theme) -> AnyView { AnyView(WeatherCard(widget: self, theme: theme)) }

    override func settings(_ theme: Theme) -> AnyView? { AnyView(WeatherSettings(widget: self, theme: theme)) }

    // MARK: Made up, and tried

    override class func samples(_ host: WidgetHost) -> [(name: String, widget: Widget)] {
        let now = PanelPictures.now, hour = now.addingTimeInterval(-9 * 60 - 26)
        let city = WeatherPlace(name: "Sampleton", region: "North Shire", country: "Nowhere", latitude: 0, longitude: 0, zone: TimeZone.current.identifier)
        func forecast(night: Bool = false, soon: Bool = false) -> Forecast {
            let temperatures: [Double] = [31, 32, 32, 30, 27, 26, 25]
            // Each is what fell in the hour before it.
            let codes = soon ? [3, 61, 61, 3, 3, 61, 63] : night ? [0, 0, 0, 1, 2, 61, 63] : [0, 0, 0, 3, 3, 61, 63]
            let chances = soon ? [30, 80, 70, 20, 20, 60, 80] : [0, 0, 5, 10, 20, 70, 80]
            let hours = temperatures.indices.map { index in
                Forecast.Step(time: hour.addingTimeInterval(Double(index + 1) * 3600), temperature: temperatures[index] - (night ? 9 : 0), code: codes[index],
                              precipitation: codes[index] >= 61 ? 1.2 : 0, chance: chances[index], isDay: !night)
            }
            let quarters = (1 ... 12).map { Forecast.Step(time: now.addingTimeInterval(-9 * 60 - 26 + Double($0) * 900), code: soon && $0 >= 4 ? 61 : 1, precipitation: soon && $0 >= 4 ? 0.6 : 0) }
            let midnight = Calendar.current.startOfDay(for: now)
            let days: [(Int, Double, Double)] = [(61, 25, 32), (3, 24, 31), (0, 24, 33), (1, 25, 33)]
            return Forecast(now: .init(temperature: night ? 22 : 31, feels: night ? 23 : 35, code: night ? 0 : 1, isDay: !night), quarters: soon ? quarters : [], hours: hours,
                            days: days.indices.map { .init(time: midnight.addingTimeInterval(Double($0) * 86400), code: days[$0].0, low: days[$0].1, high: days[$0].2) })
        }
        func sample(_ place: WeatherPlace?, _ data: Forecast?, ago: TimeInterval = 60, set: (WeatherWidget) -> Void = { _ in }) -> Widget {
            let widget = WeatherWidget(host)
            (widget.isLoaded, widget.fixedNow, widget.minute) = (true, now, now)
            (widget.place, widget.forecast, widget.fetched) = (place, data, data == nil ? nil : now.addingTimeInterval(-ago))
            set(widget)
            widget.say()
            return widget
        }
        let matches = [city, WeatherPlace(name: "Sampleton Bay", region: "South Coast", country: "Elsewhere", latitude: 1, longitude: 1, zone: "UTC"),
                       WeatherPlace(name: "Sample", region: "The Long Name of a Far Province", country: "United Lands of Nowhere", latitude: 2, longitude: 2, zone: "UTC")]
        return [("day", sample(city, forecast())), ("night", sample(city, forecast(night: true))),
                ("no city", sample(nil, nil)),
                ("choosing", sample(city, forecast()) { ($0.isChoosing, $0.query, $0.matches) = (true, "Sample", matches) }),
                ("offline", sample(city, forecast(), ago: 3 * 3600 + 60) { $0.trouble = .offline }),
                ("loading", sample(city, nil)), ("no answer", sample(city, nil) { $0.trouble = .unanswered }),
                ("rain soon", sample(city, forecast(soon: true)))]
    }

    override class func check(_ host: WidgetHost) async -> [String] {
        let began = Date()
        func passed() -> String { "\(Int(Date().timeIntervalSince(began) * 1000)) ms" }
        do {
            // A large city anyone knows: nothing of the person's.
            let found = try await WeatherReader.search("London")
            guard let city = found.first else { return ["no matches, \(passed())"] }
            let data = try await WeatherReader.forecast(latitude: city.latitude, longitude: city.longitude, zone: city.zone)
            guard let forecast = Forecast(data: data) else { return ["\(found.count) matches, but the forecast couldn’t be read, \(passed())"] }
            let quarters = forecast.quarters.filter { $0.precipitation != nil }.count
            return ["\(found.count) matches; forecast: now \(forecast.now.temperature == nil ? "no" : "yes"), \(forecast.hours.count) hours, \(forecast.days.count) days, \(quarters) quarters, \(passed())"]
        } catch {
            return ["\((error as? WeatherReader.Failure)?.offline == true ? "no internet" : "Open-Meteo didn’t answer"), \(passed())"]
        }
    }
}
