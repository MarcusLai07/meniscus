// How Calls draws what `CallsWidget` knows: its two tiles, its card and its lines in Settings. Time moves in here, by
// `TimelineView`, so that nothing is published every second.

import BarModel
import SwiftUI

struct CallsTile: View {
    @ObservedObject var widget: CallsWidget
    var look: TileLook
    @Environment(\.moment) private var moment

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = moment ?? context.date
            // In a call but not open, as another is more urgent: it still says that there is one.
            if widget.running != nil {
                TileRing(level: widget.meeting.map { CallWords.gone(start: $0.start, end: $0.end, now: now) } ?? 0, symbol: widget.glance.symbol, look: look)
            } else {
                switch widget.face == "icon" ? .none : CallWords.next(widget.meetings, now: now) {
                case let .minutes(minutes): TileWords(large: "\(minutes)", small: "min", look: look)
                case let .now(start): TileWords(large: "now", small: CallWords.clock(start), look: look)
                case let .at(start): TileWords(large: CallWords.clock(start), small: "next", look: look)
                case .none: TileSymbol(name: widget.glance.symbol, look: look)
                }
            }
        }
    }
}

struct CallsLiveTile: View {
    @ObservedObject var widget: CallsWidget
    var look: TileLook
    @Environment(\.moment) private var moment

    var body: some View {
        if let call = widget.running {
            TimelineView(.periodic(from: call.since, by: 1)) { context in
                let now = moment ?? context.date
                TileLine(title: CallWords.timer(now.timeIntervalSince(call.since)), line: widget.muted == true ? "muted" : widget.title, look: look) {
                    TileRing(level: widget.meeting.map { CallWords.gone(start: $0.start, end: $0.end, now: now) } ?? 0,
                             symbol: widget.muted == true ? "mic.slash.fill" : "mic.fill", look: look)
                }
            }
        }
    }
}

struct CallsCard: View {
    @ObservedObject var widget: CallsWidget
    var theme: Theme
    @Environment(\.moment) private var moment

    var body: some View {
        VStack(alignment: .leading, spacing: theme.pool.gap) {
            if let call = widget.running { inCall(call) } else { between }
        }
    }

    // MARK: In a call

    @ViewBuilder private func inCall(_ call: CallsWidget.Running) -> some View {
        CardTitle(widget.title, note: widget.meeting?.link.map { CallWords.short($0.service) } ?? "", isName: true, theme: theme)
        let muted = widget.muted == true
        TimelineView(.periodic(from: call.since, by: 1)) { context in
            let now = moment ?? context.date, next = upcoming(now: now)
            // One that can be joined already goes above the buttons.
            let due = next.map { CallWords.canJoin(start: $0.start, end: $0.end, now: now) } ?? false
            VStack(alignment: .leading, spacing: theme.pool.gap) {
                if muted { mutedPool } else { CallsTimerPool(call: call, meeting: widget.meeting, now: now, theme: theme) }
                if let next, due { row(next, now: now) }
                buttons(call, muted: muted)
                if muted { words("Your Mac’s microphone is off. The call still shows you as unmuted.") }
                if widget.muted == nil { words("This microphone has no mute switch. Mute in \(call.app.name) instead.") }
                if let trouble = widget.trouble { words(trouble) }
                if let next, !due, !muted { row(next, now: now) }
            }
        }
    }

    private func upcoming(now: Date) -> AgendaEvent? {
        CallWords.coming(widget.meetings, now: now).first { $0.id != widget.meeting?.id && $0.start >= (widget.meeting?.start ?? .distantPast) }
    }

    private var mutedPool: some View {
        CardPool(theme: theme) {
            VStack(spacing: 6) {
                Image(systemName: "mic.slash").font(.system(size: 30, weight: .semibold)).frame(height: 38)
                Text("You’re muted").font(theme.font(19, .heavy))
                Text(widget.mutedSince.map { "since \(CallWords.clock($0)), everywhere on this Mac" } ?? "everywhere on this Mac")
                    .font(theme.font(12.5, .medium, digits: true)).foregroundStyle(Color(theme.secondaryText))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func buttons(_ call: CallsWidget.Running, muted: Bool) -> some View {
        let name = call.app.name, show = name.count <= 10 ? "Show \(name)" : "Show app"
        HStack(spacing: 8) {
            if widget.muted != nil {
                CardButton(title: muted ? "Unmute" : "Mute", symbol: muted ? "mic.fill" : "mic.slash.fill", strong: true, wide: true, theme: theme) { widget.setMuted(!muted) }
            }
            // Muted, the one thing to do has the whole line.
            if !muted { CardButton(title: show, symbol: "macwindow", wide: true, theme: theme) { widget.showApp() } }
        }
    }

    // MARK: Between calls

    @ViewBuilder private var between: some View {
        CardTitle("Calls", theme: theme)
        if widget.muted == true {
            words("Your Mac’s microphone is off.")
            CardButton(title: "Unmute", symbol: "mic.fill", wide: true, theme: theme) { widget.setMuted(false) }
            if let trouble = widget.trouble { words(trouble) }
        }
        switch widget.access {
        case .allowed:
            TimelineView(.everyMinute) { context in
                let now = moment ?? context.date, all = CallWords.coming(widget.meetings, now: now)
                VStack(alignment: .leading, spacing: theme.pool.gap) {
                    if all.isEmpty {
                        CardNote(symbol: "video", text: "Nothing more today", theme: theme)
                    } else {
                        ForEach(all.prefix(Self.most)) { row($0, now: now) }
                        if all.count > Self.most { words("and \(all.count - Self.most) more") }
                        words("From the calendars you chose under Clock.")
                    }
                }
            }
        case .unasked:
            CardAsk(symbol: "calendar.badge.plus", title: "Your meetings", text: widget.access.note?.text ?? "", button: "Show My Events…", theme: theme) { widget.host.clock.ask() }
        case .refused:
            CardAsk(symbol: "calendar.badge.exclamationmark", title: "Your meetings", text: widget.access.note?.text ?? "", button: "Calendar Settings…", theme: theme) {
                widget.host.closeCard()
                widget.host.clock.openPrivacySettings()
            }
        case .borrowed:
            CardNote(symbol: "calendar", text: widget.access.note?.text ?? "", theme: theme)
        }
    }

    private static let most = 6

    private func words(_ text: String) -> some View {
        Text(text).font(theme.font(12, .semibold)).foregroundStyle(Color(theme.secondaryText)).fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ event: AgendaEvent, now: Date) -> some View {
        let title = event.title.isEmpty ? "No title" : String(event.title.prefix(120))
        return CardPool(theme: theme) {
            HStack(spacing: 10) {
                Button { widget.openCalendar(event) } label: {
                    HStack(spacing: 10) {
                        Drop().fill(Color(event.color)).frame(width: 10, height: 14)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(title).font(theme.font(14, .bold))
                            Text(CallWords.row(start: event.start, end: event.end, now: now)).font(theme.font(12, .medium, digits: true))
                                .foregroundStyle(Color(theme.secondaryText))
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Show in Calendar")
                if let link = event.link {
                    if CallWords.canJoin(start: event.start, end: event.end, now: now) {
                        JoinButton(theme: theme, link: link) { widget.join(event) }
                    } else {
                        Text(CallWords.short(link.service)).font(theme.font(12, .semibold)).foregroundStyle(Color(theme.secondaryText)).fixedSize()
                    }
                }
            }
            .frame(minHeight: 30)
        }
    }
}

/// The time in the call, large, in a pool that fills as the scheduled time goes by.
private struct CallsTimerPool: View {
    var call: CallsWidget.Running
    var meeting: AgendaEvent?
    var now: Date
    var theme: Theme

    var body: some View {
        let level = meeting.map { CallWords.gone(start: $0.start, end: $0.end, now: now) } ?? 0
        let shape = RoundedRectangle(cornerRadius: theme.pool.radius, style: .continuous)
        ZStack(alignment: .leading) {
            shape.fill(theme.tray)
            words(theme.text)
            // The same words again in the filling's ink, cut to where it is.
            ZStack {
                Rectangle().fill(theme.filling)
                words(theme.onFilling)
            }
            .mask(alignment: .leading) { GeometryReader { proxy in Rectangle().frame(width: proxy.size.width * level) } }
            .accessibilityHidden(true)
        }
        .frame(height: 110).clipShape(shape)
        .accessibilityElement(children: .combine)
    }

    private func words(_ ink: RGBA) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(CallWords.timer(now.timeIntervalSince(call.since))).font(theme.font(44, .heavy, digits: true)).lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            HStack {
                Text(meeting.map { CallWords.scheduled(start: $0.start, end: $0.end, now: now) } ?? "since \(CallWords.clock(call.since))")
                Spacer()
                if let meeting, meeting.end > now { Text("ends \(CallWords.clock(meeting.end))") }
            }
            .font(theme.font(12.5, .bold, digits: true))
        }
        .foregroundStyle(Color(ink)).padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 13)
    }
}

struct CallsSettings: View {
    @ObservedObject var widget: CallsWidget
    var theme: Theme

    var body: some View {
        SettingsGroup(title: "Which apps count as calls", note: "Zoom, Teams, Webex, FaceTime, Slack, Discord, WhatsApp, Signal, Telegram, Skype and web browsers already do.", theme: theme) {
            ForEach(widget.extra.sorted { ($0.value, $0.key) < ($1.value, $1.key) }, id: \.key) { id, name in
                SettingsLine(label: name, theme: theme) { SettingsButton(title: "Remove", theme: theme) { widget.remove(id) } }
            }
            SettingsChoice(label: "Add a running app", selection: Binding(get: { "" }, set: { widget.add($0) }), options: options, theme: theme)
        }
        SettingsGroup(note: "If a call ends while you have muted it here, the microphone is turned on again.", theme: theme) {
            SettingsSwitch(label: "Unmute when the call ends", isOn: Binding(get: { widget.unmutes }, set: { widget.set(unmutes: $0) }), theme: theme)
        }
    }

    private var options: [(String, String)] {
        [("", "Choose…")] + widget.openApps().filter { CallApps.app($0.id, extra: widget.extra) == nil }.map { ($0.id, $0.name) }
    }
}
