// Our windows on each display's bar (docs/ENGINE.md 4.2): a backdrop behind the real items,
// the status pill over Battery, Control Center and Clock, the cover over the app menus with
// its "⋯" button (4.7), covers over hidden items with the reveal bar below (stage 2c, 2d),
// and the first widget where nothing blocks it (2e). Hidden while the bar is away (auto-hide,
// research 006 A) or Mission Control is open (005 G), and moved with the bar while it slides.

import AppKit
import BarModel
import Engine
import SwiftUI

/// A title of the front app's menus that is highlighted under the cover (007 H).
struct MenuHighlight: Equatable {
    /// Nil for the Apple menu.
    var title: String?
    /// Global, top-left origin.
    var frame: CGRect
    var bold: Bool
}

final class Surface {
    var onAction: (PillAction, BarSnapshot) -> Void = { _, _ in }
    /// The "⋯" button was clicked on a bar.
    var onMenus: (BarSnapshot, MenusCover) -> Void = { _, _ in }
    /// The Apple logo (0) or a title was clicked on a bar.
    var onTitle: (BarSnapshot, Int) -> Void = { _, _ in }
    /// A cover over hidden items was clicked while the reveal bar was closed there.
    var onReveal: (BarSnapshot, HiddenRun) -> Void = { _, _ in }

    /// What the person wants hidden (2b).
    var wishes = Wishes() {
        didSet {
            guard wishes != oldValue else { return }
            layout(animated: true)
        }
    }

    /// The YouTube Music pill (docs/MUSIC.md), while that is how the person wants it.
    var music: MusicModel?
    /// The widgets of docs/WIDGETS.md, those that are on the bar.
    var widgets: WidgetCenter?
    var strip: [WidgetStrip.Part] = [] { didSet { if strip != oldValue { layout(animated: true) } } }
    /// They may have another place.
    var onWidgetsMoved: () -> Void = {}

    /// Where one of them is, for its card.
    func widgetFrame(_ kind: WidgetKind, on display: UInt32) -> WidgetSpot? {
        guard let bar = bars[display], let rect = bar.stripFrame, let info = bar.snapshot?.display,
              let span = WidgetStrip.span(of: kind, strip, in: rect.width) else { return nil }
        return .bar(CGRect(x: rect.minX + span.lowerBound, y: rect.minY, width: span.upperBound - span.lowerBound, height: rect.height), info)
    }

    /// The pill was clicked on a bar: the song, or anything in its menu.
    var onMusic: (BarSnapshot, CGRect) -> Void = { _, _ in }

    /// The pill has a new place on a bar.
    var onMusicMoved: (BarSnapshot, CGRect) -> Void = { _, _ in }

    /// The music pill's song or look changed.
    func musicChanged() { layout(animated: true) }

    /// Where the music panel opens from: the music pill, or the status pill when that has no room.
    func musicAnchor(on display: UInt32) -> CGRect? {
        guard let bar = bars[display] else { return nil }
        return bar.musicFrame ?? bar.pillFrame
    }

    /// Something was chosen in the Workspaces widget (docs/WORKSPACES.md).
    var onWorkspaces: (WorkspacesAction) -> Void = { _ in }
    private var desktops: [DesktopTile] = []

    /// The desktops to show, or none while the widget is off.
    func update(desktops: [DesktopTile]) {
        guard desktops != self.desktops else { return }
        self.desktops = desktops
        layout(animated: true)
    }

    /// Shows the lights widget even while no microphone or camera is in use, to try it.
    var alwaysShowLights = false

    /// How many of the app's titles are drawn before the "⋯" button, or all the real ones.
    var menus = AppMenus.first {
        didSet {
            guard menus != oldValue else { return }
            for bar in bars.values { bar.memory.homes = .init() }
            layout(animated: true)
        }
    }

    var theme: Theme {
        didSet {
            guard theme != oldValue else { return }
            panel.close()
            for bar in bars.values { bar.memory.homes = .init() }
            layout(animated: true)
        }
    }

    private final class Bar {
        let backdrop = Tile(level: 24, clickThrough: true)
        let backdropModel = BackdropModel()
        let pill = Tile(level: 26, clickThrough: false)
        let pillModel = PillModel()
        /// Covers sit above the bar (24) but below what other apps float over it, which has
        /// been seen at 26, and at 25 itself: a cover may hide the bar's own titles and items, nothing else.
        let cover = Tile(level: Tile.covers, clickThrough: false)
        let coverModel = CoverModel()
        /// One cover per run of hidden items, reused in order.
        var hidden: [(tile: Tile, model: HiddenCoverModel)] = []
        var runs: [HiddenRun] = []
        /// The lights widget, above the covers: it may sit on the plain-bar menus cover.
        let widget = Tile(level: 26, clickThrough: true)
        let lightsModel = LightsModel()
        let desktops = Tile(level: 26, clickThrough: false)
        let desktopsModel = WorkspacesModel()
        let music = Tile(level: 26, clickThrough: false)
        let musicSeat = SeatModel()
        var musicFrame: CGRect?
        let strip = Tile(level: 26, clickThrough: false)
        let stripModel = StripModel(), stripSeat = SeatModel()
        var stripFrame: CGRect?
        var memory = Arrange.Memory()
        var snapshot: BarSnapshot?
        /// The theme, as far as this bar can show it.
        var theme = Theme.classic
        var pillFrame: CGRect?
        var coverPlan: MenusCover?
        /// Another app's window that the covers go under.
        var island: FloatingIsland?
        /// In a look whose pieces run together: which are on their way, and the layout for when they are there.
        var pieces: BarPieces?
        var moves = PieceMoves()
        var arriving: DispatchWorkItem?

        init(clock: ClockModel) {
            backdrop.fill { [backdropModel] in BackdropView(model: backdropModel) }
            pill.fill { [pillModel] in PillView(model: pillModel, clock: clock) }
            cover.fill { [coverModel] in CoverView(model: coverModel) }
            widget.fill { [lightsModel] in LightsView(model: lightsModel) }
            desktops.fill { [desktopsModel] in WorkspacesView(model: desktopsModel) }
        }

        var windows: [NSWindow] { [backdrop, pill, cover, widget, desktops, music, strip] + hidden.map(\.tile) }
        /// The same for the bar's other desktops, and where its display was.
        let standIns = StandIns()
        var stoodOn: CGRect?
        /// On the desktop that shows, it leaves or comes in by itself, as over a full-screen app.
        var comesAndGoes = false

        func hide() {
            for window in windows { (window as? Tile)?.hide() }
            standIns.close()
        }

        /// The desktop that shows is at rest, with this bar on it or without one.
        func landed(on place: CGRect, dy: CGFloat) {
            if place != stoodOn || WindowWatch.barsHide { standIns.close() }
            stoodOn = place
            standIns.landed([backdrop, cover] + hidden.map(\.tile) + [pill, widget, desktops, music, strip], on: place, dy: dy, under: island,
                            stays: !comesAndGoes && !WindowWatch.barsHide)
        }
    }

    private var bars: [UInt32: Bar] = [:]
    private var snapshots: [BarSnapshot] = []
    private var windows = WindowState()
    private var windowsKnown = false
    /// Bars that macOS has given a background of its own, once it has stayed for a moment: windows pass
    /// behind a bar whenever desktops slide.
    private var backed: [CGRect] = []
    private var settling: DispatchWorkItem?
    private var battery: BatterySample?
    private var history: [BatterySample] = []
    private let panel = DropPanel()
    private let clock: ClockModel
    private var highlight: MenuHighlight?
    /// The display whose "⋯" menu is open.
    private var menusOpen: UInt32?
    /// Hidden items shown for a moment, while their menu is open (D4).
    private var uncovered: Set<ItemID> = []
    private var lights = PrivacyWatch.State()

    init(theme: Theme, clock: ClockModel) {
        self.theme = theme
        self.clock = clock
        panel.onKind = { [weak self] kind in
            if kind != .calendar { self?.clock.rest() }
            if kind != nil { self?.onPanelOpened() }
        }
        panel.onClose = { [weak self] in
            self?.layout(animated: false)
            self?.onPanelClosed()
        }
        panel.onDry = { [weak self] in self?.layout(animated: true) }
    }

    /// Every window of ours, so a forwarded click can pass through them.
    var allWindows: [NSWindow] {
        bars.values.flatMap(\.windows) + [panel.tile]
    }

    func uncover(_ id: ItemID, _ on: Bool) {
        let next = on ? uncovered.union([id]) : uncovered.subtracting([id])
        guard next != uncovered else { return }
        uncovered = next
        layout(animated: false)
    }

    func update(lights: PrivacyWatch.State) {
        guard lights != self.lights else { return }
        self.lights = lights
        layout(animated: true)
    }

    /// The runs of hidden items now covered on a display.
    func hiddenRuns(on display: UInt32) -> [HiddenRun] {
        bars[display]?.runs ?? []
    }

    /// Opens the reveal bar under the arrow of `run`, or refreshes it when it is open already.
    func showReveal(_ entries: [RevealEntry], on snapshot: BarSnapshot, under run: HiddenRun,
                    press: @escaping (ItemID) -> Void)
    {
        let display = snapshot.display
        let size = RevealView.size(entries, theme, barHeight: display.barHeight)
        let shown = run.quiet ? hiddenRuns(on: display.id).first { !$0.quiet } ?? run : run, handle = shown.handle
        opened = Set(shown.items.map(\.id))
        let x = min(max(handle.midX - size.width / 2, display.frame.minX + 6), display.frame.maxX - size.width - 6)
        let frame = CGRect(x: x.rounded(), y: display.barRect.maxY + 6, width: size.width, height: size.height)
        let view = RevealView(theme: theme, entries: entries, barHeight: display.barHeight, press: press)
        open(.hidden, on: snapshot, frame, handle.minX ... handle.maxX, AnyView(view))
    }

    /// The icons of the arrow that opened them, as there may be several.
    private var opened: Set<ItemID> = []

    var onPanelOpened: () -> Void = {}
    var onPanelClosed: () -> Void = {}

    /// The display whose overflow macOS has open for our reveal bar.
    var letOut: UInt32? { didSet { if letOut != oldValue { layout(animated: false) } } }

    var panelOpen: Bool { panel.kind != nil }
    var revealOpen: UInt32? { panel.kind == .hidden ? panel.owner : nil }

    func update(highlight: MenuHighlight?) {
        guard highlight != self.highlight else { return }
        self.highlight = highlight
        layout(animated: false)
    }

    func setMenusOpen(on display: UInt32?) {
        menusOpen = display
        layout(animated: false)
    }

    func closePanel() {
        panel.close()
    }

    /// The bar's own and a widget's card, on one display or on any: what they belong to goes out of sight.
    private func closePanels(of display: UInt32? = nil) {
        if display == nil || panel.owner == display { panel.close() }
        MainActor.assumeIsolated {
            if let open = widgets?.open, display == nil || open.display == display { widgets?.close() }
        }
    }

    func update(snapshots: [BarSnapshot]) {
        self.snapshots = snapshots
        layout(animated: true)
    }

    /// Another desktop shows. Nothing else may have changed, and its stand-in has to step aside.
    func desktopChanged() {
        layout(animated: false)
    }

    func update(windows: WindowState) {
        self.windows = windows
        windowsKnown = true
        if windows.missionControl { closePanels() }
        settling?.cancel()
        if windows.backed != backed {
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.backed = self.windows.backed
                self.layout(animated: true)
            }
            settling = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
        }
        layout(animated: false)
    }

    func update(battery: BatterySample?, history: [BatterySample]) {
        self.battery = battery
        self.history = history
        if panel.kind == .battery, let owner = panel.owner, let snapshot = bars[owner]?.snapshot {
            panel.replace(content(.battery, on: snapshot))
        }
        layout(animated: false)
    }

    func toggle(_ kind: PanelKind, on snapshot: BarSnapshot) {
        let id = snapshot.display.id
        if panel.kind == kind, panel.owner == id { return panel.close() }
        guard let pill = bars[id]?.pillFrame else { return }
        let content = content(kind, on: snapshot)
        let size = kind == .calendar ? theme.panel.clock : DropPanel.size(content, width: theme.panel.battery)
        let display = snapshot.display.frame, top = snapshot.display.barRect.maxY + 6
        let x = min(max(pill.maxX - size.width, display.minX + 6), display.maxX - size.width - 6)
        // The clock's list gives way on a display that isn't high enough.
        let frame = CGRect(x: x, y: top, width: size.width, height: kind == .calendar ? min(size.height, display.maxY - top - 6) : size.height)
        open(kind, on: snapshot, frame, pill.minX ... pill.maxX, content)
    }

    /// Faded in, or poured from a part of the bar where the pieces are liquid.
    private func open(_ kind: PanelKind, on snapshot: BarSnapshot, _ frame: CGRect, _ part: ClosedRange<CGFloat>, _ content: AnyView) {
        let display = snapshot.display
        if let bar = bars[display.id], let pieces = bar.pieces {
            let foot = pieces.rects[.pill]?.maxY ?? display.barRect.maxY - theme.inset
            let source = kind == .hidden ? pieces.icons(at: (part.lowerBound + part.upperBound) / 2) : .pill
            let solid = panel.sources(on: display.id).contains { pieces.body(of: $0).contains { $0 == source } }
            panel.pour(kind, owner: display.id, Pour(mouth: mouth(kind, at: part, on: bar), into: frame, foot: foot, top: display.barRect.minY),
                       from: source, solid: solid, behind: bar.pill, theme: theme, content: content)
        } else {
            panel.show(kind, owner: display.id, frame: frame, content: content)
        }
        layout(animated: false)
    }

    private func mouth(_ kind: PanelKind, at part: ClosedRange<CGFloat>, on bar: Bar) -> Pour.Mouth? {
        if kind == .hidden { return bar.pieces?.mouth(at: part) }
        let item = bar.snapshot.flatMap { Plan.statusRun($0)?.item(kind == .battery ? .battery : .clock) }
        return bar.pieces?.mouth(of: .pill, start: item?.frame.midX ?? (part.lowerBound + part.upperBound) / 2)
    }

    /// The neck of an open panel stays with what it hangs from, and lets go when the bar leaves.
    private func follow(_ bar: Bar, on display: UInt32, away: Bool) {
        guard panel.owner == display, let kind = panel.kind else { return }
        guard kind == .hidden else { return panel.follow(away ? nil : bar.pillFrame.flatMap { mouth(kind, at: $0.minX ... $0.maxX, on: bar) }, from: .pill) }
        let runs = bar.runs.filter { !$0.quiet }, handle = (runs.first { $0.items.contains { opened.contains($0.id) } } ?? runs.first)?.handle
        panel.follow(away ? nil : handle.flatMap { mouth(kind, at: $0.minX ... $0.maxX, on: bar) }, from: handle.flatMap { bar.pieces?.icons(at: $0.midX) })
    }

    private func content(_ kind: PanelKind, on snapshot: BarSnapshot) -> AnyView {
        switch kind {
        case .calendar:
            AnyView(ClockPanel(theme: theme, model: clock, openCalendar: { [weak self] event in
                self?.panel.close()
                CalendarReader.open(event)
            }, join: { [weak self] in self?.onAction(.join($0), snapshot) }))
        case .hidden:
            AnyView(EmptyView())
        case .battery:
            AnyView(BatteryView(theme: theme, latest: battery,
                                history: history.filter { $0.time > Date().addingTimeInterval(-BatteryView.span) }) { [weak self] in
                self?.panel.close()
                if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            })
        }
    }

    private func layout(animated: Bool) {
        let shown = Set(snapshots.map(\.display.id))
        for (id, bar) in bars where !shown.contains(id) {
            closePanels(of: id)
            bar.hide()
            bars[id] = nil
        }
        for snapshot in snapshots {
            let display = snapshot.display
            let bar = bars[display.id] ?? makeBar(display.id)
            bar.snapshot = snapshot
            bar.memory.follow(display.frame)
            let theme = backed.contains { Layout.sits($0, on: display.frame) } ? self.theme.withoutBackdrop : self.theme
            bar.theme = theme

            // The system's bar window says where this bar is. Without one, the bar is away.
            let barNow = Layout.barPlace(of: display.frame, bars: windows.bars, displays: snapshots.map(\.display.frame))
            if windowsKnown, !windows.missionControl, barNow == .passing {
                closePanels(of: display.id)
                bar.comesAndGoes = false
                continue
            }
            var dy = -display.barHeight
            var away = true
            if windowsKnown, !windows.missionControl, case let .home(offset) = barNow { (dy, away) = (offset, false) }
            for window in bar.windows { (window as? Tile)?.held = away }
            if away {
                // An auto-hidden bar leaves as soon as the pointer moves down into a panel, so
                // an open panel stays: it closes on a click elsewhere, as it does with the bar.
                if panel.owner == display.id, windows.missionControl { panel.close() }
            }
            let sliding = dy < -0.5
            if windowsKnown, !windows.missionControl, away || sliding { bar.comesAndGoes = true }
            // Last, when everything is in its place.
            let landed = !Layout.slides(by: display.frame, bars: windows.bars, displays: snapshots.map(\.display.frame))
            defer { if windows.missionControl { bar.standIns.rest() } else if windowsKnown, landed { bar.landed(on: display.barRect, dy: dy) } }

            let run = Plan.statusRun(snapshot)
            let pill = run.map { Plan.pillFrame(snapshot, run: $0, theme: theme) }
            if snapshot.menusSource == .read, let end = snapshot.appMenus?.upperBound { bar.memory.saw(menusTo: end + theme.padding) }
            // While our reveal bar has macOS's overflow open, the bar stays as it was.
            let listing = letOut == display.id && uncovered.isEmpty, calm = listing ? Arrange.withoutLetOut(snapshot) : snapshot
            let cover = menus.drawn.flatMap { Plan.menusCover(calm, theme: theme, showing: $0, reach: bar.memory.reach) }
            let runs = Arrange.hiddenRuns(snapshot, wishes: wishes, theme: theme, uncovered: uncovered,
                                            letOut: letOut == display.id ? cover?.rect.maxX ?? snapshot.menus.map { $0.upperBound + theme.padding } : nil)
            let barRect = display.barRect
            var backdrop = Plan.backdrop(snapshot, theme: theme, pill: pill, cover: cover?.rect, runs: runs)
            // See-through, a cover draws the bar's own colour as well, over glass that takes on the desktop's.
            var apple = cover ?? Plan.appleCover(snapshot, theme: theme)
            let widgets = widgets(on: bar, snapshot: calm, cover: cover, pill: pill)
            bar.pieces = theme.kit != .liquid ? nil : BarPieces(snapshot, shapes: backdrop, cover: cover, pill: pill, runs: runs, widgets: widgets.rects, others: windows.others)
            var boxes = widgets.rects
            boxes[.pill] = pill
            let seating = seat(bar.pieces, boxes: boxes, on: bar, animated: animated && !sliding)
            (bar.runs, bar.pillFrame) = (runs, pill)
            follow(bar, on: display.id, away: away || sliding)
            // What a panel pours from isn't see-through meanwhile, or a line would show between them.
            let pouring = panel.sources(on: display.id), solid = Set(pouring.flatMap { bar.pieces?.body(of: $0) ?? [] })
            for index in backdrop.indices { backdrop[index].solid = solid.contains(.icons(backdrop[index].id)) }
            for index in backdrop.indices { backdrop[index].sides = seating.sides[backdrop[index].role == .menus ? .menus : .icons(backdrop[index].id)] }
            apple?.sides = seating.sides[.menus]
            let animated = seating.animated
            let shapes = backdrop.map { $0.offsetBy(dx: -barRect.minX, dy: -barRect.minY) }
            let covers = runs.map(\.rect) + (theme.isClear ? [apple?.rect, pill].compactMap { $0 } : [])
            let holes = theme.opaqueBar ? [] : covers.map { $0.offsetBy(dx: -barRect.minX, dy: -barRect.minY) }
            var still = Transaction()
            still.disablesAnimations = seating.still
            withTransaction(still) { bar.backdropModel.apply(BackdropState(theme: theme, shapes: shapes, holes: holes)) }
            bar.backdrop.move(to: barRect.offsetBy(dx: 0, dy: dy), animated: false)
            bar.backdrop.show()
            bar.island = Layout.island(windows.islands, on: snapshot)
            withTransaction(still) { place(apple, on: bar, snapshot: snapshot, dy: dy, animated: animated) }
            place(runs, pieces: backdrop.filter { $0.role == .items }, on: bar, snapshot: snapshot, dy: dy, animated: animated)
            place(widgets, seating, on: bar, snapshot: calm, dy: dy, animated: animated)

            guard let run, let pill else {
                bar.pill.hide()
                continue
            }
            bar.pillModel.apply(PillState(
                theme: theme,
                dimmed: !snapshot.focused,
                showsBattery: run.item(.battery) != nil,
                showsControlCenter: run.item(.controlCenter) != nil,
                showsClock: run.item(.clock) != nil,
                battery: battery,
                open: panel.owner == display.id ? panel.kind : nil,
                menus: menus,
                seat: seating.seats[.pill] ?? Seat(),
                pours: pouring.contains(.pill),
                solid: solid.contains(.pill)
            ))
            bar.pill.move(piece: pill.offsetBy(dx: 0, dy: dy), in: seating.seats[.pill] ?? Seat(), animated: animated)
            bar.pill.show()
        }
    }

    private func place(_ cover: MenusCover?, on bar: Bar, snapshot: BarSnapshot, dy: CGFloat, animated: Bool) {
        bar.coverPlan = cover
        guard let cover else { return bar.cover.hide() }
        let origin = cover.rect.origin
        func local(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: -origin.x, dy: -origin.y) }
        var shown: CoverHighlight?
        if let highlight, highlight.frame.intersects(cover.rect) {
            let rect = CGRect(x: highlight.frame.minX, y: cover.apple.minY,
                              width: highlight.frame.width, height: cover.apple.height)
            shown = CoverHighlight(title: highlight.title, rect: local(rect), bold: highlight.bold)
        }
        bar.coverModel.apply(CoverState(
            theme: bar.theme,
            dimmed: !snapshot.focused,
            open: menusOpen == snapshot.display.id,
            apple: local(cover.apple),
            titles: cover.titles.map { BarTitle(name: $0.name, span: $0.span.lowerBound - origin.x ... $0.span.upperBound - origin.x) },
            button: cover.button.map(local),
            island: cover.island.map(local),
            sides: cover.sides,
            haze: haze(cover.haze, from: origin.x, on: bar),
            ruler: BarPlace(cover.rect, on: snapshot.display.barRect, bar.theme),
            highlight: shown,
            menus: menus
        ))
        let target = cover.rect.offsetBy(dx: 0, dy: dy)
        // A cover that grows jumps there: while it animated, the new app's titles would show.
        let old = bar.cover.target
        let grows = !bar.cover.isVisible || target.minX < old.minX - 0.5 || target.maxX > old.maxX + 0.5
        bar.cover.move(to: target, animated: animated && !grows)
        bar.cover.show(under: bar.island)
    }

    /// Covers over hidden items. Like the menus cover, a cover that grows or moves to another
    /// run jumps there: while it animated, what it hides would show.
    private func place(_ runs: [HiddenRun], pieces: [BarShape], on bar: Bar, snapshot: BarSnapshot, dy: CGFloat, animated: Bool) {
        let display = snapshot.display.id
        for (index, run) in runs.enumerated() {
            if index == bar.hidden.count {
                let tile = Tile(level: Tile.covers, clickThrough: false)
                tile.held = bar.backdrop.held
                let model = HiddenCoverModel()
                tile.fill { HiddenCoverView(model: model) }
                model.act = bar.pillModel.act
                model.reveal = { [weak self, weak bar] in
                    guard let self, let bar, let snapshot = bar.snapshot, index < bar.runs.count else { return }
                    if self.revealOpen == display { return self.panel.close() }
                    self.onReveal(snapshot, bar.runs[index])
                }
                bar.hidden.append((tile, model))
            }
            let (tile, model) = bar.hidden[index]
            // One that comes back starts as it should be, not from what it last showed.
            var still = Transaction()
            still.disablesAnimations = !tile.isVisible
            withTransaction(still) {
                model.apply(HiddenCoverState(theme: bar.theme, dimmed: !snapshot.focused,
                                             open: revealOpen == display, busy: panel.kind != nil || !uncovered.isEmpty, menus: menus,
                                             handle: run.handle.offsetBy(dx: -run.rect.minX, dy: -run.rect.minY),
                                             haze: haze(run.haze, from: run.rect.minX, on: bar),
                                             ruler: BarPlace(run.rect, on: snapshot.display.barRect, bar.theme),
                                             pieces: pieces.filter { shape in (shape.sides.map { Outline.room(shape.rect, $0, bar: snapshot.display.barRect) } ?? shape.rect).intersects(run.rect) }
                                                 .map { $0.offsetBy(dx: -run.rect.minX, dy: -run.rect.minY) }))
            }
            let target = run.rect.offsetBy(dx: 0, dy: dy)
            let old = tile.target
            let grows = !tile.isVisible || target.minX < old.minX - 0.5 || target.maxX > old.maxX + 0.5
            tile.move(to: target, animated: animated && !grows)
            tile.show(under: bar.island)
        }
        for extra in bar.hidden.dropFirst(runs.count) { extra.tile.hide() }
    }

    /// How everything on one bar lies there.
    private struct Seating {
        /// What to draw now, none in a look of plain boxes, and the windows for it.
        var sides: [BarPieces.ID: Sides] = [:]
        var seats: [BarPieces.ID: Seat] = [:]
        var animated: Bool
        /// Something has another place and goes there at once, in the backdrop and the covers too.
        var still = false
    }

    private func seat(_ pieces: BarPieces?, boxes: [BarPieces.ID: CGRect], on bar: Bar, animated: Bool) -> Seating {
        guard let display = bar.snapshot?.display else { return Seating(animated: animated) }
        guard let pieces else {
            bar.arriving?.cancel()
            bar.moves = PieceMoves()
            return Seating(seats: boxes.mapValues { Seat($0, bar: display.barRect) }, animated: animated)
        }
        let step = bar.moves.go(to: pieces, at: ProcessInfo.processInfo.systemUptime, animated: animated, lasting: Motion.duration > 0 ? Motion.duration + 0.1 : 0)
        if step.arrives != nil {
            bar.arriving?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.layout(animated: true) }
            bar.arriving = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Motion.duration + 0.1, execute: work)
        }
        var seating = Seating(sides: step.sides, animated: step.animated, still: step.still)
        for (id, rect) in pieces.rects { seating.seats[id] = Seat(rect, pieces.sides[id]!, drawn: step.sides[id]!, bar: display.barRect) }
        return seating
    }

    private struct Widgets {
        var lights: LightsState
        var tiles: [DesktopTile]
        var rects: [BarPieces.ID: CGRect] = [:]
    }

    /// The widgets, side by side after the menus (4.4): this display's desktops first, which are
    /// always there, then the lights (2e) and the music pill, with its title where that fits. Each has
    /// a home it stays in, and returns to when something was in the way.
    private func widgets(on bar: Bar, snapshot: BarSnapshot, cover: MenusCover?, pill: CGRect?) -> Widgets {
        var state = LightsState(theme: bar.theme, microphone: lights.microphone, camera: lights.camera)
        if alwaysShowLights, !state.microphone, !state.camera { (state.microphone, state.camera) = (true, true) }
        let tiles = desktops.isEmpty ? [] : DesktopsWatch.tiles(desktops, on: snapshot.display.id)
        var rects: [CGRect?] = [nil, nil, nil, nil]
        if let menusEnd = Arrange.menusEnd(snapshot, cover: cover, theme: bar.theme) {
            let free = Arrange.freeSpans(snapshot, theme: bar.theme, menusEnd: menusEnd, pill: pill, others: windows.others)
            let shown = music?.look == .pill ? music : nil
            // Most wanted first.
            let widgets = [state.microphone || state.camera ? [LightsView.width(state)] : [], DesktopStrip.widths(tiles),
                           shown.map { MusicPillView.widths($0.line, bar.theme) } ?? [], WidgetStrip.widths(strip)]
            // Without a cover while there should be one, the menus are still being read.
            let sure = menus.drawn == nil || cover != nil
            if sure { bar.memory.homes.settle(edge: menusEnd + bar.theme.gap, longer: bar.memory.homes.start == nil ? Self.longerNames(than: cover?.titles.first?.name) : 0) }
            rects = Arrange.place(widgets: widgets, homes: bar.memory.homes.homes(of: widgets, first: 1), start: bar.memory.homes.start,
                                  in: free, snapshot: snapshot, theme: bar.theme)
            if sure { bar.memory.homes.learn(widgets, at: rects, first: 1) }
        }
        var widgets = Widgets(lights: state, tiles: tiles)
        for (id, rect) in zip([BarPieces.ID.lights, .desktops, .song, .widgets], rects) { widgets.rects[id] = rect }
        return widgets
    }

    private func place(_ widgets: Widgets, _ seating: Seating, on bar: Bar, snapshot: BarSnapshot, dy: CGFloat, animated: Bool) {
        if let rect = widgets.rects[.lights] {
            var state = widgets.lights
            state.seat = seating.seats[.lights] ?? Seat()
            bar.lightsModel.apply(state)
            bar.widget.move(piece: rect.offsetBy(dx: 0, dy: dy), in: state.seat, animated: animated)
            bar.widget.show()
        } else {
            bar.widget.hide()
        }
        if let rect = widgets.rects[.desktops] {
            let seat = seating.seats[.desktops] ?? Seat(), piece = rect.offsetBy(dx: 0, dy: dy)
            bar.desktopsModel.apply(widgets.tiles, theme: bar.theme, width: rect.width, seat: seat)
            bar.desktops.move(piece: piece, in: seat, animated: animated)
            bar.desktops.show()
        } else {
            bar.desktops.hide()
        }
        let song = widgets.rects[.song], moved = song != nil && song != bar.musicFrame
        bar.musicFrame = song
        if let rect = song, let music {
            let seat = seating.seats[.song] ?? Seat()
            bar.musicSeat.apply(seat, seen: !bar.music.held)
            if bar.music.twin == nil {
                bar.music.fill { [weak self, weak bar, seat = bar.musicSeat] in
                    MusicPillView(model: music, place: seat) {
                        guard let self, let snapshot = bar?.snapshot, let frame = bar?.musicFrame else { return }
                        self.onMusic(snapshot, frame)
                    }
                }
            }
            bar.music.move(piece: rect.offsetBy(dx: 0, dy: dy), in: seat, animated: animated)
            bar.music.show()
            if moved { onMusicMoved(snapshot, rect) }
        } else {
            bar.music.hide()
            bar.musicSeat.apply(Seat(), seen: false)
        }
        let stripMoved = bar.stripFrame != widgets.rects[.widgets]
        bar.stripFrame = widgets.rects[.widgets]
        if stripMoved { onWidgetsMoved() }
        if let rect = widgets.rects[.widgets], let center = self.widgets {
            let seat = seating.seats[.widgets] ?? Seat(), parts = WidgetStrip.shown(strip, in: rect.width)
            bar.stripSeat.apply(seat)
            if bar.stripModel.theme != bar.theme { bar.stripModel.theme = bar.theme }
            if bar.stripModel.parts != parts { bar.stripModel.parts = parts }
            if bar.strip.twin == nil {
                bar.strip.fill { [model = bar.stripModel, seat = bar.stripSeat, id = snapshot.display.id] in WidgetStrip(center: center, model: model, place: seat, display: id) }
            }
            bar.strip.move(piece: rect.offsetBy(dx: 0, dy: dy), in: seat, animated: animated)
            bar.strip.show()
        } else {
            bar.strip.hide()
        }
    }

    /// As a cover that starts at `x` has it under it. Classic stays as it was (THEMES).
    private func haze(_ haze: [Haze], from x: CGFloat, on bar: Bar) -> [Haze]? {
        guard bar.theme.kit != .standard, let snapshot = bar.snapshot else { return nil }
        return haze.map { $0.seen(focused: snapshot.focused).offsetBy(-x) }
    }

    /// How much wider the longest name among the apps in the Dock is than `name` in the menu bar.
    private static func longerNames(than name: String?) -> CGFloat {
        guard let name else { return 0 }
        let font = NSFontManager.shared.convert(.menuBarFont(ofSize: 0), toHaveTrait: .boldFontMask)
        func width(_ name: String) -> CGFloat { (name as NSString).size(withAttributes: [.font: font]).width }
        let widest = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.localizedName).map(width).max() ?? 0
        // A little more, as the menu bar sets a name slightly differently.
        return min(max(widest - width(name), 0) + 4, 160).rounded(.up)
    }

    private func makeBar(_ id: UInt32) -> Bar {
        let bar = Bar(clock: clock)
        bar.pillModel.act = { [weak self, weak bar] action in
            guard let self, let snapshot = bar?.snapshot else { return }
            self.onAction(action, snapshot)
        }
        bar.coverModel.act = bar.pillModel.act
        bar.desktopsModel.act = { [weak self] in self?.onWorkspaces($0) }
        bar.coverModel.open = { [weak self, weak bar] in
            guard let self, let snapshot = bar?.snapshot, let cover = bar?.coverPlan else { return }
            self.onMenus(snapshot, cover)
        }
        bar.coverModel.press = { [weak self, weak bar] index in
            guard let self, let snapshot = bar?.snapshot else { return }
            self.onTitle(snapshot, index)
        }
        bars[id] = bar
        return bar
    }
}
