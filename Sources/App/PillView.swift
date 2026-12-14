// The status pill (SPEC §2b, docs/ENGINE.md 4.3): one opaque piece over Battery, Control
// Center and Clock, with a small button at its end for Notification Center.

import BarModel
import SwiftUI

enum PanelKind: Equatable {
    case calendar, battery
}

enum PillAction {
    case battery, controlCenter, clock, notificationCenter
    case theme(String)
    case quit
}

struct PillState: Equatable {
    var theme: Theme = .classic
    /// On a display without focus macOS dims the bar; the pill dims its content to match.
    var dimmed = false
    var showsBattery = false
    var showsControlCenter = false
    var showsClock = false
    var battery: BatterySample?
    var open: PanelKind?
}

final class PillModel: ObservableObject {
    @Published private(set) var state = PillState()
    var act: (PillAction) -> Void = { _ in }

    func apply(_ next: PillState) {
        if next != state { state = next }
    }
}

struct PillView: View {
    @ObservedObject var model: PillModel

    var body: some View {
        let state = model.state
        let theme = state.theme
        GeometryReader { proxy in
            let radius = min(theme.radius, proxy.size.height / 2)
            HStack(spacing: 0) {
                if state.showsBattery {
                    segment(.battery, open: state.open == .battery) { BatteryGlyph(sample: state.battery) }
                }
                if state.showsControlCenter {
                    segment(.controlCenter, open: false) {
                        Image(systemName: "switch.2").font(.system(size: 12, weight: .semibold))
                    }
                }
                if state.showsClock {
                    segment(.clock, open: state.open == .calendar) { ClockText() }
                        .layoutPriority(1)
                }
                NotificationButton(theme: theme) { model.act(.notificationCenter) }
            }
            .padding(.horizontal, 4)
            .foregroundStyle(Color(theme.text))
            .opacity(state.dimmed ? 0.55 : 1)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color(theme.pillFill))
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color(theme.pillStroke ?? RGBA(0, alpha: 0)), lineWidth: 1)
            )
            .contentShape(Rectangle())
            .contextMenu { menu(theme) }
        }
        .animation(Motion.spring, value: state)
    }

    private func segment<Content: View>(_ action: PillAction, open: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        Button { model.act(action) } label: {
            content()
                .padding(.horizontal, 5)
                .frame(maxHeight: .infinity)
                .background(
                    Capsule().fill(Color(model.state.theme.accent).opacity(open ? 0.28 : 0)).padding(.vertical, 3)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func menu(_ current: Theme) -> some View {
        ForEach(Theme.all) { theme in
            Button { model.act(.theme(theme.id)) } label: {
                if theme.id == current.id { Label(theme.name, systemImage: "checkmark") } else { Text(theme.name) }
            }
        }
        Divider()
        Button("Quit menubar-fluid") { model.act(.quit) }
    }
}

struct BatteryGlyph: View {
    var sample: BatterySample?

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .regular))
            .symbolRenderingMode(.hierarchical)
    }

    private var symbol: String {
        guard let sample else { return "battery.100percent" }
        if sample.charging { return "battery.100percent.bolt" }
        switch sample.percent {
        case 88...: return "battery.100percent"
        case 63...: return "battery.75percent"
        case 38...: return "battery.50percent"
        case 13...: return "battery.25percent"
        default: return "battery.0percent"
        }
    }
}

/// The time, with the weekday and date when they fit. Built from parts joined by spaces, like
/// the system clock: a single localized template adds commas and "at" (en_US
/// "Mon, Dec 14 at 17:52"), which doesn't fit where the real clock sits.
struct ClockText: View {
    private static let weekday = formatter("EEE")
    private static let day = formatter("MMMd")
    private static let time = formatter("jmm")

    private static func formatter(_ template: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter
    }

    private static func text(_ date: Date, weekday: Bool, day: Bool) -> String {
        var parts: [String] = []
        if weekday { parts.append(Self.weekday.string(from: date)) }
        if day { parts.append(Self.day.string(from: date)) }
        parts.append(time.string(from: date))
        return parts.joined(separator: " ")
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            ViewThatFits(in: .horizontal) {
                Text(Self.text(context.date, weekday: true, day: true))
                Text(Self.text(context.date, weekday: true, day: false))
                Text(Self.text(context.date, weekday: false, day: false))
            }
            .font(.system(size: 13).monospacedDigit())
            .lineLimit(1)
        }
    }
}

/// The small button in the pill's corner that opens Notification Center.
struct NotificationButton: View {
    var theme: Theme
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color(theme.accent))
                .frame(width: 5, height: 5)
                .frame(width: 12)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Notification Center")
    }
}
