// How Liquid draws what is in the panels (docs/THEMES.md). The parts in `PanelParts.swift` and `GaugeParts.swift` choose these.

import BarModel
import SwiftUI

extension Theme {
    /// Glass that holds liquid, and what lies on a panel.
    var vessel: Color { Color(text).opacity(Self.vesselTint) }
    var tray: Color { cut?.hasCards == false ? .clear : Color(text).opacity(Self.trayTint) }
    var rim: Color { Color(text).opacity(0.2) }
}

/// Words that are light above the liquid and dark in it, so that they read at every level.
struct TwoTone<Surface: Shape, Content: View>: View {
    var theme: Theme
    var surface: Surface
    /// Where how it stood is a guess. It is fainter there, but not as far down as the words, which have to read.
    var guess: PastShape?
    /// Nil for the theme's own liquid.
    var fill: LinearGradient?
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            content.foregroundStyle(Color(theme.text))
            ZStack {
                fill ?? theme.pour
                if let guess { guess.fill(LinearGradient(colors: [Color(theme.panelFill).opacity(0.6), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.52))) }
                content.foregroundStyle(Color(fill == nil ? theme.onLiquid : LevelColour.ink)).accessibilityHidden(true)
            }
            .mask(surface)
        }
    }
}

/// Liquid that lies along a tube, as far as `level`.
struct LiquidTube: View {
    var level: Double
    var theme: Theme
    /// Nil for the liquid itself.
    var wash: [RGBA]?
    var fill: LinearGradient?

    /// The one colour a cut style shows, if it isn't its own.
    var colour: RGBA?

    var body: some View {
        if theme.cut != nil { CutMeter(level: level, theme: theme, colour: colour) } else { tube }
    }

    private var tube: some View {
        ZStack {
            Capsule().fill(theme.vessel)
            (fill ?? LinearGradient(colors: (wash ?? theme.liquid).map { Color($0) }, startPoint: .leading, endPoint: .trailing)).mask(Lying(level: level))
        }
        .clipShape(Capsule())
    }

    struct Lying: Shape {
        var level: Double
        var animatableData: Double { get { level } set { level = newValue } }

        func path(in rect: CGRect) -> Path {
            guard level > 0 else { return Path() }
            let x = rect.minX + rect.width * min(level, 1), climb: CGFloat = level < 1 ? 3 : 0
            return Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.minY))
                path.addLine(to: CGPoint(x: x + climb, y: rect.minY))
                path.addCurve(to: CGPoint(x: x + climb, y: rect.maxY), control1: CGPoint(x: x - climb / 2, y: rect.minY + rect.height / 4), control2: CGPoint(x: x - climb / 2, y: rect.maxY - rect.height / 4))
                path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}

struct LiquidButton: View {
    var title: String
    var symbol: String?
    var height: CGFloat
    /// Filled with liquid, or only soft.
    var full = true
    var wide = false
    var theme: Theme
    var action: () -> Void

    var body: some View {
        if theme.cut != nil {
            Button(action: action) { CutButtonFace(title: title, symbol: symbol, height: height, full: full, wide: wide, theme: theme) }.buttonStyle(.plain).accessibilityLabel(title)
        } else { drawn }
    }

    private var drawn: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.system(size: height * 0.4, weight: .semibold)) }
                Text(title).font(theme.font(height * 0.2 + (full ? 7.5 : 6.5), full ? .bold : .semibold))
            }
            .foregroundStyle(Color(full ? theme.onLiquid : theme.text))
            .lineLimit(1)
            .padding(.horizontal, height * 0.36)
            .frame(maxWidth: wide ? .infinity : nil).frame(height: height)
            .background { if full { Capsule().fill(theme.pour) } else { Capsule().fill(Color(theme.text).opacity(0.08)) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: The month

/// The week that has today is a tube, full up to it.
struct LiquidWeek: View {
    static let height: CGFloat = 32

    var days: [MonthDay]
    var theme: Theme

    var body: some View {
        if let today = days.firstIndex(where: \.today) {
            GeometryReader { proxy in
                let column = proxy.size.width / CGFloat(days.count), middle = (CGFloat(today) + 0.5) * column
                LiquidTube(level: middle / proxy.size.width, theme: theme, wash: theme.wash(theme.liquid, under: Theme.vesselTint, most: 0.34)).padding(.vertical, 1)
                Circle().fill(LinearGradient(colors: theme.liquid.prefix(2).map { Color($0) }, startPoint: .leading, endPoint: .trailing))
                    .shadow(color: Color(theme.glow[1]).opacity(0.8), radius: 6)
                    .frame(width: Self.height + 2, height: Self.height + 2).position(x: middle, y: proxy.size.height / 2)
            }
        }
    }

    static func cell(_ day: MonthDay, _ theme: Theme) -> some View {
        Text("\(day.number)").font(theme.font(13.5, day.today ? .heavy : .semibold, digits: true))
            .foregroundStyle(Color(day.today ? theme.onLiquid : day.here ? theme.text : theme.secondaryText))
            .frame(maxWidth: .infinity).frame(height: height)
            .overlay(alignment: .bottom) {
                HStack(spacing: 3) { ForEach(Array(day.marks.enumerated()), id: \.offset) { _, color in Circle().fill(Color(color)).frame(width: 4, height: 4) } }
                    .padding(.bottom, 2).opacity(day.today ? 0 : 1)
            }
            .overlay { if day.chosen { Circle().strokeBorder(theme.pour, lineWidth: 2).frame(width: height + (day.today ? 8 : 0), height: height + (day.today ? 8 : 0)) } }
            .opacity(day.here ? 1 : 0.6)
            .contentShape(Rectangle())
    }
}

// MARK: The list of events

/// An event's row fills with its calendar's colour as it goes by.
struct LiquidRow: View {
    static let height: CGFloat = 48

    var color: RGBA
    var gone: Double
    var theme: Theme

    var body: some View {
        CardGround(theme: theme, radius: 18)
            .overlay {
                let wash = Color(theme.wash([color], under: Theme.trayTint, most: 0.3)[0])
                if theme.cut == nil { wash.mask(Filled(part: gone)) } else { wash.mask(Along(level: gone)) }
            }
            .clipShape(theme.block(18))
    }

    /// With a round front.
    private struct Filled: Shape {
        var part: Double
        var animatableData: Double { get { part } set { part = newValue } }

        func path(in rect: CGRect) -> Path {
            guard part > 0 else { return Path() }
            let end = rect.minX + rect.width * min(part, 1), bend: CGFloat = part < 1 ? min(12, end - rect.minX) : 0
            return Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.minY))
                path.addLine(to: CGPoint(x: end - bend, y: rect.minY))
                path.addCurve(to: CGPoint(x: end - bend, y: rect.maxY), control1: CGPoint(x: end + bend / 3, y: rect.minY + rect.height * 0.2), control2: CGPoint(x: end + bend / 3, y: rect.maxY - rect.height * 0.2))
                path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}

/// The surface of the liquid, seen from the side: it climbs at both ends.
struct LiquidSurface: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX + 1, y: rect.minY + 1))
            path.addCurve(to: CGPoint(x: rect.midX, y: rect.maxY - 1), control1: CGPoint(x: rect.minX + 10, y: rect.maxY - 1), control2: CGPoint(x: rect.minX + 26, y: rect.maxY - 1))
            path.addCurve(to: CGPoint(x: rect.maxX - 1, y: rect.minY + 1), control1: CGPoint(x: rect.maxX - 26, y: rect.maxY - 1), control2: CGPoint(x: rect.maxX - 10, y: rect.maxY - 1))
        }
    }
}

// MARK: The battery

/// Where the liquid stood over the last hours. What nobody measured is faint.
struct PastShape: Shape {
    var past: Past
    /// Only what was measured, or only what wasn't.
    var known: Bool?
    /// Only its surface.
    var surface = false

    func path(in rect: CGRect) -> Path {
        func place(_ point: CGPoint) -> CGPoint { CGPoint(x: rect.minX + point.x * rect.width, y: rect.maxY - point.y * (rect.height - 4)) }
        func between(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        return Path { path in
            for stretch in past.stretches where known == nil || stretch.known == known {
                let points = stretch.points.map(place)
                guard let first = points.first, let last = points.last, points.count > 1 else { continue }
                path.move(to: surface ? first : CGPoint(x: first.x, y: rect.maxY))
                path.addLine(to: first)
                for (one, next) in zip(points.dropFirst(), points.dropFirst(2)) { path.addQuadCurve(to: between(one, next), control: one) }
                path.addLine(to: last)
                guard !surface else { continue }
                path.addLine(to: CGPoint(x: last.x, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}

struct LiquidPast: View {
    var points: [(time: Date, value: Double)]
    /// The top of the scale; nil fits it to the values.
    var top: Double?
    var span: TimeInterval
    var columns: Int
    /// Which of its values are good and which are bad, if they are.
    var scale: LevelScale?
    var theme: Theme
    var strength = 1.0
    @Environment(\.moment) private var moment

    var body: some View {
        let now = moment ?? Date(), most = top ?? max(points.filter { $0.time >= now.addingTimeInterval(-span) }.map(\.value).max() ?? 1, 1) * 1.1
        let past = Past(points, until: now, span: span, top: most, columns: columns)
        let fill = theme.pour(past, scale, top: most) ?? theme.pour
        if theme.cut != nil { CutGraph(past: past, top: most, scale: scale, theme: theme) } else { ZStack {
            fill.opacity(strength * 0.3).mask(PastShape(past: past, known: false))
            fill.opacity(strength).mask(PastShape(past: past, known: true))
        }
        .accessibilityHidden(true) }
    }
}

/// The battery as a tank: how full it is, and how it got there.
struct ChargeTank: View {
    var latest: BatterySample?
    var history: [BatterySample]
    var span: TimeInterval
    /// How it is doing, in a line or two.
    var words: [String]
    var theme: Theme
    @Environment(\.moment) private var moment

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        let past = Past(history.map { ($0.time, Double($0.percent)) }, until: moment ?? Date(), span: span, top: 100, columns: 48, latest: latest.map { Double($0.percent) })
        ZStack {
            theme.vessel
            TwoTone(theme: theme, surface: PastShape(past: past), guess: PastShape(past: past, known: false), fill: theme.pour(past, .charge, top: 1)) {
                HStack(alignment: .bottom, spacing: 8) {
                    Text(latest.map { "\($0.percent)%" } ?? "–").font(theme.font(56, .heavy, digits: true)).tracking(-2).minimumScaleFactor(0.7).frame(height: 68).padding(.vertical, -7)
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 0) { ForEach(words, id: \.self) { Text($0) } }.font(theme.font(14, .bold, digits: true)).fixedSize().padding(.bottom, 5)
                }
                .lineLimit(1)
                .padding(.horizontal, 18).padding(.bottom, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            PastShape(past: past, known: false, surface: true).stroke(Color(theme.text).opacity(0.6), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 5]))
            shape.strokeBorder(theme.rim, lineWidth: 1)
        }
        .frame(height: 148).clipShape(shape)
        .accessibilityElement(children: .combine)
    }
}

/// Three vessels with pipes between them. The drops in a pipe point where the power goes.
struct PowerVessels: View {
    var stops: PowerStops
    var theme: Theme

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            vessel(stops.adapter)
            pipe(stops.plugged ? true : nil, theme.level(stops.adapter.strain) ?? theme.glow[0])
            vessel(stops.mac)
            // What goes into the battery is good; what comes out is as good as what is left.
            pipe(stops.charges, theme.level(stops.charges == true ? 0 : stops.battery.strain) ?? theme.glow[1])
            vessel(stops.battery)
        }
        .accessibilityElement(children: .combine)
    }

    private func vessel(_ stop: PowerStops.Stop) -> some View {
        VStack(spacing: 1) {
            ZStack {
                Circle().fill(theme.vessel)
                TwoTone(theme: theme, surface: Level(level: stop.level, climb: 2.5), fill: theme.pour(stop.strain, fallsShort: stop.name == "Battery")) {
                    Image(systemName: stop.symbol).symbolRenderingMode(.monochrome).font(.system(size: 22, weight: .semibold)).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Circle().strokeBorder(theme.rim, lineWidth: 1)
            }
            .clipShape(Circle()).frame(width: 62, height: 62).padding(.bottom, 5)
            .accessibilityHidden(true)
            Text(stop.value).font(theme.font(14.5, .bold, digits: true)).foregroundStyle(Color(stop.lit ? theme.text : theme.secondaryText))
            Text(stop.note ?? stop.name).font(theme.font(12)).foregroundStyle(Color(theme.secondaryText))
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .frame(width: 78)
        .help(stop.name)
    }

    /// `along`: to the right, to the left, or nothing.
    private func pipe(_ along: Bool?, _ color: RGBA) -> some View {
        HStack(spacing: 5) {
            if let along { ForEach(0 ..< 4, id: \.self) { _ in Drop().fill(Color(color)).frame(width: 6, height: 8).rotationEffect(.degrees(along ? -90 : 90)) } }
        }
        .frame(maxWidth: .infinity).frame(height: 10)
        .background(theme.vessel)
        .padding(.horizontal, -8).padding(.top, 26)
    }
}

struct ReadingCard: View {
    var reading: Reading
    var theme: Theme

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(reading.title).font(theme.font(12, .semibold)).foregroundStyle(Color(theme.secondaryText)).named(theme)
            // Wide letters need a line each.
            let isWide = theme.cut?.face == .expanded, row = isWide ? AnyLayout(VStackLayout(alignment: .leading, spacing: 1)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 4))
            row {
                Text(reading.value ?? "–").font(theme.font(16, .bold, digits: true)).fixedSize()
                if !isWide { Spacer(minLength: 0) }
                if let note = reading.brief ?? reading.note { Text(note).font(theme.font(11.5, digits: true)).foregroundStyle(Color(theme.secondaryText)) }
            }
            LiquidTube(level: reading.level ?? 0, theme: theme, fill: theme.pour(reading.strain, fallsShort: reading.fallsShort), colour: theme.level(reading.strain)).frame(height: 7).padding(.top, 5).accessibilityHidden(true)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(.horizontal, theme.beside(12)).padding(.top, 10).padding(.bottom, theme.beside(12))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .background(CardGround(theme: theme, radius: 18))
        .accessibilityElement(children: .combine)
    }
}
