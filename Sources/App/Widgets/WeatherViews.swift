// The Weather widget's card and its lines in Settings (docs/widgets/weather.md).

import AppKit
import BarModel
import SwiftUI

struct WeatherCard: View {
    @ObservedObject var widget: WeatherWidget
    var theme: Theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.pool.gap) {
            if widget.place == nil || widget.isChoosing {
                chooser
            } else if let forecast = widget.forecast {
                title
                now(forecast)
                hours(forecast)
                days(forecast)
                footer
            } else {
                title
                waiting
                footer
            }
        }
    }

    private var title: some View {
        CardTitle(text: "Weather", isName: true, theme: theme) {
            Button { widget.isChoosing = true } label: {
                HStack(spacing: 3) {
                    Text(widget.place?.name ?? "")
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Another city").accessibilityLabel("City: \(widget.place?.name ?? ""). Choose another")
        }
    }

    private var chooser: some View {
        VStack(alignment: .leading, spacing: theme.pool.gap) {
            if widget.place == nil {
                CardTitle("Weather", theme: theme)
            } else {
                HStack(spacing: 8) {
                    CardIcon(symbol: "chevron.left", name: "Back", size: 24, theme: theme) { (widget.isChoosing, widget.query, widget.matches, widget.searchProblem) = (false, "", nil, nil) }
                    CardTitle("City", theme: theme)
                }
            }
            CardField(prompt: "Which city?", text: $widget.query, symbol: "magnifyingglass", theme: theme) { widget.search() }
            WeatherMatches(widget: widget, theme: theme)
            if widget.matches == nil, widget.searchProblem == nil, !widget.isSearching {
                Text("Type a city and press Return. Your Mac’s location is never asked for.").font(theme.font(12.5, .medium))
                    .foregroundStyle(Color(theme.secondaryText)).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
            }
            attribution
        }
    }

    private var waiting: some View {
        VStack(alignment: .leading, spacing: theme.pool.gap) {
            switch widget.trouble {
            case nil: CardNote(symbol: "cloud.sun", text: "Looking at the sky…", theme: theme)
            case .offline: CardNote(symbol: "wifi.slash", text: "There is no internet just now.", theme: theme)
            case .unanswered: CardNote(symbol: "exclamationmark.triangle", text: "Open-Meteo didn’t answer.", theme: theme)
            }
            if widget.trouble != nil { CardButton(title: "Try Again", wide: true, theme: theme) { widget.fetch() } }
        }
    }

    // MARK: Now

    private func now(_ forecast: Forecast) -> some View {
        let current = forecast.now, today = forecast.days(from: widget.minute, in: widget.zone, most: 1).first
        let coming = forecast.hours(after: widget.minute, most: 6)
        let spell = widget.spell.flatMap { $0.start.timeIntervalSince(widget.minute) < 12 * 3600 ? $0 : nil }
        let rain = spell.map { spell in
            if spell.start > widget.minute { return "\(spell.name) at \(widget.time(spell.start))" }
            // Where it goes on to the end of what is known, when it stops isn't.
            return spell.end.timeIntervalSince(widget.minute) < 12 * 3600 ? "\(spell.name) until \(widget.time(spell.end))" : "\(spell.name) for hours"
        }
        return VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                let values = [current.temperature].compactMap { $0 } + coming.compactMap(\.temperature)
                if theme.cut != nil {
                    CutGraph(values: Cut.hills(values), theme: theme).frame(height: 48)
                    Figure(text: widget.degrees(current.temperature), size: 38, weight: .heavy, theme: theme).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(.leading, theme.beside(14)).padding(.top, theme.cut?.meter == .dots ? 12 : 4)
                } else {
                    SkyCurve(values: values).fill(theme.filling)
                    Text(widget.degrees(current.temperature)).font(theme.font(38, .heavy, digits: true)).foregroundStyle(Color(theme.onFilling))
                        .padding(.leading, 14).padding(.bottom, 4)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 104, maxHeight: 104, alignment: .bottomLeading)
            .overlay(alignment: .topTrailing) {
                if let rain { Text(rain).font(theme.font(12.5, .bold, digits: true)).lineLimit(1).padding(.horizontal, theme.beside(14)).padding(.top, 10) }
            }
            .background(theme.tray).clipShape(RoundedRectangle(cornerRadius: theme.pool.radius, style: .continuous))
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text([WeatherSky.words(current.code), current.feels.map { "feels like \(widget.degrees($0))" } ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
                Spacer(minLength: 0)
                if let today { Text("High \(widget.degrees(today.high))  Low \(widget.degrees(today.low))").fixedSize() }
            }
            .font(theme.font(12.5, .semibold, digits: true)).foregroundStyle(Color(theme.secondaryText)).lineLimit(theme.cut == nil ? 1 : 2).minimumScaleFactor(0.8)
            .padding(.horizontal, theme.beside(4))
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: The next hours

    @ViewBuilder private func hours(_ forecast: Forecast) -> some View {
        let coming = forecast.hours(after: widget.minute, most: 6)
        if !coming.isEmpty {
            CardPool(theme: theme) {
                HStack(spacing: 0) {
                    ForEach(coming, id: \.time) { hour in
                        VStack(spacing: 5) {
                            Text(widget.time(hour.time, minutes: false)).font(theme.font(11.5, .semibold, digits: true)).foregroundStyle(Color(theme.secondaryText)).fixedSize()
                            Image(systemName: WeatherSky.symbol(hour.code, isDay: hour.isDay)).font(.system(size: 15, weight: .semibold)).frame(height: 18)
                                .accessibilityLabel(WeatherSky.words(hour.code))
                            Text(widget.degrees(hour.temperature)).font(theme.font(13.5, .bold, digits: true))
                            Text(hour.chance.map { "\($0)%" } ?? "–").font(theme.font(10.5, (hour.chance ?? 0) >= 40 ? .bold : .medium, digits: true))
                                .foregroundStyle(Color((hour.chance ?? 0) >= 40 ? theme.text : theme.secondaryText))
                                .accessibilityLabel(hour.chance.map { "Chance of rain \($0) per cent" } ?? "")
                        }
                        .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    // MARK: The days

    @ViewBuilder private func days(_ forecast: Forecast) -> some View {
        let days = forecast.days(from: widget.minute, in: widget.zone, most: 4)
        let least = days.compactMap(\.low).min() ?? 0, most = days.compactMap(\.high).max() ?? 1
        if !days.isEmpty {
            CardPool(theme: theme, spacing: 9) {
                ForEach(days, id: \.time) { day in
                    HStack(spacing: 8) {
                        Text(name(of: day.time)).font(theme.font(13, .bold)).lineLimit(1).minimumScaleFactor(0.7).frame(width: 46, alignment: .leading)
                        Image(systemName: WeatherSky.symbol(day.code, isDay: true)).font(.system(size: 13, weight: .semibold)).frame(width: 20)
                            .accessibilityLabel(WeatherSky.words(day.code))
                        Text(widget.degrees(day.low)).font(theme.font(13, .semibold, digits: true)).foregroundStyle(Color(theme.secondaryText)).frame(width: 34, alignment: .trailing)
                        bar(day, least: least, span: max(most - least, 1))
                        Text(widget.degrees(day.high)).font(theme.font(13, .bold, digits: true)).frame(width: 34, alignment: .trailing)
                    }
                    .frame(height: 18)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func name(of day: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = widget.zone
        if calendar.isDate(day, inSameDayAs: widget.minute) { return "Today" }
        return day.formatted(Date.FormatStyle(timeZone: widget.zone).weekday(.abbreviated))
    }

    /// From the day's low to its high, on the scale of all four.
    private func bar(_ day: Forecast.Day, least: Double, span: Double) -> some View {
        GeometryReader { proxy in
            theme.tablet.fill(Color(theme.text).opacity(0.18)).overlay(alignment: .leading) {
                if let low = day.low, let high = day.high {
                    let from = proxy.size.width * (low - least) / span, long = max(proxy.size.width * (high - low) / span, 6)
                    theme.filling.mask(alignment: .leading) { theme.tablet.frame(width: long).offset(x: min(from, proxy.size.width - long)) }
                }
            }
        }
        .frame(height: 6).accessibilityHidden(true)
    }

    // MARK: Under it all

    private var footer: some View {
        VStack(alignment: .leading, spacing: 3) {
            if widget.forecast != nil, let age = widget.age, age >= 45 * 60 || widget.trouble != nil {
                Text(WeatherWords.updated(age) + (widget.trouble == .offline ? ". No internet just now." : widget.trouble == .unanswered ? ". Open-Meteo isn’t answering." : ""))
                    .font(theme.font(11.5, .semibold, digits: true)).foregroundStyle(Color(theme.secondaryText)).fixedSize(horizontal: false, vertical: true)
            }
            attribution
        }
        .padding(.horizontal, 4)
    }

    /// As Open-Meteo's licence asks: its name and the licence, with links.
    private var attribution: some View {
        HStack(spacing: 4) {
            link("Weather data by Open-Meteo.com", "https://open-meteo.com/")
            Text("·")
            link("CC BY 4.0", "https://creativecommons.org/licenses/by/4.0/")
        }
        .font(theme.font(10.5, .medium)).foregroundStyle(Color(theme.secondaryText))
    }

    private func link(_ words: String, _ address: String) -> some View {
        Button {
            widget.host.closeCard()
            if let url = URL(string: address) { NSWorkspace.shared.open(url) }
        } label: { Text(words).underline() }
        .buttonStyle(.plain).accessibilityAddTraits(.isLink)
    }
}

/// The temperature over the next hours as a soft line, filled down to the foot. It stays between about half and two thirds
/// of the height, so that the figure on it and the words over it both read.
private struct SkyCurve: Shape {
    var values: [Double]

    func path(in rect: CGRect) -> Path {
        let low = values.min() ?? 0, span = max((values.max() ?? 0) - low, 4)
        let heights = values.count < 2 ? [0.5, 0.5] : values.map { 0.47 + 0.21 * ($0 - low) / span }
        let points = heights.indices.map { CGPoint(x: rect.minX + rect.width * CGFloat($0) / CGFloat(heights.count - 1), y: rect.maxY - rect.height * heights[$0]) }
        var path = Path()
        path.move(to: points[0])
        for (one, next) in zip(points, points.dropFirst()) {
            let half = (next.x - one.x) / 2
            path.addCurve(to: next, control1: CGPoint(x: one.x + half, y: one.y), control2: CGPoint(x: next.x - half, y: next.y))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// What the search found, to choose from. In the card and in Settings.
private struct WeatherMatches: View {
    @ObservedObject var widget: WeatherWidget
    var theme: Theme

    var body: some View {
        if widget.isSearching { CardNote(symbol: "magnifyingglass", text: "Looking…", theme: theme) }
        if let problem = widget.searchProblem { CardNote(symbol: "exclamationmark.circle", text: problem, theme: theme) }
        if let matches = widget.matches, !matches.isEmpty {
            CardPool(theme: theme, spacing: 10) {
                ForEach(Array(matches.enumerated()), id: \.offset) { _, place in
                    Button { widget.choose(place) } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(place.name).font(theme.font(13.5, .bold))
                            if !place.area.isEmpty { Text(place.area).font(theme.font(11.5, .medium)).foregroundStyle(Color(theme.secondaryText)) }
                        }
                        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct WeatherSettings: View {
    @ObservedObject var widget: WeatherWidget
    var theme: Theme

    var body: some View {
        SettingsGroup(theme: theme) {
            SettingsLine(label: "City", theme: theme) {
                Text(widget.place.map { [$0.name, $0.country].filter { !$0.isEmpty }.joined(separator: ", ") } ?? "None yet")
                    .font(theme.font(13.5, .medium)).foregroundStyle(Color(theme.secondaryText)).lineLimit(1)
            }
            // Or macOS's form sets what is typed against the right.
            CardField(prompt: widget.place == nil ? "Type a city and press Return" : "Another city, then Return", text: $widget.query, symbol: "magnifyingglass", theme: theme) { widget.search() }
                .labelsHidden().multilineTextAlignment(.leading)
            WeatherMatches(widget: widget, theme: theme)
        }
        .onAppear { widget.load() }
    }
}
