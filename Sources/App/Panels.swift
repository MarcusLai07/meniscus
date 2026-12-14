// The panels that open under the pill (SPEC §2b): a month calendar from the time, and the
// consumption curve from the battery.

import AppKit
import BarModel
import SwiftUI

/// One panel at a time, under the pill that opened it. A click anywhere else closes it.
final class DropPanel {
    let tile = Tile(level: 26, clickThrough: false)
    private(set) var kind: PanelKind?
    private(set) var owner: UInt32?
    var onClose: () -> Void = {}
    private var monitor: Any?

    func show(_ kind: PanelKind, owner: UInt32, frame: CGRect, content: AnyView) {
        self.kind = kind
        self.owner = owner
        tile.contentView = HostingView(rootView: content)
        tile.move(to: frame, animated: false)
        if !tile.isVisible {
            tile.alphaValue = 0
            tile.show()
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            tile.animator().alphaValue = 1
        }
        if monitor == nil {
            // Global monitors only see clicks that go to other apps, never ours.
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.close()
            }
        }
    }

    func replace(_ content: AnyView) {
        (tile.contentView as? HostingView<AnyView>)?.rootView = content
    }

    func close() {
        guard kind != nil else { return }
        kind = nil
        owner = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.14
            tile.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.kind == nil else { return }
            self.tile.hide()
        })
        onClose()
    }
}

struct PanelChrome<Content: View>: View {
    var theme: Theme
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .foregroundStyle(Color(theme.text))
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(theme.panelFill)))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color(theme.pillStroke ?? RGBA(0xFFFFFF, alpha: 0.1)), lineWidth: 1)
            )
    }
}

struct PanelButton: View {
    var title: String
    var theme: Theme
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color(theme.text).opacity(0.08)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: Calendar

struct CalendarView: View {
    static let size = CGSize(width: 252, height: 282)

    var theme: Theme
    var openCalendar: () -> Void
    @State private var month = Date()

    private var calendar: Calendar { .current }

    var body: some View {
        PanelChrome(theme: theme) {
            VStack(spacing: 10) {
                HStack {
                    Text(month.formatted(.dateTime.month(.wide).year()))
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    step("chevron.left", by: -1)
                    Button { month = Date() } label: {
                        Circle().fill(Color(theme.accent)).frame(width: 7, height: 7).frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    step("chevron.right", by: 1)
                }
                grid
                Spacer(minLength: 0)
                PanelButton(title: "Open Calendar", theme: theme, action: openCalendar)
            }
        }
    }

    private func step(_ symbol: String, by months: Int) -> some View {
        Button {
            month = calendar.date(byAdding: .month, value: months, to: month) ?? month
        } label: {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var grid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        let weekdays = Array(symbols[first...] + symbols[..<first])
        return LazyVGrid(columns: columns, spacing: 4) {
            ForEach(Array(weekdays.enumerated()), id: \.offset) { _, symbol in
                Text(symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color(theme.secondaryText))
            }
            ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                if let day {
                    let today = calendar.isDateInToday(day)
                    Text("\(calendar.component(.day, from: day))")
                        .font(.system(size: 12, weight: today ? .bold : .regular).monospacedDigit())
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Color(theme.accent).opacity(today ? 1 : 0)))
                        .foregroundStyle(today ? Color(theme.panelFill) : Color(theme.text))
                } else {
                    Color.clear.frame(width: 26, height: 26)
                }
            }
        }
    }

    /// The month's days, with blanks before the first so it falls under its weekday.
    private var days: [Date?] {
        guard let interval = calendar.dateInterval(of: .month, for: month),
              let range = calendar.range(of: .day, in: .month, for: month)
        else { return [] }
        let lead = (calendar.component(.weekday, from: interval.start) - calendar.firstWeekday + 7) % 7
        let dates = range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: interval.start) }
        return Array(repeating: nil, count: lead) + dates
    }
}

// MARK: Battery

struct BatteryView: View {
    static let size = CGSize(width: 300, height: 232)
    static let span: TimeInterval = 6 * 3600

    var theme: Theme
    var latest: BatterySample?
    var history: [BatterySample]
    var openSettings: () -> Void

    var body: some View {
        PanelChrome(theme: theme) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(latest.map { "\($0.percent)%" } ?? "–").font(.system(size: 26, weight: .semibold).monospacedDigit())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(status).font(.system(size: 12, weight: .medium))
                        if let remaining { Text(remaining).font(.system(size: 11)).foregroundStyle(Color(theme.secondaryText)) }
                    }
                    Spacer()
                    Text(latest.map { String(format: "%.1f W", $0.watts) } ?? "")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(Color(theme.accent))
                }
                ConsumptionCurve(samples: history, span: Self.span, theme: theme)
                    .frame(height: 86)
                HStack {
                    Text("6 h ago")
                    Spacer()
                    Text(peak)
                    Spacer()
                    Text("now")
                }
                .font(.system(size: 10))
                .foregroundStyle(Color(theme.secondaryText))
                Spacer(minLength: 0)
                PanelButton(title: "Battery Settings…", theme: theme, action: openSettings)
            }
        }
    }

    private var status: String {
        guard let latest else { return "No reading yet" }
        if latest.charging { return "Charging" }
        return latest.pluggedIn ? "On power" : "On battery"
    }

    private var remaining: String? {
        guard let latest, let minutes = latest.minutesLeft else { return nil }
        let time = String(format: "%d:%02d", minutes / 60, minutes % 60)
        if latest.charging { return "\(time) to full" }
        return latest.pluggedIn ? nil : "\(time) left"
    }

    private var peak: String {
        guard history.count > 1, let top = history.map(\.watts).max() else { return "one point a minute" }
        return String(format: "peak %.1f W", top)
    }
}

/// Power draw over the last hours as a filled curve, with the charge as a thin line.
/// A gap of more than five minutes (sleep, or the app not running) breaks both.
struct ConsumptionCurve: View {
    var samples: [BatterySample]
    var span: TimeInterval
    var theme: Theme

    var body: some View {
        Canvas { context, size in
            let now = Date()
            let start = now.addingTimeInterval(-span)
            let points = samples.filter { $0.time >= start }
            let top = max(points.map(\.watts).max() ?? 1, 1)
            func x(_ date: Date) -> CGFloat { CGFloat(date.timeIntervalSince(start) / span) * size.width }
            func runs() -> [[BatterySample]] {
                var out: [[BatterySample]] = []
                for point in points {
                    if let last = out.last?.last, point.time.timeIntervalSince(last.time) <= 300 {
                        out[out.count - 1].append(point)
                    } else {
                        out.append([point])
                    }
                }
                return out
            }
            var baseline = Path()
            baseline.move(to: CGPoint(x: 0, y: size.height - 0.5))
            baseline.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
            context.stroke(baseline, with: .color(Color(theme.secondaryText).opacity(0.4)), lineWidth: 1)

            for run in runs() where run.count > 1 {
                var area = Path()
                var line = Path()
                var charge = Path()
                for (index, point) in run.enumerated() {
                    let px = x(point.time)
                    let py = size.height - CGFloat(point.watts / top) * (size.height - 4)
                    let cy = size.height - CGFloat(point.percent) / 100 * (size.height - 4)
                    if index == 0 {
                        area.move(to: CGPoint(x: px, y: size.height))
                        line.move(to: CGPoint(x: px, y: py))
                        charge.move(to: CGPoint(x: px, y: cy))
                    } else {
                        line.addLine(to: CGPoint(x: px, y: py))
                        charge.addLine(to: CGPoint(x: px, y: cy))
                    }
                    area.addLine(to: CGPoint(x: px, y: py))
                }
                area.addLine(to: CGPoint(x: x(run[run.count - 1].time), y: size.height))
                area.closeSubpath()
                context.fill(area, with: .color(Color(theme.accent).opacity(0.25)))
                context.stroke(line, with: .color(Color(theme.accent)), lineWidth: 1.5)
                context.stroke(charge, with: .color(Color(theme.secondaryText)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
    }
}
