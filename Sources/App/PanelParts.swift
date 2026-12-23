// The parts of the panels under the bar (docs/THEMES.md): their back, buttons, and the rows and days of the calendar.

import BarModel
import SwiftUI

/// The neon look the panels share, from the theme's glow colours.
enum Neon {
    static func sweep(_ theme: Theme) -> LinearGradient {
        // A cut style has one colour, and no light in it.
        LinearGradient(colors: (theme.cut == nil ? theme.glow : theme.liquid).map { Color($0) }, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// Sizes that go with how a theme draws its parts.
struct PanelMeasures {
    var padding: EdgeInsets
    /// Between the groups of a panel, and between a title and its list.
    var gap: CGFloat, small: CGFloat
    /// Between what the battery's panel measures.
    var gauges: CGFloat
    var clock: CGSize
    var battery: CGFloat
    /// The month's name, and the row it is in.
    var title: CGFloat, header: CGFloat
    /// Between that and its days, between the weeks, and between the events.
    var month: CGFloat, weeks: CGFloat, rows: CGFloat
    /// In the list of what comes next. Liquid's larger words have no room for “Today”.
    var day: Agenda.SaysDay
    /// Beside the hidden icons, and how round one is under the pointer.
    var sides: CGFloat, over: CGFloat
}

extension Theme {
    var panel: PanelMeasures {
        switch kit {
        case .standard:
            PanelMeasures(padding: EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14), gap: 12, small: 6, gauges: 11, clock: CGSize(width: 320, height: 560), battery: 300,
                          title: 14, header: 20, month: 6, weeks: 1, rows: 4, day: .always, sides: 7, over: 5)
        case .cut:
            PanelMeasures(padding: room, gap: 14, small: cut?.hasCards == false ? 4 : 7, gauges: 14, clock: CGSize(width: 320, height: 640), battery: 320,
                          title: 15, header: 26, month: 0, weeks: 0, rows: cut?.hasCards == false ? 0 : 6, day: .unlessToday, sides: 16, over: corner(8))
        case .liquid:
            PanelMeasures(padding: EdgeInsets(top: 22, leading: 14, bottom: 20, trailing: 14), gap: 14, small: 7, gauges: 14, clock: CGSize(width: 320, height: 666), battery: 320,
                          title: 16, header: 28, month: 0, weeks: 0, rows: 7, day: .unlessToday, sides: 16, over: 10)
        }
    }
}

extension Theme {
    /// Between a cut style's panel and what is on it: its line, or its shadow, takes some.
    var room: EdgeInsets {
        switch cut?.heading {
        case .inLine: EdgeInsets(top: 10, leading: 20, bottom: 20, trailing: 20)
        case .engraved: cut?.control == nil ? EdgeInsets(top: 18, leading: 20, bottom: 20, trailing: 20) : EdgeInsets(top: 14, leading: 18, bottom: 18, trailing: 18)
        case .band: EdgeInsets(top: 8, leading: 14, bottom: 14, trailing: 14)
        case .tab: EdgeInsets(top: 0, leading: 16, bottom: 21, trailing: 21)
        case .ruled: EdgeInsets(top: 22, leading: 18, bottom: 18, trailing: 18)
        case nil: EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14)
        }
    }
}

// MARK: The panel

/// What every panel under the bar is drawn on.
struct PanelBack: View {
    var theme: Theme
    /// How thick the edge's light on the inside is.
    var glow: CGFloat = 5
    @Environment(\.isPoured) private var isPoured

    var body: some View {
        switch theme.kit {
        case .standard: box
        case .cut: CutBack(theme: theme)
        case .liquid:
            // The liquid it is poured of is there already; otherwise it is a drop of its own.
            if !isPoured {
                let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
                shape.fill(Color(theme.panelFill))
                if let line = theme.edge.first { shape.strokeBorder(Color(line), lineWidth: 1) }
            }
        }
    }

    private var box: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous), sweep = Neon.sweep(theme)
        return ZStack {
            shape.fill(Color(theme.panelFill))
            shape.fill(RadialGradient(colors: [Color(theme.glow[0]).opacity(0.2), .clear], center: .topLeading, startRadius: 0, endRadius: 260))
            shape.fill(RadialGradient(colors: [Color(theme.glow[2]).opacity(0.18), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 300))
            // The edge, and its light on the inside.
            shape.strokeBorder(sweep, lineWidth: glow).blur(radius: glow + 2).opacity(0.75)
            shape.strokeBorder(sweep, lineWidth: 1.2)
        }
        .clipShape(shape)
    }
}

/// A panel's content, with its room around it.
struct PanelChrome<Content: View>: View {
    var theme: Theme
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(theme.panel.padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .foregroundStyle(Color(theme.text))
            .panelBack(theme)
    }
}

// MARK: Buttons

/// As wide as the panel.
struct PanelButton: View {
    var title: String
    var theme: Theme
    var action: () -> Void

    var body: some View {
        switch theme.kit {
        case .liquid, .cut: LiquidButton(title: title, height: 38, full: false, wide: true, theme: theme, action: action)
        case .standard:
            Button(action: action) {
                Text(title)
                    .font(theme.font(12, .medium))
                    .frame(maxWidth: .infinity, minHeight: 15)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color(theme.text).opacity(0.08)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// As wide as its word.
struct SmallButton: View {
    var title: String
    var theme: Theme
    var action: () -> Void

    var body: some View {
        switch theme.kit {
        case .liquid, .cut: LiquidButton(title: title, height: 24, full: false, theme: theme, action: action)
        case .standard:
            Button(action: action) {
                Text(title).font(theme.font(11, .medium)).padding(.horizontal, 8).frame(height: 18)
                    .background(Capsule().fill(Color(theme.text).opacity(0.1))).contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}

/// Opens an event's video call.
struct JoinButton: View {
    var theme: Theme
    var link: MeetingLink
    var action: () -> Void

    var body: some View {
        Group {
            switch theme.kit {
            case .liquid, .cut: LiquidButton(title: "Join", symbol: "video.fill", height: 30, theme: theme, action: action)
            case .standard:
                Button(action: action) {
                    Label("Join", systemImage: "video.fill").font(theme.font(10.5, .bold))
                        .foregroundStyle(Color(theme.onGlow))
                        .padding(.horizontal, 9).frame(height: 20)
                        .background(Capsule().fill(Neon.sweep(theme)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .help("Join with \(link.service)")
    }
}

/// Why a list is empty, or what is missing.
struct PanelNote: View {
    var symbol: String
    var text: String
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .standard: words(14, 11).padding(.vertical, 4)
        case .liquid, .cut:
            words(17, 12.5).padding(.horizontal, theme.beside(14)).padding(.vertical, 10).frame(maxWidth: .infinity, minHeight: LiquidRow.height, alignment: .leading)
                .background(CardGround(theme: theme, radius: 18))
        }
    }

    private func words(_ mark: CGFloat, _ size: CGFloat) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: mark))
            Text(text).font(theme.font(size)).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color(theme.secondaryText))
    }
}

// MARK: The month

struct MonthDay: Identifiable {
    var id: Date { date }
    var date: Date
    var number: Int
    var today: Bool
    /// Its events are the ones listed.
    var chosen: Bool
    /// In the month that shows, not the one before or after.
    var here: Bool
    /// The colours of its calendars.
    var marks: [RGBA]
    /// For VoiceOver: which day, and what is on it.
    var spoken: String
    var value: String
}

struct WeekdayNames: View {
    var names: [String]
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .standard: row(10, height: 16)
        case .liquid, .cut: row(11.5, height: 20).named(theme)
        }
    }

    private func row(_ size: CGFloat, height: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(names.indices, id: \.self) { index in
                Text(names[index]).font(theme.font(size, .semibold)).foregroundStyle(Color(theme.secondaryText))
                    .frame(maxWidth: .infinity).frame(height: height)
            }
        }
    }
}

/// A row of the month, which is one part because a theme may draw something behind all of it.
struct MonthWeek: View {
    var days: [MonthDay]
    var theme: Theme
    var pick: (Date) -> Void

    var body: some View {
        switch theme.kit {
        case .standard: row(cell)
        case .cut: row { CutDay(day: $0, theme: theme) }
        case .liquid: row { LiquidWeek.cell($0, theme) }.background { LiquidWeek(days: days, theme: theme) }
        }
    }

    private func row<Cell: View>(_ cell: @escaping (MonthDay) -> Cell) -> some View {
        HStack(spacing: 0) {
            ForEach(days) { day in
                Button { pick(day.date) } label: { cell(day) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(day.spoken)
                    .accessibilityValue(day.value)
                    .accessibilityAddTraits(day.chosen ? .isSelected : [])
            }
        }
    }

    private func cell(_ day: MonthDay) -> some View {
        VStack(spacing: 1) {
            Text("\(day.number)").font(theme.font(12, day.today ? .bold : .regular, digits: true))
                .foregroundStyle(Color(day.today ? theme.onGlow : theme.text))
                .frame(width: 22, height: 20)
                .background {
                    if day.today { Capsule().fill(Neon.sweep(theme)).shadow(color: Color(theme.glow[1]).opacity(0.9), radius: 5) }
                    if day.chosen { Capsule().strokeBorder(Neon.sweep(theme), lineWidth: 1.5).padding(day.today ? -2.5 : -0.5) }
                }
            HStack(spacing: 2) {
                ForEach(Array(day.marks.enumerated()), id: \.offset) { _, color in
                    Circle().fill(Color(color)).frame(width: 3.5, height: 3.5)
                }
            }
            .frame(height: 4)
        }
        .frame(maxWidth: .infinity).frame(height: 27)
        .opacity(day.here ? 1 : 0.3)
        .contentShape(Rectangle())
    }
}

// MARK: The list of events

struct SectionTitle: View {
    var text: String
    var theme: Theme

    var body: some View {
        switch theme.kit {
        // As tall with smaller words, or a list under it shows a sliver of its next row.
        case .standard: Text(text).font(theme.font(11, .semibold)).foregroundStyle(Neon.sweep(theme)).frame(minHeight: 14)
        case .liquid, .cut: Text(text).font(theme.font(theme.cut?.heading == .engraved ? 11.5 : 14, .bold)).foregroundStyle(Color(theme.secondaryText)).frame(minHeight: 17).named(theme)
        }
    }
}

/// Between the events that have begun and the rest.
struct NowLine: View {
    var theme: Theme

    var body: some View {
        Group {
            switch theme.kit {
            case .cut: Color(theme.liquid[0]).frame(height: 2).padding(.vertical, 3)
            case .liquid: LiquidSurface().stroke(theme.pour, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).frame(height: 8)
            case .standard:
                HStack(spacing: 0) {
                    Circle().fill(Color(theme.text)).frame(width: 6, height: 6)
                    Capsule().fill(Neon.sweep(theme)).frame(height: 2)
                }
                .shadow(color: Color(theme.glow[1]).opacity(0.9), radius: 3)
            }
        }
        .accessibilityElement().accessibilityLabel("Now")
    }
}

/// How far away something is, in a word or two.
struct Badge: View {
    var text: String
    /// Beside a button that is filled already.
    var plain: Bool
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .liquid, .cut: Text(text).font(theme.font(12.5, .semibold, digits: true)).foregroundStyle(Color(theme.text)).fixedSize()
        case .standard:
            Text(text).font(theme.font(10, .bold, digits: true)).foregroundStyle(Color(plain ? theme.secondaryText : theme.onGlow))
                .padding(.horizontal, plain ? 0 : 6).padding(.vertical, 2)
                .background { if !plain { Capsule().fill(Neon.sweep(theme)) } }
                .fixedSize()
        }
    }
}

struct EventRow: View {
    var event: AgendaEvent
    /// Under its title: when and where. And for VoiceOver, with the day.
    var line: String, spoken: String
    var distance: Agenda.Distance
    /// The first of what comes next.
    var next: Bool
    /// How much of it is over, 0 to 1.
    var gone: Double
    /// Its call, while it can be joined.
    var link: MeetingLink?
    var theme: Theme
    var join: (MeetingLink) -> Void
    var open: () -> Void

    var body: some View {
        Group {
            switch theme.kit {
            case .standard:
                content(8) { Capsule().fill(Color(event.color)).frame(width: 3).shadow(color: Color(event.color).opacity(0.8), radius: 3) }
                    .padding(.vertical, 5).padding(.horizontal, 8)
                    .frame(height: 38)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(theme.text).opacity(next ? 0.09 : 0.05)))
                    .opacity(gone >= 1 ? 0.5 : 1)
            case .liquid, .cut:
                content(8, title: 14, .bold, size: 12, scale: 0.8, over: gone > 0 && gone < 1) { Bead(color: event.color, theme: theme).frame(width: 10, height: theme.cut.map { $0.meter == .scale || $0.meter == .rule } == true ? 30 : 14) }
                    .padding(.leading, theme.beside(14)).padding(.trailing, theme.beside(9))
                    .frame(height: LiquidRow.height)
                    .background(LiquidRow(color: event.color, gone: gone, theme: theme))
                    .opacity(gone >= 1 ? 0.5 : 1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .help("Show in Calendar")
        .accessibilityAction(named: "Show in Calendar", open)
    }

    private func content<Mark: View>(_ spacing: CGFloat, title: CGFloat = 12, _ weight: Font.Weight = .medium, size: CGFloat = 10.5, scale: CGFloat = 1, over: Bool = false, @ViewBuilder mark: () -> Mark) -> some View {
        HStack(spacing: spacing) {
            mark()
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title.isEmpty ? "No title" : event.title).font(theme.font(title, weight)).lineLimit(1)
                // The second colour doesn't read on what fills the row.
                Text(line).font(theme.font(size, digits: true)).foregroundStyle(Color(over ? theme.text : theme.secondaryText)).lineLimit(1).minimumScaleFactor(scale)
                    .accessibilityLabel(spoken)
            }
            Spacer(minLength: 0)
            switch distance {
            case .now: Badge(text: "now", plain: link != nil, theme: theme)
            case let .soon(minutes): Badge(text: "in \(minutes) min", plain: link != nil, theme: theme)
            case .later: EmptyView()
            }
            if let link { JoinButton(theme: theme, link: link) { join(link) } }
        }
    }
}
