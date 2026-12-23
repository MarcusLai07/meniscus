// How the six cut styles draw what is in the panels (docs/THEMES.md): the time, the month, the charge and where the power goes.

import BarModel
import SwiftUI

// MARK: The time

/// The style's own clock, in the place of Liquid's face.
struct CutClock: View {
    var theme: Theme
    var date: Date

    private var words: ClockWords { .now }
    private var figures: String { words.figures.string(from: date).trimmingCharacters(in: .whitespaces) }
    private var weekday: String { date.formatted(.dateTime.weekday(.wide)) }
    private var day: String { date.formatted(.dateTime.day().month(.wide)) }

    var body: some View {
        if let cut = theme.cut {
            Group {
                switch cut.meter {
                case .cells:
                    VStack(alignment: .leading, spacing: 8) {
                        CutHeading(text: "Clock", theme: theme) { EmptyView() }.accessibilityHidden(true)
                        HStack(spacing: 14) {
                            time(40)
                            VStack(alignment: .leading, spacing: 0) { Text(weekday); Text(day) }.font(theme.font(13)).textCase(.lowercase).foregroundStyle(Color(theme.secondaryText))
                        }
                    }
                case .scale:
                    VStack(spacing: 12) {
                        CutHeading(text: weekday, theme: theme) { Text(day) }
                        HStack(spacing: 18) {
                            AnalogClock(theme: theme, face: .liquid, date: date).frame(width: 146, height: 146).accessibilityHidden(true)
                            time(40)
                        }
                    }
                case .dots:
                    VStack(alignment: .leading, spacing: 14) {
                        time(words.halves ? 56 : 68, unlit: true)
                        HStack { Text(weekday); Spacer(); Text(day) }.font(theme.font(12, .medium)).named(theme).foregroundStyle(Color(theme.secondaryText))
                    }
                case .field:
                    VStack(alignment: .leading, spacing: -4) {
                        HStack { Text(weekday); Spacer(); Text(day) }.font(theme.font(15, .bold))
                        time(words.halves ? 74 : 90).frame(height: 104)
                    }
                    .foregroundStyle(Color(theme.fields[Theme.field(of: weekday)].ink)).heads(field: Theme.field(of: weekday))
                case .bar:
                    VStack(alignment: .leading, spacing: 2) {
                        CutHeading(text: weekday, theme: theme) { Text(day) }
                        time(words.halves ? 54 : 66)
                    }
                case .rule:
                    VStack(alignment: .leading, spacing: 2) {
                        CutHeading(text: weekday, theme: theme) { Text(day) }
                        time(words.halves ? 72 : 88).frame(height: 84)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func time(_ size: CGFloat, unlit: Bool = false) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 6) {
            Figure(text: figures, size: size, weight: theme.cut?.meter == .scale ? .semibold : .black, unlit: unlit, theme: theme)
            if words.halves { Text(words.half.string(from: date)).font(theme.font(13, .semibold)).foregroundStyle(Color(theme.cut?.meter == .field ? theme.fields[Theme.field(of: weekday)].ink : theme.secondaryText)) }
        }
        .lineLimit(1).fixedSize()
    }
}

/// A day of the month.
struct CutDay: View {
    static let height: CGFloat = 26

    var day: MonthDay
    var theme: Theme

    var body: some View {
        if let cut = theme.cut {
            // Today is filled, or underlined where the style has lines and no grounds.
            let ruled = cut.meter == .scale || cut.meter == .rule, wide: CGFloat = cut.control == nil ? Self.height : 28
            Text("\(day.number)").font(theme.font(cut.meter == .field ? 14 : 13, day.today ? .black : .medium, digits: true))
                .foregroundStyle(Color(day.today && !ruled ? theme.onLiquid : day.today && cut.meter == .scale ? theme.link : day.here ? theme.text : theme.secondaryText))
                .frame(maxWidth: cut.meter == .field ? .infinity : wide).frame(height: Self.height)
                .background { if day.today { if ruled { Color(theme.liquid[0]).frame(width: 20, height: 3).frame(maxHeight: .infinity, alignment: .bottom) } else { Ground(theme: theme, shape: theme.tablet, fill: theme.liquid[0], shadow: true) } } }
                .overlay { if day.chosen { theme.tablet.inset(by: day.today && !ruled ? -3 : 0).strokeBorder(Color(theme.mark), lineWidth: 1.5) } }
                .overlay(alignment: .bottom) {
                    if !day.today { HStack(spacing: 2) { ForEach(Array(day.marks.enumerated()), id: \.offset) { _, color in Rectangle().fill(Color(color)).frame(width: 4, height: 2) } } }
                }
                .opacity(day.here ? 1 : 0.6)
                .frame(maxWidth: .infinity).contentShape(Rectangle())
        }
    }
}

// MARK: The battery

/// The charge, how it got there, and where the power goes.
struct CutCharge: View {
    var latest: BatterySample?
    var history: [BatterySample]
    var span: TimeInterval
    var status: String
    var remaining: String?
    var stops: PowerStops
    var theme: Theme
    @Environment(\.moment) private var moment

    var body: some View {
        if let cut = theme.cut {
            let level = Double(latest?.percent ?? 0) / 100, colour = theme.level(LevelScale.charge.strain(level))
            let past = Past(history.map { ($0.time, Double($0.percent)) }, until: moment ?? Date(), span: span, top: 100, columns: 48, latest: latest.map { Double($0.percent) })
            let graph = CutGraph(past: past, top: 1, scale: .charge, theme: theme), meter = CutMeter(level: level, theme: theme, colour: colour), edge = theme.panel.padding.leading
            VStack(alignment: .leading, spacing: cut.meter == .field ? 8 : 14) {
                CutHeading(text: "Battery", theme: theme) { Text(remaining ?? "") }
                switch cut.meter {
                case .cells:
                    HStack(spacing: 12) { figure(40); VStack(alignment: .leading, spacing: 4) { words; meter.frame(height: 18) } }
                case .scale:
                    HStack(alignment: .lastTextBaseline) { figure(52); Spacer(); words }
                    VStack(spacing: 3) { meter.frame(height: 26); marks(["0", "25", "50", "75", "100"]) }
                case .dots:
                    HStack(alignment: .bottom, spacing: 16) { figure(66, unlit: true); words }
                    DotTank(level: level, colour: colour ?? theme.liquid[0], theme: theme)
                case .field:
                    TwoField(theme: theme, level: level, colour: colour ?? theme.liquid[0]) {
                        VStack(alignment: .leading, spacing: -6) { Text(status).font(theme.font(15, .bold)); Text(latest.map { "\($0.percent)%" } ?? "–").font(theme.font(84, .black, digits: true)).frame(height: 96) }
                            .padding(.horizontal, edge).padding(.top, 8).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, -edge).padding(.top, -8)
                case .bar:
                    HStack(alignment: .lastTextBaseline) { figure(58); Spacer(); words }.padding(.top, -10)
                    meter.frame(height: 24)
                case .rule:
                    HStack(alignment: .lastTextBaseline, spacing: 12) { figure(76).frame(height: 66); VStack(alignment: .leading) { Text("per cent,"); Text(status.prefix(1).lowercased() + status.dropFirst()) }.font(theme.font(15)) }
                    meter.frame(height: 8)
                }
                VStack(spacing: 5) {
                    graph.frame(height: cut.meter == .rule ? 62 : 56)
                    HStack { Text("\(Int(span / 3600)) hours ago"); Spacer(); Text("now") }.font(theme.font(11.5)).named(theme).foregroundStyle(Color(theme.secondaryText)).accessibilityHidden(true)
                }
                CutPower(stops: stops, theme: theme)
            }
        }
    }

    private func figure(_ size: CGFloat, unlit: Bool = false) -> some View {
        Figure(text: latest.map { theme.cut?.meter == .rule ? "\($0.percent)" : "\($0.percent)%" } ?? "–", size: size, weight: theme.cut?.meter == .scale ? .semibold : .black, unlit: unlit, theme: theme).fixedSize()
    }

    private var words: some View { Text(status).font(theme.font(13, .semibold)).named(theme).foregroundStyle(Color(theme.secondaryText)).lineLimit(1).minimumScaleFactor(0.8) }

    private func marks(_ all: [String]) -> some View {
        HStack(spacing: 0) { ForEach(all, id: \.self) { one in Text(one); if one != all.last { Spacer(minLength: 0) } } }.font(theme.font(11, digits: true)).foregroundStyle(Color(theme.secondaryText)).accessibilityHidden(true)
    }
}

/// A hundred dots, one for each percent, in five rows from the left.
private struct DotTank: View {
    var level: Double
    var colour: RGBA
    var theme: Theme

    var body: some View {
        Canvas { context, size in
            let step = size.width / 20, across = step * 0.62, lit = Int((level * 100).rounded())
            for dot in 0 ..< 100 {
                let place = CGRect(x: CGFloat(dot / 5) * step + (step - across) / 2, y: CGFloat(4 - dot % 5) * step + (step - across) / 2, width: across, height: across)
                context.fill(Path(ellipseIn: place), with: .color(dot < lit ? Color(colour) : Color(theme.text).opacity(0.16)))
            }
        }
        .aspectRatio(4, contentMode: .fit).accessibilityHidden(true)
    }
}

/// A field that fills with colour, and words on it that change theirs where the colour ends.
struct TwoField<Content: View>: View {
    var theme: Theme
    var level: Double
    var colour: RGBA
    var upright = false
    @ViewBuilder var content: Content

    var body: some View {
        content.foregroundStyle(Color(theme.text)).background(Color(theme.soft))
            .overlay { content.foregroundStyle(Color(RGBA.ink(on: [colour]))).background(Color(colour)).mask(Along(level: level, upright: upright)).accessibilityHidden(true) }
    }
}

/// Where the power comes from and where it goes, in a line.
struct CutPower: View {
    var stops: PowerStops
    var theme: Theme

    var body: some View {
        HStack(spacing: 4) {
            stop(stops.adapter)
            arrow(stops.plugged ? true : nil, theme.level(stops.adapter.strain))
            stop(stops.mac)
            arrow(stops.charges, theme.level(stops.charges == true ? 0 : stops.battery.strain))
            stop(stops.battery)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func stop(_ stop: PowerStops.Stop) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                if stop.note != nil { Image(systemName: stop.symbol).font(.system(size: 10)) }
                Text(stop.note ?? stop.name).font(theme.font(11.5, .medium)).named(theme)
            }
            .foregroundStyle(Color(theme.secondaryText)).accessibilityElement().accessibilityLabel([stop.name, stop.note].compactMap { $0 }.joined(separator: ", "))
            Text(stop.value).font(theme.font(15, .bold, digits: true)).foregroundStyle(Color(stop.lit ? theme.text : theme.secondaryText))
        }
        .lineLimit(1).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true).layoutPriority(1).help(stop.name)
    }

    /// `along`: to the right, to the left, or nothing.
    private func arrow(_ along: Bool?, _ color: RGBA?) -> some View {
        Group {
            if theme.cut?.meter == .cells { Text(along == nil ? "··" : along == true ? "->" : "<-").font(theme.font(13, .bold)) } else {
                Image(systemName: along == nil ? "minus" : along == true ? "arrow.right" : "arrow.left").font(.system(size: 12, weight: theme.cut?.meter == .rule ? .regular : .bold))
            }
        }
        .foregroundStyle(Color(along == nil ? theme.hair : color ?? theme.liquid[0])).frame(maxWidth: .infinity).accessibilityHidden(true)
    }
}

/// A name, and its value at the end of the line: dots lead there, or a thin line is over it.
struct CutLine: View {
    var name: String
    var value: String
    var note: String?
    var colour: RGBA?
    var theme: Theme

    var body: some View {
        let dotted = theme.cut?.meter == .cells
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(name).font(theme.font(13)).textCase(dotted ? .lowercase : nil).foregroundStyle(Color(dotted ? theme.secondaryText : theme.text)).layoutPriority(1)
            if dotted {
                Leader().stroke(Color(theme.hair), style: StrokeStyle(lineWidth: 1, dash: [1, 2])).frame(height: 1)
            } else {
                Spacer(minLength: 0)
            }
            if let note { Text(note).font(theme.font(12, digits: true)).named(theme).foregroundStyle(Color(theme.secondaryText)).layoutPriority(1) }
            Text(value).font(theme.font(13, .bold, digits: true)).foregroundStyle(Color(dotted ? colour.map(theme.legible) ?? theme.text : theme.text)).layoutPriority(1)
        }
        .lineLimit(1).minimumScaleFactor(0.8).padding(.vertical, dotted ? 0 : 6).background(alignment: .top) { if !dotted { Color(theme.hair).frame(height: 1) } }
        .accessibilityElement(children: .combine)
    }

    private struct Leader: Shape {
        func path(in rect: CGRect) -> Path { Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) } }
    }
}

// MARK: On the bar

/// The charge as the style shows it, in the room Liquid's has.
struct CutBattery: View {
    var sample: BatterySample?
    var theme: Theme

    var body: some View {
        if let cut = theme.cut {
            let percent = sample?.percent ?? 0, level = Double(percent) / 100
            let colour = sample?.charging == true ? RGBA(0x30D158) : theme.level(sample.map { LevelScale.charge.strain(Double($0.percent) / 100) }) ?? (sample != nil && percent <= 20 ? RGBA(0xFF453A) : theme.liquid[0])
            let words = sample == nil ? "" : "\(percent)", meter = CutMeter(level: level, theme: theme, colour: colour)
            HStack(spacing: 2) {
                switch cut.meter {
                case .cells: HStack(spacing: 4) { meter.frame(width: 19, height: 9); Text(words).font(theme.font(12, .bold, digits: true)) }
                case .scale: VStack(spacing: 1) { Text(words).font(theme.font(11.5, .bold, digits: true)).frame(height: 10); meter.frame(width: 28, height: 6) }
                case .dots: HStack(spacing: 4) { DotRing(level: level, colour: colour, count: 12, theme: theme).frame(width: 16, height: 16); Figure(text: words, size: 13, theme: theme) }
                case .field, .bar:
                    let shape = Tablet(radius: cut.meter == .bar ? 6 : 0), number = Text(words).font(theme.font(cut.meter == .bar ? 10.5 : 14, .black, digits: true)).frame(width: 30, height: cut.meter == .bar ? 15 : 20)
                    TwoField(theme: theme, level: level, colour: colour) { number }.clipShape(shape).overlay { if cut.line > 0 { shape.strokeBorder(Color(theme.outline), lineWidth: 1.5) } }
                case .rule: VStack(spacing: 0) { Text(words).font(theme.font(13, .semibold, digits: true)).frame(height: 13); meter.frame(width: 24, height: 5) }
                }
                if let sample, sample.pluggedIn {
                    Image(systemName: sample.charging ? "bolt.fill" : "powerplug.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(Color(colour)).frame(width: 8)
                }
            }
            .lineLimit(1).fixedSize()
        }
    }
}

/// How much there is of something, as dots round what is inside.
struct DotRing: View {
    var level: Double
    var colour: RGBA
    var count: Int
    var theme: Theme

    var body: some View {
        Canvas { context, size in
            let across = min(size.width, size.height), dot = across * .pi / CGFloat(count) * 0.62, radius = (across - dot) / 2, lit = level > 0 ? max(Int((level * Double(count)).rounded()), 1) : 0
            for index in 0 ..< count {
                let turn = Double(index) / Double(count) * 2 * .pi, middle = CGPoint(x: size.width / 2 + sin(turn) * radius, y: size.height / 2 - cos(turn) * radius)
                context.fill(Path(ellipseIn: CGRect(x: middle.x - dot / 2, y: middle.y - dot / 2, width: dot, height: dot)), with: .color(index < lit ? Color(colour) : Color(theme.text).opacity(0.22)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Half a dial with a needle.
struct HalfDial: View {
    var level: Double
    var colour: RGBA
    var theme: Theme

    var body: some View {
        Canvas { context, size in
            let radius = min(size.width / 2, size.height * 0.68), middle = CGPoint(x: size.width / 2, y: radius)
            func point(_ part: Double, _ length: CGFloat) -> CGPoint {
                let turn: Double = (-120 + part * 240) / 180 * .pi
                let across = CGFloat(sin(turn)), up = CGFloat(cos(turn))
                return CGPoint(x: middle.x + across * length, y: middle.y - up * length)
            }
            for mark in 0 ... 10 {
                let part = Double(mark) / 10
                context.stroke(Path { $0.move(to: point(part, radius)); $0.addLine(to: point(part, radius * (mark % 5 == 0 ? 0.72 : 0.8))) }, with: .color(part <= level ? Color(colour) : Color(theme.hair)), lineWidth: max(radius / 16, 1.2))
            }
            context.stroke(Path { $0.move(to: middle); $0.addLine(to: point(min(max(level, 0), 1), radius * 0.68)) }, with: .color(Color(theme.accent)), style: StrokeStyle(lineWidth: max(radius / 11, 1.6), lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}

// MARK: Several readings

/// One reading as the style's own gauge: half a dial, a ring of dots or a field that fills from its foot.
struct CutGauge: View {
    var figure: WidgetFigure
    var theme: Theme

    var body: some View {
        let level = figure.level ?? 0, colour = theme.level(figure.strain) ?? theme.liquid[0]
        switch theme.cut?.meter {
        case .scale:
            VStack(spacing: 1) {
                HalfDial(level: level, colour: colour, theme: theme).frame(height: 62)
                Text(figure.value).font(theme.font(19, .semibold, digits: true))
                name
            }
        case .dots:
            VStack(spacing: 7) {
                ZStack {
                    DotRing(level: level, colour: colour, count: 28, theme: theme)
                    Figure(text: figure.value.replacingOccurrences(of: "%", with: ""), size: 24, theme: theme)
                }
                .frame(height: 74)
                name
            }
        default:
            TwoField(theme: theme, level: level, colour: colour, upright: true) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(figure.name).font(theme.font(13.5, .bold))
                    Spacer(minLength: 0)
                    Text(figure.value.replacingOccurrences(of: "%", with: "")).font(theme.font(42, .black, digits: true)).frame(height: 48)
                }
                .padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading).frame(height: 118)
            }
        }
    }

    private var name: some View { Text(figure.name).font(theme.font(11.5, .semibold)).named(theme).foregroundStyle(Color(theme.secondaryText)) }
}

/// Some of them side by side; fields touch, and run to the panel's edges.
struct CutGauges: View {
    var figures: [WidgetFigure]
    var theme: Theme

    var body: some View {
        let fields = theme.cut?.meter == .field
        HStack(spacing: fields ? 1 : 10) { ForEach(figures) { CutGauge(figure: $0, theme: theme).frame(maxWidth: .infinity).accessibilityElement(children: .ignore).accessibilityLabel("\($0.name) \($0.value)") } }
            .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, fields ? -theme.room.leading : 0).background { if fields { Color(theme.panelFill).padding(.horizontal, -theme.room.leading) } }.padding(.top, fields ? -theme.pool.gap - 4 : 0)
    }
}

/// A name, how far it goes, and how much that is, in a line.
struct CutRow: View {
    var figure: WidgetFigure
    var theme: Theme

    var body: some View {
        HStack(spacing: 10) {
            Text(figure.name).font(theme.font(13, .medium)).titled(theme).foregroundStyle(Color(theme.secondaryText)).frame(width: 72, alignment: .leading)
            CutMeter(level: figure.level ?? 0, theme: theme, colour: theme.level(figure.strain)).frame(height: 11)
            Text(figure.value).font(theme.font(13, .bold, digits: true)).frame(width: 48, alignment: .trailing)
        }
        .lineLimit(1).minimumScaleFactor(0.7).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Four levels in a tile, as the style measures; the first by itself where the style has large figures instead.
struct CutLevels: View {
    var levels: [Double?]
    var colours: [RGBA?]
    var look: TileLook

    var body: some View {
        let theme = look.theme, all = levels.indices.map { (id: $0, level: levels[$0] ?? 0, colour: colours[$0] ?? theme.liquid[0]) }
        switch theme.cut?.meter {
        case .scale, .dots:
            let round = theme.cut?.meter == .dots, side = look.size(round ? 15 : 19)
            VStack(spacing: look.size(round ? 3 : 1)) {
                ForEach([0, 2], id: \.self) { row in
                    HStack(spacing: look.size(round ? 3 : 2)) {
                        ForEach(all.dropFirst(row).prefix(2), id: \.id) { one in
                            if round { DotRing(level: one.level, colour: one.colour, count: 10, theme: theme).frame(width: side, height: side) }
                            else { HalfDial(level: one.level, colour: one.colour, theme: theme).frame(width: side, height: side * 0.84) }
                        }
                    }
                }
            }
        case .field:
            HStack(spacing: 1) { ForEach(all, id: \.id) { CutMeter(level: $0.level, theme: theme, colour: $0.colour, upright: true) } }
        case .rule:
            VStack(spacing: look.size(-3)) {
                Text((levels.first ?? nil).map { "\(Int(($0 * 100).rounded()))" } ?? "–").font(look.font(25, .light))
                Text("CPU").font(look.font(10, .medium)).italic().foregroundStyle(Color(theme.secondaryText))
            }
        default:
            VStack(spacing: look.size(3)) { ForEach(all, id: \.id) { CutMeter(level: $0.level, theme: theme, colour: $0.colour).frame(width: look.size(34), height: look.size(6)) } }
        }
    }
}

/// Where a window over the bar begins on it, and how long the bar is.
struct BarPlace: Equatable {
    var x: CGFloat
    var width: CGFloat

    /// Nil where the style has no ruler.
    init?(_ rect: CGRect, on bar: CGRect, _ theme: Theme) {
        guard theme.cut?.meter == .scale, theme.barFill != nil else { return nil }
        (x, width) = (rect.minX - bar.minX, bar.width)
    }
}

/// The hours of the day along the bar's foot, with a mark at now. Pieces on the bar end above it. A cover that looks like bar has its own part of it.
struct BarRuler: View {
    var place: BarPlace?
    var theme: Theme
    @Environment(\.moment) private var moment

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = moment ?? context.date, gone = Cut.gone(now)
            let _ = Draws.count("ruler")
            Canvas { context, size in
                for quarter in 1 ..< 96 {
                    let high: CGFloat = quarter % 24 == 0 ? 4 : quarter % 4 == 0 ? 3 : 1.5
                    context.fill(Path(CGRect(x: (size.width * CGFloat(quarter) / 96).rounded(), y: size.height - high, width: 1, height: high)), with: .color(Color(theme.hair)))
                }
                context.fill(Path(CGRect(x: size.width * gone - 1, y: 0, width: 3, height: size.height)), with: .color(Color(theme.accent)))
            }
        }
        .frame(width: place?.width, height: Cut.ruler).offset(x: -(place?.x ?? 0)).allowsHitTesting(false).accessibilityHidden(true)
    }
}
