// The Timeline widget (docs/TIMELINE.md): today as a ruler down an edge of the screen, on the desktop
// under every window, and a card beside it for what the pointer is on.

import AppKit
import BarModel
import Engine
import SwiftUI

enum TimelineEdge: String, CaseIterable {
    case off, left, right
}

/// What the ruler and its card show.
final class DayTimelineModel: ObservableObject {
    @Published var theme = Theme.classic
    @Published var edge = TimelineEdge.left
    /// How solid the ruler is. The desktop shows through anything less than one.
    @Published var opacity = DayTimelineModel.usualOpacity
    /// Enough that the hours read on a light wallpaper too.
    static let usualOpacity = 0.4
    /// How far down the ruler the pointer is, while it is on it or on the card.
    @Published var pointer: CGFloat?
    /// The events under the pointer.
    @Published var hovered: [AgendaEvent] = []
    var openCalendar: () -> Void = {}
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
    /// Another moment than now, for pictures.
    var at: Date?
    /// System Settings › Accessibility › Reduce transparency.
    @Environment(\.accessibilityReduceTransparency) private var solid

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
                let now = at ?? context.date, (top, ruler, events) = Self.read(clock, now: now, height: proxy.size.height)
                ZStack(alignment: .topLeading) {
                    days(events.filter(\.allDay))
                    ZStack(alignment: .topLeading) {
                        marks(ruler, now)
                        hours(ruler, now)
                        ForEach(ruler.blocks(events)) { bar($0, now) }
                        line(now).offset(y: ruler.y(now) - 5)
                    }
                    .offset(y: top)
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            }
        }
        .background(Island(theme: theme, radius: 14, opacity: solid ? 1 : model.opacity))
        .contentShape(Rectangle())
        .onTapGesture { model.openCalendar() }
        .contextMenu { menu }
        .animation(Motion.spring, value: clock.today)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Today’s timeline")
    }

    private var leading: Bool { model.edge != .right }
    private var glass: Bool { model.opacity < 1 && !solid }
    /// The clearer the ruler, the darker the shadow its hours and marks stand out by.
    private var shade: Color { .black.opacity(glass ? 0.8 - 0.6 * model.opacity : 0) }

    /// A place across the ruler, counted from the screen's edge inwards.
    private func x(_ from: CGFloat, _ width: CGFloat) -> CGFloat { leading ? from : Self.width - from - width }

    private func days(_ events: [AgendaEvent]) -> some View {
        HStack(spacing: 3) {
            ForEach(events.prefix(4)) { Circle().fill(Color($0.color)).frame(width: 6, height: 6) }
        }
        .frame(width: Self.width, height: 6).offset(y: 11)
    }

    private func marks(_ ruler: DayRuler, _ now: Date) -> some View {
        let quarters = ruler.hour >= 28, shape = Marks(
            places: ruler.marks(quarters: quarters).enumerated().map { (y: ruler.y($1), long: quarters ? $0 % 4 == 0 ? 2 : $0 % 4 == 2 ? 1 : 0 : 2) },
            leading: leading, pointer: model.pointer ?? ruler.height / 2, strength: model.pointer == nil ? 0 : 1
        )
        return shape.stroke(Color(glass ? model.theme.text : model.theme.secondaryText).opacity(0.75), style: StrokeStyle(lineWidth: 1, lineCap: .round))
            .overlay(shape.stroke(Neon.sweep(model.theme), style: StrokeStyle(lineWidth: 1.5, lineCap: .round)).mask(alignment: .top) {
                // The theme's light goes along with the pointer.
                RadialGradient(colors: [.black, .clear], center: .center, startRadius: 0, endRadius: 44)
                    .frame(width: 88, height: 88).offset(y: (model.pointer ?? 0) - 44).opacity(model.pointer == nil ? 0 : 1)
            })
            .shadow(color: shade, radius: 1)
            .frame(width: Self.marks, height: ruler.height)
            .offset(x: x(Self.gap + Self.labels + 2, Self.marks))
            .animation(Motion.spring, value: model.pointer == nil)
    }

    private func hours(_ ruler: DayRuler, _ now: Date) -> some View {
        let each = ruler.hour >= 24 ? 1 : ruler.hour >= 13 ? 2 : 4, all = ruler.marks()
        return ForEach(Array(all.enumerated()), id: \.element) { index, hour in
            // Not under the line for now.
            if index % each == 0, abs(ruler.y(hour) - ruler.y(now)) > 9 {
                Text(Self.name(hour)).font(.system(size: 10, weight: .medium, design: .rounded).monospacedDigit())
                    .foregroundStyle(Color(glass ? model.theme.text : model.theme.secondaryText)).opacity(hour < now ? (glass ? 0.7 : 0.55) : 1)
                    .shadow(color: shade, radius: 1.5)
                    .frame(width: Self.labels, height: 12, alignment: leading ? .trailing : .leading)
                    .offset(x: x(Self.gap, Self.labels) - (leading ? 2 : -2), y: ruler.y(hour) - 6)
            }
        }
    }

    private func bar(_ block: DayRuler.Block, _ now: Date) -> some View {
        let event = block.event, on = event.start <= now && event.end > now, pointed = model.hovered.contains { $0.id == event.id }
        let each = (Self.bars - CGFloat(block.lanes - 1)) / CGFloat(block.lanes), width = max(each, 2)
        let from = Self.gap + Self.labels + 2 + Self.marks + 3 + CGFloat(block.lane) * (each + 1)
        return Capsule().fill(Color(event.color))
            .frame(width: width, height: max(block.bottom - block.top - 1, 4))
            .scaleEffect(x: pointed && block.lanes == 1 ? 1.25 : 1)
            .shadow(color: Color(event.color).opacity(on || pointed ? 0.95 : 0), radius: 5)
            .opacity(event.end <= now && !pointed ? 0.35 : 1)
            .offset(x: x(from, width), y: block.top + 0.5)
            .animation(Motion.spring, value: pointed)
            .accessibilityElement()
            .accessibilityLabel("\(event.title), \(Agenda().when(event, now: now, withDay: false))")
    }

    private func line(_ now: Date) -> some View {
        let dot: CGFloat = 7
        return ZStack(alignment: leading ? .trailing : .leading) {
            Capsule().fill(Neon.sweep(model.theme)).frame(height: 2)
            Circle().fill(Color(model.theme.text)).frame(width: dot, height: dot)
        }
        .frame(width: Self.width - 8, height: 10)
        .shadow(color: Color(model.theme.glow[1]).opacity(0.9), radius: 4)
        .offset(x: 4)
        .allowsHitTesting(false)
    }

    @ViewBuilder private var menu: some View {
        Button("Open Calendar") { model.openCalendar() }
        Divider()
        Button(leading ? "Move to the Right Edge" : "Move to the Left Edge") { model.setEdge(leading ? .right : .left) }
        Picker("Opacity", selection: Binding(get: { model.opacity }, set: model.setOpacity)) {
            ForEach([1, 0.8, 0.6, 0.4, 0.2, 0], id: \.self) { Text($0.formatted(.percent)).tag($0) }
        }
        .pickerStyle(.menu)
        Button("Hide Timeline") { model.setEdge(.off) }
        Button("Settings…") { model.openSettings() }
    }

    /// "9" or "14", as the person's clock counts.
    private static func name(_ date: Date) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        return half ? "\((hour + 11) % 12 + 1)" : "\(hour)"
    }

    private static let half = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current)?.contains("a") == true
}

/// The ruler's marks, longer near the pointer. One shape, so that it moves as one.
private struct Marks: Shape {
    var places: [(y: CGFloat, long: Int)]
    var leading: Bool
    var pointer: CGFloat
    var strength: CGFloat

    var animatableData: CGFloat {
        get { strength }
        set { strength = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path { path in
            for place in places {
                let length = [2.5, 4.5, 7][place.long] + 6 * DayRuler.swell(place.y - pointer) * strength
                path.move(to: CGPoint(x: leading ? rect.maxX : rect.minX, y: place.y))
                path.addLine(to: CGPoint(x: leading ? rect.maxX - length : rect.minX + length, y: place.y))
            }
        }
    }
}

// MARK: The card

struct DayCardView: View {
    static let width: CGFloat = 236

    @ObservedObject var model: DayTimelineModel
    @ObservedObject var clock: ClockModel
    var at: Date?

    private let agenda = Agenda()

    var body: some View {
        let theme = model.theme
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 10) {
                if let note = clock.access.note {
                    Label(note.text, systemImage: note.symbol).font(.system(size: 11)).foregroundStyle(Color(theme.secondaryText))
                        .fixedSize(horizontal: false, vertical: true)
                    if clock.access == .unasked { PanelButton(title: "Show My Events…", theme: theme) { clock.ask() } }
                    if clock.access == .refused { PanelButton(title: "Calendar Settings…", theme: theme) { clock.openPrivacySettings() } }
                } else {
                    ForEach(model.hovered.prefix(4)) { entry($0, at ?? context.date) }
                }
            }
        }
        .padding(12)
        .frame(width: Self.width, alignment: .leading)
        .foregroundStyle(Color(theme.text))
        .background {
            let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
            ZStack {
                shape.fill(Color(theme.panelFill))
                shape.strokeBorder(Neon.sweep(theme), lineWidth: 4).blur(radius: 6).opacity(0.6)
                shape.strokeBorder(Neon.sweep(theme), lineWidth: 1.2)
            }
            .clipShape(shape)
        }
    }

    private func entry(_ event: AgendaEvent, _ now: Date) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Capsule().fill(Color(event.color)).frame(width: 3)
            VStack(alignment: .leading, spacing: 3) {
                Text(event.title.isEmpty ? "No title" : event.title).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                Text([agenda.when(event, now: now, withDay: false), distance(event, now)].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 11).monospacedDigit()).foregroundStyle(Color(model.theme.secondaryText))
                if let place = event.whereabouts {
                    Text(place).font(.system(size: 11)).foregroundStyle(Color(model.theme.secondaryText)).lineLimit(2)
                }
                if let link = event.link, event.end > now {
                    HStack(spacing: 7) {
                        JoinButton(theme: model.theme, link: link) { model.join(link) }
                        Text(link.service).font(.system(size: 11)).foregroundStyle(Color(model.theme.secondaryText))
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

/// Opens an event's video call.
struct JoinButton: View {
    var theme: Theme
    var link: MeetingLink
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Join", systemImage: "video.fill").font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(Color(theme.glow[1].ink))
                .padding(.horizontal, 9).frame(height: 20)
                .background(Capsule().fill(Neon.sweep(theme)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Join with \(link.service)")
    }
}

// MARK: Where they go

/// Keeps the ruler at its edge and the card beside the pointer.
@MainActor
final class DayTimeline {
    let model = DayTimelineModel()
    private let clock: ClockModel
    private let ruler: Tile, card = Tile(level: NSWindow.Level.floating.rawValue, clickThrough: false)
    private var leaving: DispatchWorkItem?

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

    /// The space between the menu bar and the Dock, a little in from the edge.
    private func place() {
        leave()
        guard edge != .off, let screen = NSScreen.screens.first(where: { $0.uuid == display }) ?? NSScreen.screens.first else { return ruler.hide() }
        let room = Geometry.global(screen.visibleFrame).insetBy(dx: 6, dy: 8)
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
        if model.hovered != found { model.hovered = found }
        guard !found.isEmpty || clock.access != .allowed else { return card.hide() }
        let middle = found.isEmpty ? y : y < top - 4 ? 14 : top + (day.y(found[0].start) + day.y(found[0].end)) / 2
        show(around: ruler.target.minY + min(max(middle, y - 40), y + 40))
    }

    private func show(around y: CGFloat) {
        let host = HostingView(rootView: DayCardView(model: model, clock: clock))
        let height = host.fittingSize.height, rail = ruler.target
        host.sizingOptions = []
        let x = edge == .left ? rail.maxX + 8 : rail.minX - 8 - DayCardView.width
        let frame = CGRect(x: x, y: min(max(y - height / 2, rail.minY), rail.maxY - height).rounded(), width: DayCardView.width, height: height.rounded(.up))
        if card.contentView == nil || card.target.size != frame.size || !card.isVisible {
            card.contentView = PointerView(host) { [weak self] inside in if inside == nil { self?.leaveSoon() } else { self?.leaving?.cancel() } }
        }
        card.move(to: frame, animated: card.isVisible)
        card.show()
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
