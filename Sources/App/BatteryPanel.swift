// The battery's panel under the pill (docs/ENGINE.md 4.3): the charge and its last hours, where the
// power comes from now, what the Mac uses, and the battery's temperature, health and cycles.

import BarModel
import Engine
import SwiftUI

struct BatteryView: View {
    static let width: CGFloat = 300
    static let span: TimeInterval = 6 * 3600

    var theme: Theme
    var latest: BatterySample?
    var history: [BatterySample]
    /// For pictures: shown instead of what the Mac says.
    var sample: (power: PowerReading, health: Int)?
    var openSettings: () -> Void

    @State private var live: PowerReading?
    @State private var macHealth: Int?

    private var power: PowerReading? { sample?.power ?? live }
    private var health: Int? { sample?.health ?? macHealth }

    var body: some View {
        PanelChrome(theme: theme) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(latest.map { "\($0.percent)%" } ?? "–").font(.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit())
                    Text(status).font(.system(size: 12, weight: .medium))
                    Spacer()
                    Text(remaining ?? "").font(.system(size: 11)).foregroundStyle(Color(theme.secondaryText))
                }
                HistoryCurve(points: history.map { ($0.time, Double($0.percent)) }, top: 100, span: Self.span, color: theme.glow[0], theme: theme)
                    .frame(height: 46)
                hours
                PowerFlow(power: power, percent: latest?.percent ?? 0, theme: theme)
                row("cpu", "System", power.map { watts($0.system) } ?? "–", note: peak)
                HistoryCurve(points: history.map { ($0.time, $0.watts) }, span: Self.span, color: theme.glow[2], theme: theme)
                    .frame(height: 40)
                hours
                row("thermometer.medium", "Battery temperature", power?.temperature.map { degrees($0) } ?? "–", note: hottest)
                row("heart.fill", "Battery health", health.map { "\($0)%" } ?? "–", note: power?.cycles.map { "\($0) cycles" })
                PanelButton(title: "Battery Settings…", theme: theme, action: openSettings).padding(.top, 3)
            }
        }
        .task {
            guard sample == nil else { return }
            BatteryRecorder.health { macHealth = $0 }
            // Only while the panel is open.
            while !Task.isCancelled {
                live = BatteryRecorder.power()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func row(_ icon: String, _ title: String, _ value: String, note: String?) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(Color(theme.accent)).frame(width: 15)
            Text(title).font(.system(size: 12))
            Spacer(minLength: 4)
            if let note { Text(note).font(.system(size: 10.5)).foregroundStyle(Color(theme.secondaryText)) }
            Text(value).font(.system(size: 12, weight: .semibold).monospacedDigit())
        }
    }

    /// What the curves above go over, close under them.
    private var hours: some View {
        HStack {
            Text("\(Int(Self.span / 3600)) hours ago")
            Spacer()
            Text("now")
        }
        .font(.system(size: 9)).foregroundStyle(Color(theme.secondaryText)).padding(.top, -8)
        .accessibilityHidden(true)
    }

    private var full: Bool { latest.map { $0.pluggedIn && !$0.charging && $0.percent >= 100 } ?? false }

    /// macOS goes on saying so for a while when the adapter is too weak for the Mac and the battery helps out.
    private var charging: Bool { latest?.charging == true && power.map { $0.battery > -0.5 } ?? true }

    private var status: String {
        guard let latest else { return "No reading yet" }
        if charging { return "Charging" }
        return full ? "Fully charged" : latest.pluggedIn ? "Plugged in" : "On battery"
    }

    private var remaining: String? {
        guard let latest, !full else { return nil }
        guard let minutes = latest.minutesLeft else { return latest.pluggedIn && !charging ? "not charging" : nil }
        let time = String(format: "%d:%02d", minutes / 60, minutes % 60)
        if charging { return "\(time) to full" }
        return latest.pluggedIn ? "not charging" : "\(time) left"
    }

    /// The history has one value a minute, so what is shown beside the peak can be above all of them.
    private func peak(_ earlier: [Double], _ now: Double?) -> Double? {
        earlier.count > 1 ? (earlier + [now].compactMap { $0 }).max() : nil
    }

    private var peak: String? { peak(history.map(\.watts), power?.system).map { "peak \(watts($0))" } }
    private var hottest: String? { peak(history.compactMap(\.temperature), power?.temperature).map { "peak \(degrees($0))" } }
}

/// Celsius or Fahrenheit, as the person chose in System Settings.
private func degrees(_ celsius: Double) -> String {
    Measurement(value: celsius, unit: UnitTemperature.celsius)
        .formatted(.measurement(width: .abbreviated, usage: .general, numberFormatStyle: .number.precision(.fractionLength(1))))
}

private func watts(_ value: Double) -> String { String(format: "%.1f W", value) }

/// The plug, the Mac and the battery, with a lit line from whichever the power comes from.
private struct PowerFlow: View {
    var power: PowerReading?
    var percent: Int
    var theme: Theme

    var body: some View {
        let source = power?.source, plugged = power?.adapter != nil
        // Into the battery, out of it, or neither.
        let flow = power?.battery ?? 0
        HStack(alignment: .top, spacing: 0) {
            node(plugged ? "powerplug.fill" : "powerplug", lit: source == .adapter || source == .both, "Adapter",
                 plugged ? watts(power?.adapter?.watts ?? 0) : "unplugged",
                 power?.adapter?.limit.map { "\($0) W max" })
            line(lit: plugged, pointing: "chevron.compact.right")
            node("laptopcomputer", lit: power != nil, "Mac", power.map { watts($0.system) } ?? "–", nil)
            line(lit: abs(flow) > 0.5, pointing: flow > 0 ? "chevron.compact.right" : "chevron.compact.left")
            node(battery, lit: abs(flow) > 0.5, "Battery", abs(flow) > 0.5 ? watts(abs(flow)) : "resting",
                 flow > 0.5 ? "charging" : source == .both ? "helping out" : nil)
        }
        .accessibilityElement(children: .combine)
    }

    private var battery: String {
        if power?.charging == true { return "battery.100percent.bolt" }
        return "battery.\(min(max((percent + 12) / 25 * 25, 0), 100))percent"
    }

    private func node(_ icon: String, lit: Bool, _ name: String, _ value: String, _ note: String?) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 15))
                .foregroundStyle(Color(lit ? theme.text : theme.secondaryText).opacity(lit ? 1 : 0.6))
                .frame(width: 40, height: 34)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                    shape.fill(Color(lit ? theme.accent : theme.text).opacity(lit ? 0.22 : 0.06))
                    shape.strokeBorder(lit ? AnyShapeStyle(Neon.sweep(theme)) : AnyShapeStyle(Color(theme.secondaryText).opacity(0.25)), lineWidth: 1)
                }
            Text(value).font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color(lit ? theme.text : theme.secondaryText))
            Text(note ?? name).font(.system(size: 10)).foregroundStyle(Color(theme.secondaryText))
        }
        .lineLimit(1)
        .frame(width: 68)
        .help(name)
    }

    private func line(lit: Bool, pointing: String) -> some View {
        let part = Capsule().fill(Color(lit ? theme.accent : theme.secondaryText).opacity(lit ? 0.8 : 0.25)).frame(height: 1.5)
        return HStack(spacing: 3) {
            part
            if lit {
                Image(systemName: pointing).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(theme.accent))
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
    var theme: Theme

    var body: some View {
        Canvas { context, size in
            let start = Date().addingTimeInterval(-span), shown = points.filter { $0.time >= start }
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
            func draw() {
                guard let first = run.first, let end = run.last, run.count > 1 else { return }
                var line = Path(), area = Path()
                line.addLines(run)
                area.addLines([CGPoint(x: first.x, y: size.height)] + run + [CGPoint(x: end.x, y: size.height)])
                area.closeSubpath()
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
