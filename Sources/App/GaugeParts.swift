// The parts that measure something (docs/THEMES.md): the charge, what the Mac uses, and single readings. Today all of them
// are in the battery's panel.

import BarModel
import Engine
import SwiftUI

/// How full the battery is, how it got there, and where the power goes: one part, because a theme may draw it as one thing.
struct ChargeGauge: View {
    var latest: BatterySample?
    var history: [BatterySample]
    /// How far back the history goes.
    var span: TimeInterval
    var power: PowerReading?
    /// In words, and the time left to full or empty.
    var status: String
    var remaining: String?
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .cut: CutCharge(latest: latest, history: history, span: span, status: status, remaining: remaining, stops: stops, theme: theme)
        case .liquid:
            VStack(spacing: 14) {
                VStack(spacing: 5) {
                    ChargeTank(latest: latest, history: history, span: span, words: [status, remaining].compactMap { $0 }, theme: theme)
                    Hours(span: span, size: 12, theme: theme).padding(.horizontal, 8)
                }
                PowerVessels(stops: stops, theme: theme)
            }
        case .standard:
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(latest.map { "\($0.percent)%" } ?? "–").font(theme.font(28, .semibold, rounded: true, digits: true))
                    Text(status).font(theme.font(12, .medium))
                    Spacer()
                    Text(remaining ?? "").font(theme.font(11)).foregroundStyle(Color(theme.secondaryText))
                }
                HistoryCurve(points: history.map { ($0.time, Double($0.percent)) }, top: 100, span: span, color: theme.glow[0], scale: LevelScale(good: LevelScale.charge.good * 100, bad: LevelScale.charge.bad * 100), theme: theme)
                    .frame(height: 46)
                Hours(span: span, theme: theme).padding(.top, -8)
                PowerFlow(stops: stops, theme: theme)
            }
        }
    }

    private var stops: PowerStops { PowerStops(power: power, percent: latest?.percent ?? 0, peak: history.map(\.watts).max() ?? 0) }
}

/// Where the power comes from and where it goes: the plug, the Mac and the battery.
struct PowerStops {
    struct Stop {
        var name: String
        var symbol: String
        /// It gives or takes some now.
        var lit: Bool
        var value: String
        var note: String?
        /// How much of what it can, 0 to 1.
        var level: Double
        /// How far that is from good, 0 to 1.
        var strain = 0.0
    }

    var adapter: Stop, mac: Stop, battery: Stop
    /// From the plug to the Mac, and between the Mac and the battery: into it, out of it, or nil for neither.
    var plugged: Bool
    var charges: Bool?

    /// `peak`: the most the Mac used in the last hours, in watts.
    init(power: PowerReading?, percent: Int, peak: Double) {
        let source = power?.source, flow = power?.battery ?? 0, moving = abs(flow) > 0.5
        plugged = power?.adapter != nil
        charges = moving ? flow > 0 : nil
        adapter = Stop(name: "Adapter", symbol: plugged ? "powerplug.fill" : "powerplug", lit: source == .adapter || source == .both,
                       value: plugged ? Units.watts(power?.adapter?.watts ?? 0) : "unplugged", note: power?.adapter?.limit.map { "\($0) W max" },
                       level: power?.adapter.map { adapter in adapter.limit.map { adapter.watts / Double(max($0, 1)) } ?? 1 } ?? 0)
        mac = Stop(name: "Mac", symbol: "laptopcomputer", lit: power != nil, value: power.map { Units.watts($0.system) } ?? "–", note: nil,
                   level: power.map { $0.system / max(peak, $0.system, 1) } ?? 0)
        // An adapter that gives all it can is fine, until the battery has to help.
        adapter.strain = source == .both ? 1 : 0
        mac.strain = power.map { LevelScale.power(peak: max(peak, $0.system)).strain($0.system) } ?? 0
        battery = Stop(name: "Battery", symbol: power?.charging == true ? "battery.100percent.bolt" : "battery.\(min(max((percent + 12) / 25 * 25, 0), 100))percent", lit: moving,
                       value: moving ? Units.watts(abs(flow)) : "resting", note: flow > 0.5 ? "charging" : source == .both ? "helping out" : nil, level: Double(percent) / 100,
                       strain: LevelScale.charge.strain(Double(percent) / 100))
    }
}

/// What the Mac uses, now and over the last hours.
struct UsageGauge: View {
    /// In watts.
    var now: Double?
    var peak: String?
    var history: [BatterySample]
    var span: TimeInterval
    var theme: Theme

    private var scale: LevelScale { .power(peak: history.map(\.watts).max() ?? 0) }

    var body: some View {
        switch theme.kit {
        case .liquid, .cut:
            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("System").font(theme.font(14.5, .bold)).titled(theme)
                    Spacer(minLength: 0)
                    if let peak { Text(peak).font(theme.font(12.5)).foregroundStyle(Color(theme.secondaryText)) }
                    Text(now.map(Units.watts) ?? "–").font(theme.font(14.5, .bold, digits: true))
                }
                .accessibilityElement(children: .combine)
                LiquidPast(points: history.map { ($0.time, $0.watts) }, span: span, columns: 120, scale: scale, theme: theme, strength: 0.75).frame(height: 52)
                    .background(theme.tray).clipShape(theme.block(16))
            }
        case .standard:
            VStack(alignment: .leading, spacing: 11) {
                ReadingRow(reading: Reading(symbol: "cpu", title: "System", value: now.map(Units.watts), note: peak), theme: theme)
                HistoryCurve(points: history.map { ($0.time, $0.watts) }, span: span, color: theme.glow[2], scale: scale, theme: theme)
                    .frame(height: 40)
                Hours(span: span, theme: theme).padding(.top, -8)
            }
        }
    }
}

/// A value with a name, like the battery's temperature.
struct Reading {
    var symbol: String
    var title: String
    /// None while it isn't known.
    var value: String?
    var note: String?
    /// The note where there is less room.
    var brief: String?
    /// Where it is on its scale, 0 to 1.
    var level: Double?
    /// How far that is from good, and whether that is by too little.
    var strain: Double?
    var fallsShort = false
}

struct Readings: View {
    var all: [Reading]
    var theme: Theme

    init(_ all: [Reading], theme: Theme) { (self.all, self.theme) = (all, theme) }

    var body: some View {
        switch theme.kit {
        case .cut where theme.cut?.meter == .cells || theme.cut?.meter == .rule:
            VStack(spacing: 2) { ForEach(all, id: \.title) { CutLine(name: $0.title, value: $0.value ?? "–", note: $0.brief ?? $0.note, colour: theme.level($0.strain), theme: theme) } }
        case .liquid, .cut: HStack(spacing: 8) { ForEach(all, id: \.title) { ReadingCard(reading: $0, theme: theme) } }.fixedSize(horizontal: false, vertical: true)
        case .standard: VStack(spacing: 11) { ForEach(all, id: \.title) { ReadingRow(reading: $0, theme: theme) } }
        }
    }
}

// MARK: What they are made of in the standard kit

private struct ReadingRow: View {
    var reading: Reading
    var theme: Theme

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: reading.symbol).font(.system(size: 11)).foregroundStyle(Color(theme.level(reading.strain) ?? theme.accent)).frame(width: 15)
            Text(reading.title).font(theme.font(12))
            Spacer(minLength: 4)
            if let note = reading.note { Text(note).font(theme.font(10.5)).foregroundStyle(Color(theme.secondaryText)) }
            Text(reading.value ?? "–").font(theme.font(12, .semibold, digits: true))
        }
    }
}

/// What the curve above goes over.
private struct Hours: View {
    var span: TimeInterval
    var size: CGFloat = 9
    var theme: Theme

    var body: some View {
        HStack {
            Text("\(Int(span / 3600)) hours ago")
            Spacer()
            Text("now")
        }
        .font(theme.font(size)).foregroundStyle(Color(theme.secondaryText))
        .accessibilityHidden(true)
    }
}

/// The plug, the Mac and the battery, with a lit line from whichever the power comes from.
private struct PowerFlow: View {
    var stops: PowerStops
    var theme: Theme

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            node(stops.adapter)
            line(lit: stops.plugged, pointing: "chevron.compact.right", theme.level(stops.adapter.strain))
            node(stops.mac)
            line(lit: stops.charges != nil, pointing: stops.charges == true ? "chevron.compact.right" : "chevron.compact.left", theme.level(stops.charges == true ? 0 : stops.battery.strain))
            node(stops.battery)
        }
        .accessibilityElement(children: .combine)
    }

    private func node(_ stop: PowerStops.Stop) -> some View {
        let lit = stop.lit
        return VStack(spacing: 3) {
            Image(systemName: stop.symbol).font(.system(size: 15))
                .foregroundStyle(Color(lit ? theme.text : theme.secondaryText).opacity(lit ? 1 : 0.6))
                .frame(width: 40, height: 34)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                    shape.fill(Color(lit ? theme.level(stop.strain) ?? theme.accent : theme.text).opacity(lit ? 0.22 : 0.06))
                    shape.strokeBorder(lit ? AnyShapeStyle(Neon.sweep(theme)) : AnyShapeStyle(Color(theme.secondaryText).opacity(0.25)), lineWidth: 1)
                }
            Text(stop.value).font(theme.font(11, .semibold, digits: true))
                .foregroundStyle(Color(lit ? theme.text : theme.secondaryText))
            Text(stop.note ?? stop.name).font(theme.font(10)).foregroundStyle(Color(theme.secondaryText))
        }
        .lineLimit(1)
        .frame(width: 68)
        .help(stop.name)
    }

    private func line(lit: Bool, pointing: String, _ level: RGBA?) -> some View {
        let color = level ?? theme.accent, part = Capsule().fill(Color(lit ? color : theme.secondaryText).opacity(lit ? 0.8 : 0.25)).frame(height: 1.5)
        return HStack(spacing: 3) {
            part
            if lit {
                Image(systemName: pointing).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(color))
                part
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 34)
        .padding(.horizontal, -10)
    }
}

/// Values over the last hours as a filled curve. A gap of more than five minutes (sleep, or the app
/// not running) breaks it.
struct HistoryCurve: View {
    var points: [(time: Date, value: Double)]
    /// The top of the scale, with a line there; nil fits it to the values.
    var top: Double?
    var span: TimeInterval
    var color: RGBA
    /// Which of its values are good and which are bad, if they are.
    var scale: LevelScale?
    var theme: Theme
    @Environment(\.moment) private var moment

    var body: some View {
        Canvas { context, size in
            let start = (moment ?? Date()).addingTimeInterval(-span), shown = points.filter { $0.time >= start }
            let top = top ?? max(shown.map(\.value).max() ?? 1, 1), room = size.height - 4
            func place(_ point: (time: Date, value: Double)) -> CGPoint {
                CGPoint(x: point.time.timeIntervalSince(start) / span * size.width, y: size.height - 1 - point.value / top * room)
            }
            for y in [size.height - 0.5, size.height - 1 - room] {
                var rule = Path()
                rule.move(to: CGPoint(x: 0, y: y))
                rule.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(rule, with: .color(Color(theme.secondaryText).opacity(0.3)), style: StrokeStyle(lineWidth: 1, dash: y < size.height / 2 ? [2, 3] : []))
            }
            var run: [CGPoint] = [], last: Date?
            // Each moment in the colour of its own value; more than sixty of them can't be told apart.
            let stops = scale.flatMap { scale in
                theme.levels && shown.count > 1 ? stride(from: 0, to: shown.count, by: max(shown.count / 60, 1)).map { index in
                    Gradient.Stop(color: Color(LevelColour.colour(scale.strain(shown[index].value))), location: min(max(shown[index].time.timeIntervalSince(start) / span, 0), 1))
                } : nil
            }
            func draw() {
                guard let first = run.first, let end = run.last, run.count > 1 else { return }
                var line = Path(), area = Path()
                line.addLines(run)
                area.addLines([CGPoint(x: first.x, y: size.height)] + run + [CGPoint(x: end.x, y: size.height)])
                area.closeSubpath()
                if let stops {
                    let across = GraphicsContext.Shading.linearGradient(Gradient(stops: stops), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
                    context.drawLayer { layer in
                        layer.opacity = 0.3
                        layer.fill(area, with: across)
                    }
                    return context.stroke(line, with: across, lineWidth: 1.5)
                }
                context.fill(area, with: .linearGradient(Gradient(colors: [Color(color).opacity(0.45), Color(color).opacity(0.05)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                context.stroke(line, with: .color(Color(color)), lineWidth: 1.5)
            }
            for point in shown {
                if let last, point.time.timeIntervalSince(last) > 300 { draw(); run = [] }
                run.append(place(point))
                last = point.time
            }
            draw()
        }
        .accessibilityHidden(true)
    }
}

/// Numbers as the panels write them.
enum Units {
    /// Celsius or Fahrenheit, as the person chose under Widgets, or else in System Settings.
    /// `brief`: without saying which, which only some regions' own short form leaves out.
    static func degrees(_ celsius: Double, brief: Bool = false) -> String {
        let value = Measurement(value: celsius, unit: UnitTemperature.celsius), chosen = Degrees.chosen
        // Chosen in Meniscus, it isn't macOS's to turn into another.
        let all = (chosen == .automatic ? value : value.converted(to: chosen == .fahrenheit ? .fahrenheit : .celsius))
            .formatted(.measurement(width: .abbreviated, usage: chosen == .automatic ? .general : .asProvided, numberFormatStyle: .number.precision(.fractionLength(1))))
        return brief ? all.filter { !$0.isLetter && !$0.isWhitespace } : all
    }

    static func watts(_ value: Double) -> String { String(format: "%.1f W", value) }
}
