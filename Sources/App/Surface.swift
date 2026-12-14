// Our windows on each display's bar (docs/ENGINE.md 4.2): a backdrop behind the real items
// and the status pill over Battery, Control Center and Clock. Hidden while the bar is away
// (auto-hide, research 006 A) or Mission Control is open (005 G), and moved with the bar
// while it slides.

import AppKit
import BarModel
import Engine
import SwiftUI

final class Surface {
    var onAction: (PillAction, BarSnapshot) -> Void = { _, _ in }

    var theme: Theme {
        didSet {
            guard theme != oldValue else { return }
            panel.close()
            layout(animated: true)
        }
    }

    private final class Bar {
        let backdrop = Tile(level: 24, clickThrough: true)
        let backdropModel = BackdropModel()
        let pill = Tile(level: 26, clickThrough: false)
        let pillModel = PillModel()
        var snapshot: BarSnapshot?
        var pillFrame: CGRect?

        init() {
            backdrop.contentView = HostingView(rootView: BackdropView(model: backdropModel))
            pill.contentView = HostingView(rootView: PillView(model: pillModel))
        }

        func hide() {
            backdrop.hide()
            pill.hide()
        }
    }

    private var bars: [UInt32: Bar] = [:]
    private var snapshots: [BarSnapshot] = []
    private var windows = WindowState()
    private var windowsKnown = false
    private var battery: BatterySample?
    private var history: [BatterySample] = []
    private let panel = DropPanel()

    init(theme: Theme) {
        self.theme = theme
        panel.onClose = { [weak self] in self?.layout(animated: false) }
    }

    /// Every window of ours, so a forwarded click can pass through them.
    var allWindows: [NSWindow] {
        bars.values.flatMap { [$0.backdrop, $0.pill] } + [panel.tile]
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
            let window = windows.bars.first {
                abs($0.minX - display.frame.minX) < 1 && abs($0.width - display.frame.width) < 1
            }
            guard windowsKnown, !windows.missionControl, let window else {
                bar.hide()
                if panel.owner == display.id { panel.close() }
                continue
            }
            let dy = window.minY - display.frame.minY
            let sliding = dy < -0.5

            let run = Plan.statusRun(snapshot)
            let pill = run.map { Plan.pillFrame(snapshot, run: $0, theme: theme) }
            let barRect = display.barRect
            let shapes = Plan.backdrop(snapshot, theme: theme, pill: pill).map { shape -> BarShape in
                var local = shape
                local.rect = shape.rect.offsetBy(dx: -barRect.minX, dy: -barRect.minY)
                return local
            }
            bar.backdropModel.apply(BackdropState(theme: theme, shapes: shapes))
            bar.backdrop.move(to: barRect.offsetBy(dx: 0, dy: dy), animated: false)
            bar.backdrop.show()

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
                open: panel.owner == display.id ? panel.kind : nil
            ))
            bar.pill.move(to: pill.offsetBy(dx: 0, dy: dy), animated: animated && !sliding)
            bar.pill.show()
        }
    }

    private func makeBar(_ id: UInt32) -> Bar {
        let bar = Bar()
        bar.pillModel.act = { [weak self, weak bar] action in
            guard let self, let snapshot = bar?.snapshot else { return }
            self.onAction(action, snapshot)
        }
        bars[id] = bar
        return bar
    }
}
