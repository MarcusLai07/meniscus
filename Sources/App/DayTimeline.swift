// The Timeline widget (docs/TIMELINE.md): today as a ruler down an edge of the screen, on the desktop
// under every window, and a card beside it for what the pointer is on.

import AppKit
import BarModel
import Engine
import SwiftUI

enum TimelineEdge: String, CaseIterable {
    case off, left, right
    /// A tube beneath the dock (docs/DOCK.md, "Widgets at the dock"), which the dock draws.
    case dock
}

/// What the ruler and its card show.
final class DayTimelineModel: ObservableObject {
    @Published var theme = Theme.classic
    @Published var edge = TimelineEdge.left
    /// How far down the ruler the pointer is, while it is on it or on the card.
    @Published var pointer: CGFloat?
    /// The events under the pointer.
    @Published var hovered: [AgendaEvent] = []
    /// How the card hangs on the ruler, and how far down that, while it is there.
    @Published var neck = Neck(at: 0)
    @Published var holds: CGFloat?
    /// At an event, if one is under the pointer.
    var openCalendar: (AgendaEvent?) -> Void = { _ in }
    var join: (MeetingLink) -> Void = { _ in }
    var setEdge: (TimelineEdge) -> Void = { _ in }
    var setOpacity: (Double) -> Void = { _ in }
    var openSettings: () -> Void = {}
}

// MARK: The ruler

struct DayRulerView: View {
    static let width: CGFloat = 58
    /// Above and below the hours, for the round ends and the day's marks.
    static let margin: CGFloat = 16
    /// Where whole-day events are, at the top; nothing is kept free without any.
    static let wholeDays: CGFloat = 12
    private static let labels: CGFloat = 20, gap: CGFloat = 5, marks: CGFloat = 13, bars: CGFloat = 11

    @ObservedObject var model: DayTimelineModel
    @ObservedObject var clock: ClockModel
    @Environment(\.moment) private var moment

    /// The ruler and the events for a moment: the view and the pointer go by the same.
    static func read(_ clock: ClockModel, now: Date, height: CGFloat) -> (top: CGFloat, ruler: DayRuler, events: [AgendaEvent]) {
        let events = Agenda().events(on: now, clock.today)
        let top = margin + (events.contains(where: \.allDay) ? wholeDays : 0)
        return (top, DayRuler(events, now: now, height: max(height - top - margin, 60)), events)
    }

    var body: some View {
        let theme = model.theme
        TimelineView(.everyMinute) { context in
            GeometryReader { proxy in
                let now = moment ?? context.date, (top, ruler, events) = Self.read(clock, now: now, height: proxy.size.height)
                ZStack(alignment: .topLeading) {
                    RulerBack(theme: theme, now: top + ruler.y(now), holds: model.holds)
                    days(events.filter(\.allDay))
                    ZStack(alignment: .topLeading) {
                        marks(ruler)
                        hours(ruler, now)
                        ForEach(ruler.blocks(events)) { bar($0, now) }
                        RulerNow(leading: leading, theme: theme).frame(width: Self.width - 8, height: 10)
                            .offset(x: 4, y: ruler.y(now) - 5).allowsHitTesting(false)
                    }
                    .offset(y: top)
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { model.openCalendar(model.hovered.first) }
        .contextMenu { menu }
        .animation(Motion.spring, value: clock.today)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Today’s timeline")
    }

    private var leading: Bool { model.edge != .right }

    /// A place across the ruler, counted from the screen's edge inwards.
    private func x(_ from: CGFloat, _ width: CGFloat) -> CGFloat { leading ? from : Self.width - from - width }

    private func days(_ events: [AgendaEvent]) -> some View {
        HStack(spacing: 3) {
            ForEach(events.prefix(4)) { Circle().fill(Color($0.color)).frame(width: 6, height: 6) }
        }
        .frame(width: Self.width, height: 6).offset(y: 11)
    }

    private func marks(_ ruler: DayRuler) -> some View {
        let quarters = ruler.hour >= 28
        return RulerMarks(
            places: ruler.marks(quarters: quarters).enumerated().map { (y: ruler.y($1), long: quarters ? $0 % 4 == 0 ? 2 : $0 % 4 == 2 ? 1 : 0 : 2) },
            leading: leading, pointer: model.pointer, height: ruler.height, theme: model.theme
        )
        .frame(width: Self.marks, height: ruler.height)
        .offset(x: x(Self.gap + Self.labels + 2, Self.marks))
        .animation(Motion.spring, value: model.pointer == nil)
    }

    private func hours(_ ruler: DayRuler, _ now: Date) -> some View {
        let each = ruler.hour >= 24 ? 1 : ruler.hour >= 13 ? 2 : 4, all = ruler.marks()
        return ForEach(Array(all.enumerated()), id: \.element) { index, hour in
            // Not under the line for now.
            if index % each == 0, abs(ruler.y(hour) - ruler.y(now)) > 9 {
                RulerHour(name: Self.name(hour), over: hour < now, theme: model.theme)
                    .frame(width: Self.labels, height: 12, alignment: leading ? .trailing : .leading)
                    .offset(x: x(Self.gap, Self.labels) - (leading ? 2 : -2), y: ruler.y(hour) - 6)
            }
        }
    }

    private func bar(_ block: DayRuler.Block, _ now: Date) -> some View {
        let event = block.event, on = event.start <= now && event.end > now, pointed = model.hovered.contains { $0.id == event.id }
        let each = (Self.bars - CGFloat(block.lanes - 1)) / CGFloat(block.lanes), width = max(each, 2)
        let from = Self.gap + Self.labels + 2 + Self.marks + 3 + CGFloat(block.lane) * (each + 1)
        return RulerEvent(color: event.color, on: on, over: event.end <= now, pointed: pointed, alone: block.lanes == 1, theme: model.theme)
            .frame(width: width, height: max(block.bottom - block.top - 1, 4))
            .offset(x: x(from, width), y: block.top + 0.5)
            .animation(Motion.spring, value: pointed)
            .accessibilityElement()
            .accessibilityLabel("\(event.title), \(Agenda().when(event, now: now, day: .never))")
    }

    @ViewBuilder private var menu: some View {
        Button("Open Calendar") { model.openCalendar(nil) }
        Divider()
        Button(leading ? "Move to the Right Edge" : "Move to the Left Edge") { model.setEdge(leading ? .right : .left) }
        Picker("Opacity", selection: Binding(get: { model.theme.opacity }, set: model.setOpacity)) {
            ForEach(BarMenu.opacities, id: \.self) { Text($0.formatted(.percent)).tag($0) }
        }
        .pickerStyle(.menu).disabled(BarMenu.staysSolid)
        Button("Hide Timeline") { model.setEdge(.off) }
        Button("Settings…") { model.openSettings() }
    }

    /// "9" or "14", as the person's clock counts.
    private static func name(_ date: Date) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        return ClockWords.now.halves ? "\((hour + 11) % 12 + 1)" : "\(hour)"
    }
}

// MARK: The card

struct DayCardView: View {
    static let width: CGFloat = 236

    @ObservedObject var model: DayTimelineModel
    @ObservedObject var clock: ClockModel
    @Environment(\.moment) private var moment

    private let agenda = Agenda()

    var body: some View {
        let theme = model.theme
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 10) {
                if let note = clock.access.note {
                    Label(note.text, systemImage: note.symbol).font(theme.font(11)).foregroundStyle(Color(theme.secondaryText))
                        .fixedSize(horizontal: false, vertical: true)
                    if clock.access == .unasked { PanelButton(title: "Show My Events…", theme: theme) { clock.ask() } }
                    if clock.access == .refused { PanelButton(title: "Calendar Settings…", theme: theme) { clock.openPrivacySettings() } }
                } else {
                    ForEach(model.hovered.prefix(4)) { entry($0, moment ?? context.date) }
                }
            }
        }
        .padding(theme.card.padding)
        .frame(width: Self.width, alignment: .leading)
        .foregroundStyle(Color(theme.text))
        .background(CardBack(theme: theme, leading: model.edge != .right, neck: model.neck))
        .padding(model.edge != .right ? .leading : .trailing, theme.card.reach)
    }

    private func entry(_ event: AgendaEvent, _ now: Date) -> some View {
        HStack(alignment: .top, spacing: 8) {
            CardMark(color: event.color, theme: model.theme)
            VStack(alignment: .leading, spacing: 3) {
                Text(event.title.isEmpty ? "No title" : event.title).font(model.theme.font(model.theme.card.title, .semibold)).lineLimit(2)
                Text([agenda.when(event, now: now, day: .never), distance(event, now)].compactMap { $0 }.joined(separator: " · "))
                    .font(model.theme.font(model.theme.card.line, digits: true)).foregroundStyle(Color(model.theme.secondaryText))
                if let place = event.whereabouts {
                    Text(place).font(model.theme.font(model.theme.card.line)).foregroundStyle(Color(model.theme.secondaryText)).lineLimit(2)
                }
                if let link = event.link, event.end > now {
                    HStack(spacing: 7) {
                        JoinButton(theme: model.theme, link: link) { model.join(link) }
                        Text(link.service).font(model.theme.font(model.theme.card.line)).foregroundStyle(Color(model.theme.secondaryText))
                    }
                    .padding(.top, 3)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func distance(_ event: AgendaEvent, _ now: Date) -> String? {
        switch agenda.distance(event, now: now) {
        case .now: "now"
        case let .soon(minutes): "in \(minutes) min"
        case .later: nil
        }
    }
}

// MARK: Where they go

/// Keeps the ruler at its edge and the card beside the pointer.
@MainActor
final class DayTimeline {
    let model = DayTimelineModel()
    private let clock: ClockModel
    private let ruler: Tile, card = Tile(level: NSWindow.Level.floating.rawValue, clickThrough: nil)
    private var leaving: DispatchWorkItem?

    var theme: Theme {
        get { model.theme }
        set {
            guard newValue != model.theme else { return }
            // The card has another size in the new one.
            if newValue.kit != model.theme.kit || newValue.textLook != model.theme.textLook { leave() }
            model.theme = newValue
        }
    }

    /// The display's UUID; nil or one that isn't connected is the main display.
    var display: String? { didSet { if display != oldValue { place() } } }

    var edge: TimelineEdge = .off {
        didSet {
            guard edge != oldValue else { return }
            if edge != .off { model.edge = edge }
            clock.followsToday(edge != .off, for: "timeline")
            place()
        }
    }

    /// The dock that is up on a display, which the ruler keeps above (docs/DOCK.md).
    var dockRoom: (UInt32) -> DockLayout? = { _ in nil }

    /// The dock came, went or changed.
    func dockMoved() { place() }

    init(clock: ClockModel) {
        self.clock = clock
        // On the desktop: above its icons, below every window.
        ruler = Tile(level: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1, clickThrough: false)
        ruler.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        card.collectionBehavior = ruler.collectionBehavior
        ruler.contentView = PointerView(HostingView(rootView: DayRulerView(model: model, clock: clock))) { [weak self] in self?.pointer($0) }
        model.join = { [weak self] link in
            self?.leave()
            NSWorkspace.shared.open(link.url)
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
    }

    /// The space between the menu bar and the Dock, or ours, a little in from the edge.
    private func place() {
        leave()
        guard edge == .left || edge == .right, let screen = NSScreen.screens.first(where: { $0.uuid == display }) ?? NSScreen.screens.first else { return ruler.hide() }
        let room = Dock.clear(Geometry.global(screen.visibleFrame), of: dockRoom(Geometry.id(of: screen))).insetBy(dx: 6, dy: 8)
        let x = edge == .left ? room.minX : room.maxX - DayRulerView.width
        ruler.move(to: CGRect(x: x, y: room.minY, width: DayRulerView.width, height: room.height), animated: ruler.isVisible)
        ruler.show()
    }

    /// The pointer moved on the ruler, to so far from its top, or left it.
    private func pointer(_ y: CGFloat?) {
        guard let y else { return leaveSoon() }
        leaving?.cancel()
        let now = Date(), (top, day, events) = DayRulerView.read(clock, now: now, height: ruler.target.height)
        let whole = events.filter(\.allDay)
        let found = y < top - 4 && !whole.isEmpty ? whole : DayRuler.hit(day.blocks(events), at: y - top).map(\.event)
        if model.pointer == nil { withAnimation(Motion.spring) { model.pointer = y - top } } else { model.pointer = y - top }
        let same = model.hovered == found && card.isVisible
        if !same { model.hovered = found }
        guard !found.isEmpty || clock.access != .allowed else {
            card.hide()
            return hold(nil)
        }
        let middle = found.isEmpty ? y : y < top - 4 ? 14 : top + (day.y(found[0].start) + day.y(found[0].end)) / 2
        show(around: ruler.target.minY + min(max(middle, y - 40), y + 40), same: same)
    }

    /// `same`: the card already shows these events and only has to follow the pointer.
    private func show(around y: CGFloat, same: Bool) {
        let host = same ? nil : HostingView(rootView: DayCardView(model: model, clock: clock))
        let height = (host?.fittingSize.height ?? card.target.height).rounded(.up), rail = ruler.target, sizes = model.theme.card
        host?.sizingOptions = []
        let x = edge == .left ? rail.maxX + sizes.away - sizes.reach : rail.minX - sizes.away - DayCardView.width
        let (top, neck) = sizes.reach > 0 ? Neck.place(at: y, height: height, rail: rail.minY ... rail.maxY, round: sizes.ends)
            : (min(max(y - height / 2, rail.minY), rail.maxY - height).rounded(), Neck(at: 0))
        let frame = CGRect(x: x, y: top, width: DayCardView.width + sizes.reach, height: height)
        if let host {
            card.contentView = PointerView(host) { [weak self] inside in if inside == nil { self?.leaveSoon() } else { self?.leaving?.cancel() } }
        }
        if model.neck != neck { model.neck = neck }
        hold(sizes.reach > 0 ? top + neck.at - rail.minY : nil)
        card.move(to: frame, animated: card.isVisible)
        card.show()
    }

    private func hold(_ y: CGFloat?) {
        guard model.holds != y else { return }
        if model.holds == nil || y == nil { withAnimation(Motion.spring) { model.holds = y } } else { model.holds = y }
    }

    /// Time to get from the ruler to the card.
    private func leaveSoon() {
        leaving?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.leave() } }
        leaving = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func leave() {
        leaving?.cancel()
        card.hide()
        card.contentView = nil
        hold(nil)
        guard model.pointer != nil || !model.hovered.isEmpty else { return }
        withAnimation(Motion.spring) {
            model.pointer = nil
            model.hovered = []
        }
    }
}

/// Says where the pointer is on a view, from its top, also while another app is in front.
private final class PointerView: NSView {
    private let moved: (CGFloat?) -> Void

    init(_ content: NSView, moved: @escaping (CGFloat?) -> Void) {
        self.moved = moved
        super.init(frame: content.frame)
        content.autoresizingMask = [.width, .height]
        content.frame = bounds
        addSubview(content)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override func mouseEntered(with event: NSEvent) { tell(event) }
    override func mouseMoved(with event: NSEvent) { tell(event) }
    override func mouseExited(with event: NSEvent) { moved(nil) }
    private func tell(_ event: NSEvent) { moved(bounds.height - convert(event.locationInWindow, from: nil).y) }
}

extension NSScreen {
    /// What stays the same for a display from one connection to the next.
    var uuid: String {
        CGDisplayCreateUUIDFromDisplayID(Geometry.id(of: self)).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String } ?? ""
    }
}
