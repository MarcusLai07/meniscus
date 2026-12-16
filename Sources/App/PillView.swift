// The status pill (SPEC §2b, docs/ENGINE.md 4.3): one opaque piece over Battery, Control
// Center and Clock, with a small button at its end for Notification Center.

import BarModel
import SwiftUI

enum PanelKind: Equatable {
    case calendar, battery
    /// The reveal bar of hidden items (stage 2d).
    case hidden
}

enum PillAction {
    case battery, controlCenter, clock, notificationCenter
    /// The video call the clock counts down to.
    case join(MeetingLink)
    /// A palette, by its `id`.
    case theme(String)
    case style(BarStyle)
    case opacity(Double)
    case appMenus(AppMenus)
    /// Opens YouTube Music, also when its own pill has no room on the bar.
    case music
    case settings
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
    /// For the right-click menu's checkmark.
    var menus = AppMenus.first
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
    var clock: ClockModel

    var body: some View {
        let state = model.state
        let theme = state.theme
        GeometryReader { proxy in
            HStack(spacing: 0) {
                if state.showsBattery {
                    segment(.battery, open: state.open == .battery) { BatteryGlyph(sample: state.battery, theme: theme) }
                }
                if state.showsControlCenter {
                    segment(.controlCenter, open: false) {
                        Image(systemName: "switch.2").font(.system(size: 12, weight: .semibold))
                    }
                }
                if state.showsClock {
                    ClockSegment(clock: clock, theme: theme, join: { model.act(.join($0)) }) { cue in
                        segment(.clock, open: state.open == .calendar) { ClockText(theme: theme, cue: cue) }
                    }
                    .layoutPriority(1)
                }
                NotificationButton(theme: theme) { model.act(.notificationCenter) }
            }
            .padding(.horizontal, 4)
            .foregroundStyle(Color(theme.text))
            .legible(theme)
            .opacity(state.dimmed ? 0.55 : 1)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .background(Lid(theme: theme))
            .contentShape(Rectangle())
            .contextMenu { BarMenu(theme: theme, menus: state.menus, act: { model.act($0) }) }
        }
        .animation(Motion.spring, value: state)
    }

    private func segment<Content: View>(_ action: PillAction, open: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        Button { model.act(action) } label: {
            content()
                .padding(.horizontal, 4)
                .frame(maxHeight: .infinity)
                .background(
                    Capsule().fill(Color(model.state.theme.accent).opacity(open ? 0.28 : 0)).padding(.vertical, 3)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The clock, and beside it the button to join a call that is about to start.
private struct ClockSegment<Content: View>: View {
    @ObservedObject var clock: ClockModel
    var theme: Theme
    var join: (MeetingLink) -> Void
    @ViewBuilder var content: (ClockText.Cue?) -> Content

    var body: some View {
        TimelineView(.everyMinute) { context in
            let cue = clock.countsDown ? Agenda().cue(clock.today, now: context.date).map { ClockText.Cue(event: $0.event, minutes: $0.minutes) } : nil
            HStack(spacing: 0) {
                content(cue)
                if let link = cue?.event.link {
                    Button { join(link) } label: {
                        Image(systemName: "video.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(Color(theme.glow[1].ink))
                            .frame(width: 22, height: 16).background(Capsule().fill(Neon.sweep(theme)))
                            .frame(maxHeight: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Join “\(cue?.event.title ?? "")” with \(link.service)")
                    .accessibilityLabel("Join with \(link.service)")
                }
            }
            .animation(Motion.spring, value: cue)
        }
    }
}

struct BatteryGlyph: View {
    static let body = CGSize(width: 25, height: 13)

    var sample: BatterySample?
    var theme: Theme

    var body: some View {
        let size = Self.body, fill = fill, level = size.width * CGFloat(sample?.percent ?? 0) / 100
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                // Deep enough a colour that one number reads on the full and the empty part alike.
                LinearGradient(colors: fill.map { Color($0).opacity(0.38) }, startPoint: .leading, endPoint: .trailing)
                    .frame(width: size.width).mask(alignment: .leading) { Rectangle().frame(width: level) }
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(LinearGradient(colors: fill.map { Color($0) }, startPoint: .leading, endPoint: .trailing), lineWidth: 1)
                label
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            // Its tip: a bolt while it charges, a plug while the adapter runs the Mac.
            if let sample, sample.pluggedIn {
                Image(systemName: sample.charging ? "bolt.fill" : "powerplug.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(Color(fill[1]))
                    .frame(width: 8)
            } else {
                Capsule().fill(Color(fill[1])).frame(width: 1.5, height: 4)
            }
        }
        .fixedSize()
        .accessibilityElement()
        .accessibilityLabel(sample.map { "Battery, \($0.percent) percent\($0.charging ? ", charging" : $0.pluggedIn ? ", plugged in" : "")" } ?? "Battery")
    }

    private var label: some View {
        Text(sample.map { "\($0.percent)" } ?? "").font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
            .frame(width: Self.body.width, height: Self.body.height)
    }

    /// Green while it charges, red when it is nearly empty, else the theme's neon.
    private var fill: [RGBA] {
        guard let sample else { return [theme.accent, theme.accent] }
        if sample.charging { return [RGBA(0x30D158), RGBA(0x7CF29A)] }
        return sample.percent <= 20 ? [RGBA(0xFF453A), RGBA(0xFF6B5E)] : [theme.glow[0], theme.glow[1]]
    }
}

/// The time, with the weekday and date when they fit. Built from parts joined by spaces, like
/// the system clock: a single localized template adds commas and "at" (en_US
/// "Mon, Dec 14 at 17:52"), which doesn't fit where the real clock sits.
/// Just before an event, the minutes until it take the date's place.
struct ClockText: View {
    struct Cue: Equatable {
        var event: AgendaEvent
        var minutes: Int

        var text: String { minutes == 0 ? "now" : "\(minutes) min" }
    }

    var theme: Theme
    var cue: Cue?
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
                if let cue {
                    counting(cue, context.date)
                } else {
                    Text(Self.text(context.date, weekday: true, day: true))
                    Text(Self.text(context.date, weekday: true, day: false))
                }
                Text(Self.text(context.date, weekday: false, day: false))
            }
            .font(.system(size: 13).monospacedDigit())
            .lineLimit(1)
        }
        .help(cue.map { "“\($0.event.title)” \($0.minutes == 0 ? "starts now" : "in \($0.minutes) min")" } ?? "")
    }

    private func counting(_ cue: Cue, _ now: Date) -> some View {
        HStack(spacing: 5) {
            Circle().fill(Color(cue.event.color)).frame(width: 6, height: 6).shadow(color: Color(cue.event.color).opacity(0.9), radius: 3)
            Text(cue.text).fontWeight(.semibold).foregroundStyle(Neon.sweep(theme))
            Text(Self.text(now, weekday: false, day: false))
        }
    }
}

/// The small button at the pill's end that opens Notification Center. It was a dot, which looked
/// like one of macOS's lights but never meant anything.
struct NotificationButton: View {
    var theme: Theme
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "bell.fill")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(Color(theme.isClear ? theme.text : theme.secondaryText))
                .frame(width: 13)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Notification Center")
        .accessibilityLabel("Notification Center")
    }
}
