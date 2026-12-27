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
    /// A click on bar that only looks empty, which closes what is open.
    case nothing
    /// Opens YouTube Music, also when its own pill has no room on the bar.
    case music
    case settings
    /// Installs the newer version that is out, and restarts.
    case update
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
    var seat = Seat()
    /// A panel hangs from it, or from what it runs together with: that isn't see-through meanwhile.
    var pours = false, solid = false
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
        let _ = Draws.count("pill")
        GeometryReader { proxy in
            // It is as wide as what it covers, whatever is on it: what is left over goes between its parts.
            HStack(spacing: 0) {
                if state.showsBattery {
                    segment(.battery, open: state.open == .battery) { BatteryGlyph(sample: state.battery, theme: theme) }
                    Spacer(minLength: 0)
                }
                if state.showsControlCenter {
                    segment(.controlCenter, open: false) {
                        Image(systemName: "switch.2").font(.system(size: 12, weight: .semibold)).accessibilityLabel("Control Center")
                    }
                    .help("Control Center")
                    Spacer(minLength: 0)
                }
                if state.showsClock {
                    ClockSegment(clock: clock, theme: theme, seat: state.seat, join: { model.act(.join($0)) }) { cue in
                        segment(.clock, open: state.open == .calendar) { ClockText(theme: theme, cue: cue) }
                    }
                    .layoutPriority(1)
                    Spacer(minLength: 0)
                }
                NotificationButton(theme: theme, seat: state.seat) { model.act(.notificationCenter) }
            }
            .padding(.horizontal, 4)
            .foregroundStyle(Color(theme.text))
            .legible(theme)
            .opacity(state.dimmed ? 0.55 : 1)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .background(Lid(theme: theme, sides: state.seat.sides, pours: state.pours, solid: state.solid).inPiece(state.seat))
            .contentShape(Rectangle())
            .contextMenu { BarMenu(theme: theme, menus: state.menus, act: { model.act($0) }) }
        }
        .animation(Motion.spring, value: state)
        .seated(state.seat, reaching: true)
    }

    private func segment<Content: View>(_ action: PillAction, open: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        Button { model.act(action) } label: {
            content()
                .padding(.horizontal, 4)
                .frame(maxHeight: .infinity)
                .background(
                    model.state.theme.tablet.fill(Color(model.state.theme.accent).opacity(open ? 0.28 : 0)).padding(.vertical, 3)
                )
                .tinted(open ? 0.3 : 0, model.state.theme)
                .reaching(model.state.seat)
        }
        .buttonStyle(HoverButtonStyle(theme: model.state.theme, radius: 12, inset: 3, seat: model.state.seat))
    }
}

/// The clock, and beside it the button to join a call that is about to start.
private struct ClockSegment<Content: View>: View {
    @ObservedObject var clock: ClockModel
    var theme: Theme
    var seat: Seat
    var join: (MeetingLink) -> Void
    @ViewBuilder var content: (ClockText.Cue?) -> Content
    @Environment(\.moment) private var moment

    var body: some View {
        TimelineView(.everyMinute) { context in
            let cue = clock.countsDown ? Agenda().cue(clock.today, now: moment ?? context.date).map { ClockText.Cue(event: $0.event, minutes: $0.minutes) } : nil
            HStack(spacing: 0) {
                content(cue)
                if let link = cue?.event.link {
                    Button { join(link) } label: {
                        CallMark(theme: theme).frame(maxHeight: .infinity).reaching(seat)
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

/// The time, with the weekday and as much of the date as fits: "Fri 25 Dec", or "Fri 25" in a wider face. Built from parts joined by spaces, like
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
    @Environment(\.moment) private var moment

    /// How much of the date is beside the time.
    private enum Day { case whole, number, weekday, none }

    private static func date(_ date: Date, _ day: Day) -> String {
        let words = ClockWords.now
        let parts = switch day {
        case .whole: [words.weekday, words.day]
        case .number: [words.weekday, words.number]
        case .weekday: [words.weekday]
        case .none: [DateFormatter]()
        }
        return parts.map { $0.string(from: date) }.joined(separator: " ")
    }

    private static func text(_ date: Date, _ day: Day) -> String {
        [Self.date(date, day), ClockWords.now.time.string(from: date)].filter { !$0.isEmpty }.joined(separator: " ")
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = moment ?? context.date
            let _ = Draws.count("clock")
            let fields = self.theme.cut?.meter == .field, theme = fields ? self.theme.onField(0) : self.theme
            ViewThatFits(in: .horizontal) {
                if let cue {
                    counting(cue, now, theme)
                } else if theme.cut?.meter == .bar || theme.cut?.meter == .dots {
                    parted(now, .whole, theme)
                    parted(now, .number, theme)
                    parted(now, .weekday, theme)
                } else {
                    Text(Self.text(now, .whole))
                    Text(Self.text(now, .number))
                    Text(Self.text(now, .weekday))
                }
                if theme.cut?.meter == .dots { Figure(text: Self.text(now, .none), size: 13, theme: theme) } else { Text(Self.text(now, .none)) }
            }
            .font(theme.font(13, digits: true))
            .lineLimit(1)
            .padding(.horizontal, fields ? 6 : 0)
            .barField(0, fields ? self.theme : .classic)
        }
        .help(cue.map { "“\($0.event.title)” \($0.minutes == 0 ? "starts now" : "in \($0.minutes) min")" } ?? "")
    }

    /// The day on a tab, or the time in dots.
    private func parted(_ now: Date, _ day: Day, _ theme: Theme) -> some View {
        let date = Self.date(now, day), time = Self.text(now, .none)
        return HStack(spacing: 6) {
            if theme.cut?.meter == .bar {
                Text(date).padding(.horizontal, 5).barField(0, theme)
                Text(time)
            } else {
                Text(date).font(theme.font(11.5)).foregroundStyle(Color(theme.isClear ? theme.text : theme.secondaryText))
                Figure(text: time, size: 13, theme: theme)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func counting(_ cue: Cue, _ now: Date, _ theme: Theme) -> some View {
        HStack(spacing: 5) {
            CueMark(theme: theme, color: cue.event.color)
            Text(cue.text).font(theme.font(13, .semibold, digits: true)).foregroundStyle(theme.cut == nil ? AnyShapeStyle(Neon.sweep(theme)) : AnyShapeStyle(Color(theme.legible(theme.liquid[0]))))
            Text(Self.text(now, .none))
        }
    }
}

/// The small button at the pill's end that opens Notification Center. It was a dot, which looked
/// like one of macOS's lights but never meant anything.
struct NotificationButton: View {
    var theme: Theme
    var seat = Seat()
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "bell.fill")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(Color(theme.isClear ? theme.text : theme.secondaryText))
                .frame(width: 13)
                .frame(maxHeight: .infinity)
                .reaching(seat)
        }
        .buttonStyle(HoverButtonStyle(theme: theme, radius: 6, inset: 3, seat: seat))
        .help("Notification Center")
        .accessibilityLabel("Notification Center")
    }
}
