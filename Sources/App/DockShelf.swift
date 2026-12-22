// Widgets at the dock (docs/DOCK.md, "Widgets at the dock"): the desktops and the song each in a capsule of their own beside
// it, at its height, and today as a tube beneath the whole row. `Dock.row` says where; this draws them, a window each, which
// slide away with the dock.

import AppKit
import BarModel
import Engine
import SwiftUI

/// How the pieces of one display are drawn, from the dock's own measures.
final class ShelfLook: ObservableObject {
    @Published var theme = Theme.classic
    /// The dock's icons.
    @Published var icon: CGFloat = Dock.startSize
    @Published var smallDesktops = false
    @Published var smallMusic = false
    /// Slid down out of the windows, by their height.
    @Published var hidden = false
}

@MainActor
final class DockShelf {
    var music: MusicModel?
    var widgets: WidgetCenter?
    var timeline: (model: DayTimelineModel, clock: ClockModel)?
    /// The song was clicked: its player opens above this capsule.
    var onMusic: (CGRect, DisplayInfo) -> Void = { _, _ in }
    /// The song's capsule moved, with the player perhaps open above it.
    var onMusicMoved: (CGRect, DisplayInfo) -> Void = { _, _ in }
    var onWorkspaces: (WorkspacesAction) -> Void = { _ in }
    /// A display's row was placed: a widget's card may hang from another place.
    var onPlaced: () -> Void = {}

    private final class Pieces {
        let look = ShelfLook()
        let desktops = WorkspacesModel(), tray = TrayModel()
        var tiles: [ShelfWidget: Tile] = [:]
        var tube: Tile?
        var row: DockRow?
        var display = DisplayInfo(id: 0, frame: .zero, barHeight: 0)
    }

    private var displays: [UInt32: Pieces] = [:]
    private let card = Tile(level: NSWindow.Level.floating.rawValue, clickThrough: true)
    private var hovered: (display: UInt32, x: CGFloat)?

    /// Where the song's capsule is, for its player.
    var musicPlace: (CGRect, DisplayInfo)? {
        for pieces in displays.values {
            if let frame = pieces.row?.pieces.first(where: { $0.widget == .music })?.frame { return (frame, pieces.display) }
        }
        return nil
    }

    func place(_ display: DisplayInfo, row: DockRow, theme: Theme, desktops: [DesktopTile], shown: Bool) {
        let pieces = displays[display.id] ?? Pieces()
        displays[display.id] = pieces
        pieces.display = display
        pieces.row = row
        let look = pieces.look
        if look.theme != theme { look.theme = theme }
        if look.icon != row.dock.icon { look.icon = row.dock.icon }
        let small = { (widget: ShelfWidget) in row.pieces.first { $0.widget.kind == widget.kind }?.small ?? false }
        if look.smallDesktops != small(.desktops(0)) { look.smallDesktops = small(.desktops(0)) }
        if look.smallMusic != small(.music) { look.smallMusic = small(.music) }
        pieces.desktops.apply(desktops, theme: theme, width: .infinity)
        pieces.desktops.act = { [weak self] in self?.onWorkspaces($0) }
        if !shown, !look.hidden { look.hidden = true }

        var kept: Set<ShelfWidget> = []
        for piece in row.pieces {
            let key = piece.widget.kind
            if case let .tray(tiles) = piece.widget, tiles != pieces.tray.tiles { withAnimation(Motion.spring) { pieces.tray.tiles = tiles } }
            kept.insert(key)
            let tile = pieces.tiles[key] ?? make(key, pieces, display.id)
            pieces.tiles[key] = tile
            tile.move(to: CGRect(x: piece.frame.minX, y: piece.frame.minY, width: piece.frame.width, height: display.frame.maxY - piece.frame.minY), animated: tile.isVisible)
            tile.show()
            if piece.widget == .music { onMusicMoved(piece.frame, display) }
        }
        for (key, tile) in pieces.tiles where !kept.contains(key) {
            tile.hide()
            pieces.tiles[key] = nil
        }
        if let tube = row.tube, let timeline {
            let tile = pieces.tube ?? {
                let tile = Tile(level: Tile.dock, clickThrough: nil)
                let host = HostingView(rootView: ShelfTubeView(model: timeline.model, clock: timeline.clock, look: look))
                tile.contentView = ShelfPointer(host) { [weak self] x in self?.pointed(x, on: display.id) }
                return tile
            }()
            pieces.tube = tile
            tile.move(to: CGRect(x: tube.minX, y: tube.minY, width: tube.width, height: display.frame.maxY - tube.minY), animated: tile.isVisible)
            tile.show()
        } else {
            pieces.tube?.hide()
            pieces.tube = nil
            if hovered?.display == display.id { pointed(nil, on: display.id) }
        }
        onPlaced()
    }

    private func make(_ widget: ShelfWidget, _ pieces: Pieces, _ id: UInt32) -> Tile {
        let tile = Tile(level: Tile.dock, clickThrough: nil)
        switch widget {
        case .desktops:
            tile.fill { [look = pieces.look, model = pieces.desktops] in ShelfDesktopsView(model: model, look: look) }
        case .music:
            guard let music else { break }
            tile.fill { [look = pieces.look, weak self] in
                ShelfMusicView(model: music, look: look) {
                    guard let self, let (frame, display) = self.musicPlace else { return }
                    self.onMusic(frame, display)
                }
            }
        case .tray:
            guard let widgets else { break }
            tile.fill { [look = pieces.look, model = pieces.tray] in ShelfTrayView(model: model, center: widgets, look: look, display: id) }
        }
        return tile
    }

    /// Where a widget's card opens: over its tile, while that has room and the dock is up.
    func anchor(_ kind: WidgetKind, on id: UInt32) -> DockAnchor? {
        guard let pieces = displays[id], let row = pieces.row else { return nil }
        for piece in row.pieces {
            guard case let .tray(tiles) = piece.widget, let index = tiles.firstIndex(where: { $0.kind == kind }) else { continue }
            return DockAnchor(display: pieces.display, layout: row.dock, x: piece.frame.minX + Tray.frames(tiles, icon: row.dock.icon)[index].midX, gap: 10)
        }
        return nil
    }

    /// Up or down with the dock.
    func show(_ shown: Bool, on id: UInt32, animated: Bool) {
        guard let look = displays[id]?.look, look.hidden == shown else { return }
        if !shown, hovered?.display == id { pointed(nil, on: id) }
        var transaction = Transaction(animation: animated ? Motion.spring : nil)
        transaction.disablesAnimations = !animated
        withTransaction(transaction) { look.hidden = !shown }
    }

    func update(desktops: [DesktopTile], on id: UInt32) {
        guard let pieces = displays[id] else { return }
        pieces.desktops.apply(desktops, theme: pieces.look.theme, width: .infinity)
    }

    func remove(_ id: UInt32) {
        guard let pieces = displays.removeValue(forKey: id) else { return }
        pieces.tiles.values.forEach { $0.hide() }
        pieces.tube?.hide()
        if hovered?.display == id { pointed(nil, on: id) }
    }

    func removeAll() { displays.keys.forEach(remove) }

    // MARK: Today's card

    /// The pointer on the tube, so far from its left, or gone.
    private func pointed(_ x: CGFloat?, on id: UInt32) {
        guard let timeline, let x, let pieces = displays[id], let tube = pieces.row?.tube, !pieces.look.hidden else {
            hovered = nil
            card.hide()
            if timeline?.model.hovered.isEmpty == false { timeline?.model.hovered = [] }
            return
        }
        hovered = (id, x)
        let now = Date(), events = Agenda().events(on: now, timeline.clock.today)
        let ruler = DayRuler(events, now: now, height: tube.width - 2 * ShelfTubeView.ends)
        let found = DayRuler.hit(ruler.blocks(events.filter { !$0.allDay }), at: x - ShelfTubeView.ends).map(\.event)
        if timeline.model.hovered != found { timeline.model.hovered = found }
        guard !found.isEmpty else { return card.hide() }
        let host = HostingView(rootView: ShelfCard(model: timeline.model, theme: pieces.look.theme))
        let size = host.fittingSize
        host.sizingOptions = []
        card.contentView = host
        let top = (pieces.row?.span.minY ?? tube.minY) - 10 - size.height
        let left = min(max(tube.minX + x - size.width / 2, pieces.display.frame.minX + 6), pieces.display.frame.maxX - size.width - 6)
        card.move(to: CGRect(x: left.rounded(), y: top.rounded(), width: size.width.rounded(.up), height: size.height.rounded(.up)), animated: false)
        card.show()
    }
}

extension ShelfWidget {
    /// The same widget whatever its count.
    var kind: ShelfWidget {
        switch self {
        case .desktops: .desktops(0)
        case .music: .music
        case .tray: .tray([])
        }
    }
}

/// Says where the pointer is across a view, also while another app is in front.
private final class ShelfPointer: NSView {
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
    private func tell(_ event: NSEvent) { moved(convert(event.locationInWindow, from: nil).x) }
}

// MARK: The pieces

/// A capsule as the dock's, as high, slid down with it.
struct ShelfCapsule<Content: View>: View {
    @ObservedObject var look: ShelfLook
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in
            let height = look.icon * (1 + 5 / 12), measures = look.theme.dock(icon: look.icon, height: height)
            content
                .frame(width: proxy.size.width, height: height)
                .background(Island(theme: look.theme, radius: measures.radius, glass: true))
                .offset(y: look.hidden ? proxy.size.height : 0)
        }
    }
}

struct ShelfDesktopsView: View {
    @ObservedObject var model: WorkspacesModel
    @ObservedObject var look: ShelfLook

    var body: some View {
        let s = look.icon, small = look.smallDesktops, theme = look.theme
        ShelfCapsule(look: look) {
            HStack(spacing: s / 6) {
                ForEach(model.tiles) { tile in
                    let lit = tile.id == model.lit
                    Button { model.go(to: tile.id) } label: {
                        ZStack {
                            if lit {
                                RoundedRectangle(cornerRadius: small ? s / 4 : s / 4, style: .continuous).fill(theme.pour).opacity(0.3)
                                RoundedRectangle(cornerRadius: s / 4, style: .continuous).strokeBorder(theme.pour, lineWidth: 2)
                            } else {
                                RoundedRectangle(cornerRadius: s / 4, style: .continuous).fill(Color(theme.text).opacity(0.07))
                            }
                            if small {
                                Circle().fill(Color(lit ? theme.text : theme.secondaryText)).frame(width: s / 8, height: s / 8)
                            } else if tile.apps.isEmpty {
                                Circle().fill(Color(lit ? theme.text : theme.secondaryText)).frame(width: 5, height: 5)
                            } else {
                                // Larger the fewer there are: one alone at half the tile.
                                let side = s * [0.55, 0.45, 0.32][min(tile.apps.count, 3) - 1]
                                HStack(spacing: 3) {
                                    ForEach(tile.apps.prefix(3), id: \.self) { app in
                                        Image(nsImage: AppIcons.icon(app)).resizable().frame(width: side, height: side)
                                    }
                                }
                            }
                        }
                        .frame(width: small ? s / 2 : s * 7 / 6, height: small ? s / 2 : s)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tile.desktop.number.map { "Desktop \($0)" } ?? "Full-screen app")
                    .accessibilityAddTraits(lit ? .isSelected : [])
                }
            }
            .animation(Motion.spring, value: model.lit)
            .contextMenu {
                Button("Mission Control") { model.act(.missionControl) }
                Divider()
                Button("Settings…") { model.act(.settings) }
            }
        }
    }
}

struct ShelfMusicView: View {
    @ObservedObject var model: MusicModel
    @ObservedObject var look: ShelfLook
    var open: () -> Void

    var body: some View {
        let s = look.icon, theme = look.theme
        ShelfCapsule(look: look) {
            if look.smallMusic {
                Button(action: open) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        MusicCover(image: model.cover, theme: theme, size: s * 0.8)
                            .padding(s * 0.1)
                            .overlay {
                                RoundedRectangle(cornerRadius: s / 4, style: .continuous)
                                    .trim(from: 0, to: model.playback.fraction(now: context.date))
                                    .stroke(theme.pour, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            }
                    }
                }
                .buttonStyle(.plain)
                .help(model.playback.song.map { "\($0.title), \($0.artist)" } ?? "YouTube Music")
                .accessibilityLabel("YouTube Music")
            } else {
                HStack(spacing: s * 5 / 24) {
                    Button(action: open) {
                        HStack(spacing: s * 5 / 24) {
                            MusicCover(image: model.cover, theme: theme, size: s)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(model.line ?? "YouTube Music").font(theme.font(13, .bold)).lineLimit(1)
                                Text(model.trouble?.advice ?? model.playback.song?.artist ?? "").font(theme.font(11)).foregroundStyle(Color(theme.secondaryText)).lineLimit(1)
                                TimelineView(.periodic(from: .now, by: 1)) { context in
                                    GeometryReader { proxy in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color(theme.text).opacity(0.16))
                                            Capsule().fill(theme.pour).frame(width: proxy.size.width * model.playback.fraction(now: context.date))
                                        }
                                    }
                                    .frame(height: 3)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("YouTube Music")
                    .accessibilityValue(model.line ?? "")
                    HStack(spacing: 2) {
                        button(model.loading ? "ellipsis" : model.playback.playing ? "pause.fill" : "play.fill", model.playback.playing ? "Pause" : "Play", .toggle)
                        button("forward.fill", "Next song", .next)
                    }
                }
                .padding(.horizontal, s * 5 / 24)
            }
        }
        .foregroundStyle(Color(theme.text))
        .contextMenu {
            Button("Open Player") { if !model.browsing { open() } }
            Divider()
            Button("Settings…") { model.act(.settings) }
        }
    }

    private func button(_ symbol: String, _ name: String, _ action: MusicAction) -> some View {
        Button { model.act(action) } label: {
            Image(systemName: symbol).font(.system(size: 13)).frame(width: 26, height: look.icon).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }
}

/// Today across the screen: the hours, the events, and what is left of the day as liquid, from now on.
struct ShelfTubeView: View {
    /// Kept free at either end, for the round ends.
    static let ends: CGFloat = 14

    @ObservedObject var model: DayTimelineModel
    @ObservedObject var clock: ClockModel
    @ObservedObject var look: ShelfLook
    @Environment(\.moment) private var moment

    var body: some View {
        let theme = look.theme, height = Dock.tube.height
        GeometryReader { proxy in
            TimelineView(.everyMinute) { context in
                let now = moment ?? context.date, events = Agenda().events(on: now, clock.today)
                let ruler = DayRuler(events, now: now, height: proxy.size.width - 2 * Self.ends), x = { Self.ends + ruler.y($0) }
                ZStack(alignment: .topLeading) {
                    Island(theme: theme, radius: height / 2, glass: true)
                    Rectangle().fill(theme.pour).opacity(0.35)
                        .frame(width: max(proxy.size.width - x(now), 0)).offset(x: x(now))
                    let each = ruler.hour >= 60 ? 1 : 2
                    ForEach(Array(ruler.marks().enumerated()), id: \.element) { index, hour in
                        if index % each == 0, abs(x(hour) - x(now)) > 14 {
                            Text(Self.name(hour)).font(theme.font(10, .semibold, digits: true))
                                .foregroundStyle(Color(hour < now ? theme.secondaryText : theme.text))
                                .fixedSize().position(x: x(hour), y: 10)
                        }
                    }
                    ForEach(ruler.blocks(events.filter { !$0.allDay })) { block in
                        // In a band under the hours.
                        let lane = 8 / CGFloat(block.lanes), pointed = model.hovered.contains { $0.id == block.event.id }
                        RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color(block.event.color))
                            .opacity(block.event.end <= now ? 0.45 : pointed ? 1 : 0.85)
                            .frame(width: max(block.bottom - block.top - 1, 4), height: max(lane - 1, 2))
                            .offset(x: Self.ends + block.top, y: 18 + CGFloat(block.lane) * lane)
                            .accessibilityElement()
                            .accessibilityLabel(block.event.title)
                    }
                    Capsule().fill(Color(theme.text)).frame(width: 3, height: height - 6).offset(x: x(now) - 1.5, y: 3)
                }
                .frame(width: proxy.size.width, height: height)
                .clipShape(Capsule())
            }
            .offset(y: look.hidden ? proxy.size.height : 0)
        }
        .contentShape(Rectangle())
        .onTapGesture { model.openCalendar(model.hovered.first) }
        .contextMenu {
            Button("Open Calendar") { model.openCalendar(nil) }
            Button("Settings…") { model.openSettings() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Today’s timeline")
    }

    private static func name(_ date: Date) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        return ClockWords.now.halves ? "\((hour + 11) % 12 + 1)" : "\(hour)"
    }
}

/// What the pointer is on in the tube, above the row.
private struct ShelfCard: View {
    @ObservedObject var model: DayTimelineModel
    var theme: Theme

    var body: some View {
        let now = Date()
        VStack(alignment: .leading, spacing: 8) {
            ForEach(model.hovered.prefix(4)) { event in
                HStack(alignment: .top, spacing: 8) {
                    CardMark(color: event.color, theme: theme)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(event.title.isEmpty ? "No title" : event.title).font(theme.font(theme.card.title, .semibold)).lineLimit(2)
                        Text(Agenda().when(event, now: now, day: .never)).font(theme.font(theme.card.line, digits: true)).foregroundStyle(Color(theme.secondaryText))
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(theme.card.padding)
        .frame(width: DayCardView.width, alignment: .leading)
        .foregroundStyle(Color(theme.text))
        .background(PanelBack(theme: theme))
    }
}
