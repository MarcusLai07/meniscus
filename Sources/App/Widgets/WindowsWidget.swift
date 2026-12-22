// Windows (docs/WIDGETS.md, docs/widgets/windows.md): layouts for the window in front, saved sets, dragging to an edge and an ⌥Tab
// switcher. The card is in `WindowsCard.swift`, the switcher and the drag in files of their own.

import AppKit
import BarModel
import Engine
import SwiftUI

final class WindowsWidget: Widget {
    enum Page { case layouts, sets }

    /// How long the tile offers to undo.
    static let offerLasts: TimeInterval = 8
    private static let queue = DispatchQueue(label: "meniscus.windows", qos: .userInitiated)

    // What the card and Settings show.
    @Published var page = Page.layouts
    /// The app whose window a layout moves.
    @Published var target: String?
    @Published var lit: WindowLayout?
    @Published var said: String?
    @Published var sets: [WindowSet] = []
    /// The name being typed for a new set, or for one that is edited.
    @Published var naming: String?
    @Published var editing: Int?
    @Published var typed = ""
    @Published var trusted = true
    @Published var pictured = true
    @Published var switcherOn = false
    @Published var switcherRefused = false
    @Published var showsAway = true
    @Published var gap = WindowGap.small
    @Published var dragOn = false
    @Published var systemTiles = false
    /// What was just done, which the tile offers to undo.
    @Published var offered: WindowLayout?

    /// A made-up state: nothing of this Mac is read for it.
    var isSample = false
    /// A made-up card that shows one of our other windows.
    var shows: WindowsSample?

    var snaps = WindowSnaps<AppWindowRef>()
    private var targetProcess: pid_t?
    private var targetRef: AppWindowRef?
    /// The last app in front that isn't us, for while our Settings are.
    private var lastApp: pid_t?
    private var activations: NSObjectProtocol?
    private var offeredWindow: AppWindowRef?
    private var offerEnds: DispatchWorkItem?
    /// Moved from the card, to be offered once it closes.
    private var moved: (window: AppWindowRef, layout: WindowLayout)?
    /// Counts the card's openings, so that a late answer is not taken for this one's.
    private var round = 0
    private var switcher: WindowSwitcher?
    private var drag: WindowDragger?

    init(_ host: WidgetHost) {
        super.init(.windows, host: host, symbol: "square.on.square")
        let defaults = host.defaults
        sets = WindowSets.read(defaults.data(forKey: "windowsSets"))
        gap = defaults.string(forKey: "windowsGap").flatMap(WindowGap.init) ?? .small
        switcherOn = defaults.bool(forKey: "windowsSwitcher")
        showsAway = defaults.object(forKey: "windowsAway") as? Bool ?? true
        dragOn = defaults.bool(forKey: "windowsDrag")
    }

    private var theme: Theme { host.defaults.theme }

    // MARK: On and off

    override func start() {
        let defaults = host.defaults
        WindowScreens.dockHides = { defaults.bool(forKey: "dockHides") }
        remember(NSWorkspace.shared.frontmostApplication)
        activations = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { self?.remember(app) }
        }
        follow()
    }

    override func stop() {
        if let activations { NSWorkspace.shared.notificationCenter.removeObserver(activations) }
        activations = nil
        switcher?.stop()
        switcher = nil
        drag?.stop()
        drag = nil
        endOffer()
        (moved, targetRef, targetProcess, lastApp, target, lit, said) = (nil, nil, nil, nil, nil, nil, nil)
        (naming, editing, switcherRefused) = (nil, nil, false)
        snaps = WindowSnaps()
    }

    private func remember(_ app: NSRunningApplication?) {
        if let app, app.processIdentifier != getpid() { lastApp = app.processIdentifier }
    }

    /// The hotkey and the pointer's monitors, as the switches say.
    private func follow() {
        guard isOn else { return }
        if switcherOn, switcher == nil {
            let switcher = WindowSwitcher(theme: { [weak self] in self?.theme ?? .classic }, showsAway: { [weak self] in self?.showsAway ?? true })
            let taken = switcher.start()
            self.switcher = taken ? switcher : nil
            if switcherRefused == taken { switcherRefused = !taken }
        } else if !switcherOn {
            switcher?.stop()
            switcher = nil
            switcherRefused = false
        }
        if dragOn, drag == nil {
            let drag = WindowDragger()
            drag.gap = { [weak self] in self?.gap.points ?? 0 }
            drag.theme = { [weak self] in self?.theme ?? .classic }
            drag.onDrop = { [weak self] in self?.dropped($0) }
            drag.start()
            self.drag = drag
        } else if !dragOn {
            drag?.stop()
            drag = nil
        }
    }

    func set(switcher on: Bool) {
        switcherOn = on
        host.defaults.set(on, forKey: "windowsSwitcher")
        follow()
    }

    func set(showsAway on: Bool) {
        showsAway = on
        host.defaults.set(on, forKey: "windowsAway")
    }

    func set(gap: WindowGap) {
        self.gap = gap
        host.defaults.set(gap.rawValue, forKey: "windowsGap")
    }

    func set(drag on: Bool) {
        dragOn = on
        host.defaults.set(on, forKey: "windowsDrag")
        look()
        follow()
    }

    /// What macOS allows and does, asked without a question.
    func look() {
        guard !isSample else { return }
        let now = (AXIsProcessTrusted(), Capture.allowed, WindowsActions.systemTilesByDragging)
        if trusted != now.0 { trusted = now.0 }
        if pictured != now.1 { pictured = now.1 }
        if systemTiles != now.2 { systemTiles = now.2 }
    }

    // MARK: The card

    override var cardTakesKeys: Bool { true }

    override func opened() {
        guard !isSample else { return }
        look()
        round += 1
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let process = front == getpid() || front == nil ? lastApp : front
        let app = process.flatMap { NSRunningApplication(processIdentifier: $0) }
        (targetProcess, targetRef, lit) = (app?.processIdentifier, nil, nil)
        target = app?.localizedName.map { String($0.prefix(30)) }
        guard trusted, let process = targetProcess else { return }
        let round = round
        Self.queue.async { [weak self] in
            let window = WindowsActions.front(of: process)
            let frame = window.flatMap(AppWindows.frame)
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self, self.isOn, self.round == round, let window else { return }
                self.targetRef = window
                if let frame { self.lit = self.snaps.snap(window, at: frame)?.layout }
            } }
        }
    }

    /// While it offers to undo, a click does that.
    override func pressedLive() -> Bool {
        guard offered != nil else { return false }
        undo()
        return true
    }

    override func closed() {
        round += 1
        (page, said, naming, editing, typed, lit) = (.layouts, nil, nil, nil, "", nil)
        if let moved, isOn { offer(moved.layout, moved.window) }
        moved = nil
    }

    private func tell(_ words: String?) { if said != words { said = words } }

    /// A layout was clicked.
    func put(_ layout: WindowLayout) {
        guard isOn, trusted else { return }
        guard let process = targetProcess else { return tell("There’s no window to move.") }
        endOffer()
        let known = targetRef, round = round
        Self.queue.async { [weak self] in
            let window = known ?? WindowsActions.front(of: process)
            let place = window.map(AppWindows.place)
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self, self.isOn, self.round == round else { return }
                guard let window, let place else { return self.tell("There’s no window to move.") }
                self.targetRef = window
                switch place {
                case let .at(frame): self.put(layout, window, at: frame)
                case .fixed: self.tell("This window can’t be moved. It may be in full screen.")
                case .silent: self.tell("\(self.target ?? "The app") isn’t answering.")
                case .closed:
                    self.targetRef = nil
                    self.tell("That window has closed.")
                }
            } }
        }
    }

    private func put(_ layout: WindowLayout, _ window: AppWindowRef, at frame: CGRect) {
        let plan = snaps.plan(window, layout, at: frame)
        let wanted: CGRect, gap = gap.points
        switch plan {
        case let .back(before): wanted = before
        case .to: wanted = layout.frame(in: WindowScreens.free(of: frame), gap: gap)
        }
        let area = WindowScreens.free(of: wanted)
        move(window, to: wanted, within: area, gap: gap) { widget, result in
            switch result {
            case let .done(got), let .otherSize(got):
                widget.tell(result == .otherSize(got) ? "It won’t take that size, so it is kept on the screen." : nil)
                if case let .to(before) = plan {
                    widget.snaps.record(window, layout, before: before, after: got)
                    // The card may have closed meanwhile.
                    if widget.isOpen { (widget.lit, widget.moved) = (layout, (window, layout)) } else { widget.offer(layout, window) }
                } else {
                    widget.snaps.forget(window)
                    (widget.lit, widget.moved) = (nil, nil)
                }
            case .fixed: widget.tell("This window can’t be moved.")
            case .silent: widget.tell("\(widget.target ?? "The app") isn’t answering.")
            case .closed: widget.tell("That window has closed.")
            }
        }
    }

    private func move(_ window: AppWindowRef, to frame: CGRect, within area: CGRect, gap: CGFloat, then: @escaping @MainActor (WindowsWidget, WindowsActions.Moved) -> Void) {
        Self.queue.async { [weak self] in
            let result = WindowsActions.move(window, to: frame, within: area, gap: gap)
            DispatchQueue.main.async { MainActor.assumeIsolated {
                if let self, self.isOn { then(self, result) }
            } }
        }
    }

    // MARK: The tile's offer

    private func offer(_ layout: WindowLayout, _ window: AppWindowRef) {
        endOffer()
        guard isOn else { return }
        (offered, offeredWindow) = (layout, window)
        live = TileLine<EmptyView>.width(layout.name, "click to undo", mark: 30, theme)
        let ends = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.endOffer() } }
        offerEnds = ends
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.offerLasts, execute: ends)
    }

    private func endOffer() {
        offerEnds?.cancel()
        (offerEnds, offeredWindow) = (nil, nil)
        if offered != nil { offered = nil }
        if live != nil { live = nil }
    }

    private func undo() {
        guard let window = offeredWindow else { return }
        endOffer()
        Self.queue.async { [weak self] in
            let frame = AppWindows.frame(window)
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self, self.isOn, let frame, let snap = self.snaps.snap(window, at: frame) else { return }
                self.snaps.forget(window)
                self.move(window, to: snap.before, within: WindowScreens.free(of: snap.before), gap: 0) { _, _ in }
            } }
        }
    }

    // MARK: Dragging

    /// A dragged window was let go: at an edge, or elsewhere.
    private func dropped(_ drop: WindowDragger.Drop) {
        guard isOn else { return }
        let window = drop.window, gap = gap.points, snap = snaps.snap(window, at: drop.start)
        if let layout = drop.layout {
            let wanted = layout.frame(in: drop.area, gap: gap), before = snap?.before ?? drop.start
            move(window, to: wanted, within: drop.area, gap: gap) { widget, result in
                let got: CGRect
                switch result {
                case let .done(frame), let .otherSize(frame): got = frame
                case .fixed, .silent, .closed: return
                }
                widget.snaps.record(window, layout, before: before, after: got)
                widget.offer(layout, window)
            }
        } else if let snap {
            // Dragged away from where we put it: its former size again.
            snaps.forget(window)
            endOffer()
            let wanted = WindowDragging.former(snap.before.size, of: drop.now, under: drop.pointer)
            move(window, to: wanted, within: drop.area, gap: 0) { _, _ in }
        }
    }

    // MARK: Saved sets

    var mayAdd: Bool { sets.count < WindowSets.most }

    private func keep(_ sets: [WindowSet]) {
        self.sets = sets
        if !isSample { host.defaults.set(WindowSets.data(sets), forKey: "windowsSets") }
    }

    /// The windows as they stand now, under the typed name.
    func save() {
        guard isOn, trusted, naming != nil, let name = WindowSets.name(typed) else { return }
        (naming, typed) = (nil, "")
        gather { widget, windows in
            let screens = WindowScreens.all
            let places = windows.filter { $0.isInPlace && !$0.bundle.isEmpty }.sorted { ($0.depth ?? .max) < ($1.depth ?? .max) }.compactMap { window in
                WindowRoom.screen(of: window.frame, among: screens.map(\.frame)).map { WindowSet.Place(app: window.bundle, screen: $0, frame: window.frame, in: screens[$0].free) }
            }
            guard let sets = WindowSets.adding(name, places, to: widget.sets) else { return widget.tell("There are no windows to save.") }
            widget.keep(sets)
            widget.tell(nil)
        }
    }

    func restore(_ set: WindowSet) {
        guard isOn, trusted else { return }
        endOffer()
        gather { widget, windows in
            let screens = WindowScreens.all
            let open = windows.filter { !$0.isMinimised && !$0.isHidden && $0.depth != nil }.sorted { ($0.depth ?? .max) < ($1.depth ?? .max) }
            guard !screens.isEmpty else { return }
            let moves = WindowSets.match(set.windows, open: open.map(\.bundle)).map { pair -> (OpenWindow, CGRect, CGRect) in
                let place = set.windows[pair.place], area = screens[screens.indices.contains(place.screen) ? place.screen : 0].free
                return (open[pair.window], place.frame(in: area), area)
            }
            Self.queue.async { [weak widget] in
                var done: [OpenWindow] = []
                for (window, frame, area) in moves {
                    switch WindowsActions.move(window.ref, to: frame, within: area, gap: 0) {
                    case .done, .otherSize: done.append(window)
                    default: break
                    }
                }
                // Back to front, so that they lie as they were saved. With Stage Manager that would change the stage for each.
                if !WindowsActions.stageManager { for window in done.reversed() { AppWindows.raise(window.ref, of: window.process) } }
                let count = done.count
                DispatchQueue.main.async { MainActor.assumeIsolated {
                    guard let widget, widget.isOn else { return }
                    widget.tell(WindowSets.said(moved: count, of: set.windows.count))
                } }
            }
        }
    }

    private func gather(_ then: @escaping @MainActor (WindowsWidget, [OpenWindow]) -> Void) {
        WindowsReader.gather(WindowsReader.apps(), WindowsReader.listed()) { [weak self] windows, done in
            if done, let self, self.isOn { then(self, windows) }
        }
    }

    func edit(_ set: WindowSet?) {
        (editing, naming, typed) = (set?.id, nil, set?.name ?? "")
    }

    func rename() {
        if let editing { keep(WindowSets.renaming(editing, typed, in: sets)) }
        (editing, typed) = (nil, "")
    }

    func delete() {
        if let editing { keep(WindowSets.removing(editing, from: sets)) }
        (editing, typed) = (nil, "")
    }

    // MARK: Drawing

    override var opensUp: String? { "Open up after moving a window, to undo it" }
    override var note: String { "Moves windows with Accessibility, as the dock does; pictures need Screen Recording. Only apps and places are saved." }

    override func liveTile(_ look: TileLook) -> AnyView {
        guard let offered else { return tile(look) }
        return AnyView(TileLine(title: offered.name, line: "click to undo", look: look) { LayoutGlyph(layout: offered, theme: look.theme).frame(width: look.size(26), height: look.size(18)) })
    }

    override var cardWidth: CGFloat { shows == .switcher ? WindowsSample.switcherWidth : 320 }
    override func card(_ theme: Theme) -> AnyView {
        if let shows { return AnyView(shows.view(theme)) }
        return AnyView(WindowsCard(widget: self, theme: theme))
    }

    override func settings(_ theme: Theme) -> AnyView? { AnyView(WindowsSettings(widget: self, theme: theme)) }

    // MARK: Made up, and tried

    override class func samples(_ host: WidgetHost) -> [(name: String, widget: Widget)] {
        func sample(_ set: (WindowsWidget) -> Void = { _ in }) -> Widget {
            let widget = WindowsWidget(host)
            widget.isSample = true
            widget.target = "Harbour"
            widget.sets = WindowsSample.sets
            (widget.switcherOn, widget.dragOn) = (true, true)
            set(widget)
            return widget
        }
        return [
            ("layouts", sample()),
            ("moved", sample { widget in
                (widget.lit, widget.offered) = (.leftHalf, .leftHalf)
                widget.live = TileLine<EmptyView>.width("Left half", "click to undo", mark: 30, host.defaults.theme)
            }),
            ("sets", sample { $0.page = .sets }),
            ("new set", sample { ($0.page, $0.sets, $0.naming, $0.typed) = (.sets, [], "", "Writing") }),
            ("switcher", sample { $0.shows = .switcher }),
            ("drag", sample { $0.shows = .drag }),
            ("in trouble", sample { ($0.said, $0.pictured) = ("This window can’t be moved. It may be in full screen.", false) }),
            ("not allowed", sample { $0.trusted = false }),
        ]
    }

    override class func check(_ host: WidgetHost) async -> [String] {
        let defaults = host.defaults, trusted = AXIsProcessTrusted()
        WindowScreens.dockHides = { defaults.bool(forKey: "dockHides") }
        var lines = ["Accessibility \(trusted ? "allowed" : "not allowed"), Screen Recording \(Capture.allowed ? "allowed" : "not allowed")"]
        if trusted {
            let began = ProcessInfo.processInfo.systemUptime
            let apps = WindowsReader.apps(), listed = WindowsReader.listed()
            let windows: [OpenWindow] = await withCheckedContinuation { done in
                WindowsReader.gather(apps, listed) { windows, last in if last { done.resume(returning: windows) } }
            }
            let took = Int(((ProcessInfo.processInfo.systemUptime - began) * 1000).rounded())
            let may = windows.map { WindowsActions.settable($0.ref) }
            lines.append("\(windows.count) windows of \(Set(windows.map(\.process)).count) apps to switch between (\(apps.count) apps asked), in \(took) ms")
            lines.append("\(windows.filter(\.isMinimised).count) minimised, \(windows.filter(\.isHidden).count) of hidden apps, \(windows.filter { $0.number != nil }.count) found in the window list, \(windows.filter(\.isInPlace).count) in their place")
            lines.append("\(may.filter(\.position).count) can be moved, \(may.filter { $0.position && $0.size }.count) moved and resized")
        }
        for (index, screen) in WindowScreens.all.enumerated() {
            let free = screen.free
            lines.append("display \(index + 1): free \(Int(free.width)) × \(Int(free.height)) at \(Int(free.minX)), \(Int(free.minY))")
        }
        lines.append("macOS’s own tiling by dragging to edges: \(WindowsActions.systemTilesByDragging ? "on" : "off"); Stage Manager: \(WindowsActions.stageManager ? "on" : "off")")
        return lines
    }
}

/// The screens, and what of each is free for a window.
@MainActor
enum WindowScreens {
    /// The dock hides until the edge: it takes no room. Told by the widget, from its settings.
    static var dockHides: () -> Bool = { false }

    static var all: [(frame: CGRect, free: CGRect)] {
        let dockHides = dockHides()
        return NSScreen.screens.map { screen in
            let frame = Geometry.global(screen.frame)
            var bar: CGFloat?, dock: CGFloat?
            // Our own bar and dock say what room they take.
            for window in NSApp.windows where window.isVisible {
                let at = Geometry.global(window.frame)
                guard frame.contains(CGPoint(x: at.midX, y: at.midY)) else { continue }
                if let events = window.contentView as? DockEvents {
                    if !dockHides { dock = at.minY + events.capsule.minY }
                } else if window is Tile, (Tile.covers - 1 ... Tile.covers + 1).contains(window.level.rawValue), at.height <= 40, abs(at.minY - frame.minY) < 1 {
                    bar = max(bar ?? at.maxY, at.maxY)
                }
            }
            return (frame, WindowRoom.free(visible: Geometry.global(screen.visibleFrame), barBottom: bar, dockTop: dock))
        }
    }

    /// The free area of the screen a window is on.
    static func free(of window: CGRect) -> CGRect {
        let screens = all
        return WindowRoom.screen(of: window, among: screens.map(\.frame)).map { screens[$0].free } ?? window
    }
}
