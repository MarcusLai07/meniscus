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
    var title: String
    /// Global, top-left origin.
    var frame: CGRect
    var bold: Bool
}

final class Surface {
    var onAction: (PillAction, BarSnapshot) -> Void = { _, _ in }
    /// The "⋯" button was clicked on a bar.
    var onMenus: (BarSnapshot, MenusCover) -> Void = { _, _ in }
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

    /// Cover the app menus with the "⋯" button, or leave them showing.
    var collapseMenus = true {
        didSet {
            guard collapseMenus != oldValue else { return }
            for bar in bars.values { bar.kept = [] }
            layout(animated: true)
        }
    }

    var theme: Theme {
        didSet {
            guard theme != oldValue else { return }
            panel.close()
            for bar in bars.values { bar.kept = [] }
            layout(animated: true)
        }
    }

    private final class Bar {
        let backdrop = Tile(level: 24, clickThrough: true)
        let backdropModel = BackdropModel()
        let pill = Tile(level: 26, clickThrough: false)
        let pillModel = PillModel()
        /// Covers sit above the bar (24) but below what other apps float over it, which has
        /// been seen at 26: a cover may hide the bar's own titles and items, nothing else.
        let cover = Tile(level: 25, clickThrough: false)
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
        var musicFrame: CGRect?
        /// Where each widget last was, to stay there while it can.
        var kept: [CGRect?] = []
        var snapshot: BarSnapshot?
        var pillFrame: CGRect?
        var coverPlan: MenusCover?

        init() {
            backdrop.contentView = HostingView(rootView: BackdropView(model: backdropModel))
            pill.contentView = HostingView(rootView: PillView(model: pillModel))
            cover.contentView = HostingView(rootView: CoverView(model: coverModel))
            widget.contentView = HostingView(rootView: LightsView(model: lightsModel))
            desktops.contentView = HostingView(rootView: WorkspacesView(model: desktopsModel))
        }

        var windows: [NSWindow] { [backdrop, pill, cover, widget, desktops, music] + hidden.map(\.tile) }

        func hide() {
            for window in windows { (window as? Tile)?.hide() }
        }
    }

    private var bars: [UInt32: Bar] = [:]
    private var snapshots: [BarSnapshot] = []
    private var windows = WindowState()
    private var windowsKnown = false
    private var battery: BatterySample?
    private var history: [BatterySample] = []
    private let panel = DropPanel()
    private var highlight: MenuHighlight?
    /// The display whose "⋯" menu is open.
    private var menusOpen: UInt32?
    /// Hidden items shown for a moment, while their menu is open (D4).
    private var uncovered: Set<ItemID> = []
    private var lights = PrivacyWatch.State()

    init(theme: Theme) {
        self.theme = theme
        panel.onClose = { [weak self] in self?.layout(animated: false) }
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

    /// Opens the reveal bar under `run`, or refreshes it when it is open already.
    func showReveal(_ entries: [RevealEntry], on snapshot: BarSnapshot, under run: CGRect,
                    press: @escaping (ItemID) -> Void)
    {
        let display = snapshot.display
        let size = RevealView.size(entries, barHeight: display.barHeight)
        let x = min(max(run.midX - size.width / 2, display.frame.minX + 6), display.frame.maxX - size.width - 6)
        let frame = CGRect(x: x.rounded(), y: display.barRect.maxY + 6, width: size.width, height: size.height)
        let view = RevealView(theme: theme, entries: entries, barHeight: display.barHeight, press: press)
        panel.show(.hidden, owner: display.id, frame: frame, content: AnyView(view))
        layout(animated: false)
    }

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

    func update(snapshots: [BarSnapshot]) {
        self.snapshots = snapshots
        layout(animated: true)
    }

    func update(windows: WindowState) {
        self.windows = windows
        windowsKnown = true
        if windows.missionControl { panel.close() }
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
        let size = kind == .calendar ? CalendarView.size : BatteryView.size
        let display = snapshot.display.frame
        let x = min(max(pill.maxX - size.width, display.minX + 6), display.maxX - size.width - 6)
        let frame = CGRect(x: x, y: snapshot.display.barRect.maxY + 6, width: size.width, height: size.height)
        panel.show(kind, owner: id, frame: frame, content: content(kind, on: snapshot))
        layout(animated: false)
    }

    private func content(_ kind: PanelKind, on snapshot: BarSnapshot) -> AnyView {
        switch kind {
        case .calendar:
            AnyView(CalendarView(theme: theme) { [weak self] in
                self?.panel.close()
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
            })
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
            bar.hide()
            bars[id] = nil
        }
        for snapshot in snapshots {
            let display = snapshot.display
            let bar = bars[display.id] ?? makeBar(display.id)
            bar.snapshot = snapshot

            // The system's bar window says where this bar is. Without one, the bar is away.
            let barNow = Layout.barPlace(of: display.frame, bars: windows.bars, displays: snapshots.map(\.display.frame))
            if windowsKnown, !windows.missionControl, barNow == .passing {
                if panel.owner == display.id { panel.close() }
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

            let run = Plan.statusRun(snapshot)
            let pill = run.map { Plan.pillFrame(snapshot, run: $0, theme: theme) }
            let cover = collapseMenus ? Plan.menusCover(snapshot, theme: theme) : nil
            let runs = Arrange.hiddenRuns(snapshot, wishes: Wishes(hidden: wishes.hidden.subtracting(uncovered)), theme: theme)
            let barRect = display.barRect
            let shapes = Plan.backdrop(snapshot, theme: theme, pill: pill, cover: cover?.rect,
                                       hidden: runs).map { shape -> BarShape in
                var local = shape
                local.rect = shape.rect.offsetBy(dx: -barRect.minX, dy: -barRect.minY)
                return local
            }
            bar.backdropModel.apply(BackdropState(theme: theme, shapes: shapes))
            bar.backdrop.move(to: barRect.offsetBy(dx: 0, dy: dy), animated: false)
            bar.backdrop.show()
            place(cover, on: bar, snapshot: snapshot, dy: dy, animated: animated && !sliding)
            place(runs, on: bar, snapshot: snapshot, dy: dy, animated: animated && !sliding)
            placeWidgets(on: bar, snapshot: snapshot, cover: cover, pill: pill, dy: dy, animated: animated && !sliding)

            bar.pillFrame = pill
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
                collapsed: collapseMenus
            ))
            bar.pill.move(to: pill.offsetBy(dx: 0, dy: dy), animated: animated && !sliding)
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
            let rect = CGRect(x: highlight.frame.minX, y: cover.button.minY,
                              width: highlight.frame.width, height: cover.button.height)
            shown = CoverHighlight(title: highlight.title, rect: local(rect), bold: highlight.bold)
        }
        bar.coverModel.apply(CoverState(
            theme: theme,
            dimmed: !snapshot.focused,
            open: menusOpen == snapshot.display.id,
            button: local(cover.button),
            highlight: shown,
            collapsed: collapseMenus
        ))
        let target = cover.rect.offsetBy(dx: 0, dy: dy)
        // A cover that grows jumps there: while it animated, the new app's titles would show.
        let old = bar.cover.target
        let grows = !bar.cover.isVisible || target.minX < old.minX - 0.5 || target.maxX > old.maxX + 0.5
        bar.cover.move(to: target, animated: animated && !grows)
        bar.cover.show()
    }

    /// Covers over hidden items. Like the menus cover, a cover that grows or moves to another
    /// run jumps there: while it animated, what it hides would show.
    private func place(_ runs: [HiddenRun], on bar: Bar, snapshot: BarSnapshot, dy: CGFloat, animated: Bool) {
        bar.runs = runs
        let display = snapshot.display.id
        for (index, run) in runs.enumerated() {
            if index == bar.hidden.count {
                let tile = Tile(level: 25, clickThrough: false)
                tile.held = bar.backdrop.held
                let model = HiddenCoverModel()
                tile.contentView = HostingView(rootView: HiddenCoverView(model: model))
                model.act = bar.pillModel.act
                model.reveal = { [weak self, weak bar] in
                    guard let self, let bar, let snapshot = bar.snapshot, index < bar.runs.count else { return }
                    if self.revealOpen == display { return self.panel.close() }
                    self.onReveal(snapshot, bar.runs[index])
                }
                bar.hidden.append((tile, model))
            }
            let (tile, model) = bar.hidden[index]
            model.apply(HiddenCoverState(theme: theme, dimmed: !snapshot.focused,
                                         open: revealOpen == display, collapsed: collapseMenus))
            let target = run.rect.offsetBy(dx: 0, dy: dy)
            let old = tile.target
            let grows = !tile.isVisible || target.minX < old.minX - 0.5 || target.maxX > old.maxX + 0.5
            tile.move(to: target, animated: animated && !grows)
            tile.show()
        }
        for extra in bar.hidden.dropFirst(runs.count) { extra.tile.hide() }
    }

    /// The widgets, side by side in the first gaps after the menus that hold them (4.4): the
    /// lights (2e), then this display's desktops, then the music pill, with its title where that
    /// fits. Where the menus are covered by plain bar, the first gap starts right after "⋯".
    /// Once placed, each stays until something needs its room.
    private func placeWidgets(on bar: Bar, snapshot: BarSnapshot, cover: MenusCover?, pill: CGRect?, dy: CGFloat, animated: Bool) {
        var state = LightsState(theme: theme, microphone: lights.microphone, camera: lights.camera)
        if alwaysShowLights, !state.microphone, !state.camera { (state.microphone, state.camera) = (true, true) }
        let tiles = desktops.isEmpty ? [] : DesktopsWatch.tiles(desktops, on: snapshot.display.id)
        var rects: [CGRect?] = [nil, nil, nil]
        if let menusEnd = Arrange.menusEnd(snapshot, cover: cover, theme: theme) {
            let free = Arrange.freeSpans(snapshot, theme: theme, menusEnd: menusEnd, pill: pill, others: windows.others)
            let shown = music?.look == .pill ? music : nil
            let widgets = [state.microphone || state.camera ? [LightsView.width(state)] : [], DesktopStrip.widths(tiles),
                           shown.map { MusicPillView.widths($0.playback.song) } ?? []]
            rects = Arrange.place(widgets: widgets, keeping: bar.kept, in: free, snapshot: snapshot, theme: theme)
            // One that only waits for room comes back where it was; one that is off doesn't.
            bar.kept = widgets.indices.map { widgets[$0].isEmpty ? nil : rects[$0] ?? ($0 < bar.kept.count ? bar.kept[$0] : nil) }
        }
        if let rect = rects[0] {
            bar.lightsModel.apply(state)
            bar.widget.move(to: rect.offsetBy(dx: 0, dy: dy), animated: animated && bar.widget.isVisible)
            bar.widget.show()
        } else {
            bar.widget.hide()
        }
        if let rect = rects[1] {
            bar.desktopsModel.apply(tiles, theme: theme, width: rect.width)
            bar.desktops.move(to: rect.offsetBy(dx: 0, dy: dy), animated: animated && bar.desktops.isVisible)
            bar.desktops.show()
        } else {
            bar.desktops.hide()
        }
        let moved = rects[2] != nil && rects[2] != bar.musicFrame
        bar.musicFrame = rects[2]
        if let rect = rects[2], let music {
            if bar.music.contentView as? HostingView<MusicPillView> == nil {
                bar.music.contentView = HostingView(rootView: MusicPillView(model: music) { [weak self, weak bar] in
                    guard let self, let snapshot = bar?.snapshot, let frame = bar?.musicFrame else { return }
                    self.onMusic(snapshot, frame)
                })
            }
            bar.music.move(to: rect.offsetBy(dx: 0, dy: dy), animated: animated && bar.music.isVisible)
            bar.music.show()
            if moved { onMusicMoved(snapshot, rect) }
        } else {
            bar.music.hide()
        }
    }

    private func makeBar(_ id: UInt32) -> Bar {
        let bar = Bar()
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
        bars[id] = bar
        return bar
    }
}
