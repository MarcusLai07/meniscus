// Wires the engine to the surface.

import AppKit
import BarModel
import Engine

@MainActor
final class AppController: NSObject, NSApplicationDelegate {
    /// The same file either way: as an app it is our own, which can't be opened as a suite.
    private let defaults = Bundle.main.bundleIdentifier == "com.marcuslai.Meniscus"
        ? .standard : UserDefaults(suiteName: "com.marcuslai.Meniscus") ?? .standard
    private let observer = Observer()
    private lazy var refusals = Refusals(defaults: defaults)
    private let windows = WindowWatch()
    private lazy var actuator = Actuator(observer: observer)
    private let battery = BatteryRecorder(directory: FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Meniscus"))
    private var surface: Surface!
    private var displays: [DisplayInfo] = []
    private var themeTimer: Timer?
    private let selection = MenuSelection()
    private var keyMonitor: Any?
    private var menuOwners: Set<pid_t> = []
    private var missionControl = false
    /// The "⋯" menu last opened. Menu items hold their target weakly, so it is kept here
    /// until the next one, in case AppKit sends the chosen action after the menu closes.
    private var appMenus: AppMenusMenu?
    private let privacy = PrivacyWatch()
    private lazy var gatherer = Gatherer(observer: observer, actuator: actuator)
    private lazy var clock = ClockModel(defaults: defaults)
    private lazy var settings = SettingsWindow(clock: clock)
    private var music: Music?
    private lazy var widgets = WidgetCenter(defaults: defaults, clock: clock)
    private lazy var timeline = DayTimeline(clock: clock)
    private lazy var visualizer = Visualizer()
    /// Told of windows by `windows`, so it looks by itself only now and then.
    private let desktops = DesktopsWatch(every: 30)
    /// Pictures of items for the settings window, from its last capture.
    private var settingsPictures: [ItemID: CGImage] = [:]
    /// What sat left of each item read on the bar since the start (`Order.remember`): one macOS later has no room for is
    /// still known.
    private var leftOf: [ItemID: [ItemID]] = [:]
    /// Whether another app recorded when last asked (`isRecording`), and when the answer came; nil while one is awaited.
    private var recorded: (anyone: Bool, at: Date)? = (false, .distantPast)
    /// A hidden item shown while its menu is open (D4): back under its cover once a menu has
    /// opened and closed again, or after `uncoverTimeout` if none opened.
    private var uncovering: (id: ItemID, seen: Bool, fallback: DispatchWorkItem)?
    private static let uncoverTimeout: TimeInterval = 4
    /// How many icons the reveal bar lists.
    private var revealed = 0
    /// Their pictures, while it is open.
    private var revealPictures: [ItemID: Capture.Glyph] = [:]
    /// macOS's overflow, open so that the reveal bar can list what it holds, until that closes.
    private var letOut: (display: UInt32, since: Date, seen: Bool, closing: Bool)? { didSet { coverLetOut() } }
    /// The overflow didn't open by itself for this reveal bar: it has the « again.
    private var overflowStuck = false
    /// The bar was read once, with whatever an earlier run left open.
    private var tidied = false

    /// What the person wants hidden (2b), as JSON under `wishes`.
    private var wishes: Wishes {
        get {
            guard let data = defaults.data(forKey: "wishes"),
                  let wishes = try? JSONDecoder().decode(Wishes.self, from: data) else { return Wishes() }
            return wishes
        }
        set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: "wishes")
        }
    }

    /// Moves hidden items to the left end of the bar (4.9). Off, they are covered where they are.
    private var gatherHidden: Bool { defaults.object(forKey: "gatherHidden") as? Bool ?? true }

    /// How much of the app's menus shows. `collapseMenus` is the older setting, on or off.
    private var appMenusShown: AppMenus {
        defaults.string(forKey: "appMenus").flatMap(AppMenus.init) ?? (defaults.object(forKey: "collapseMenus") as? Bool == false ? .all : .first)
    }

    private var workspacesPlace: WorkspacesPlace { .read(defaults) }

    private func side(_ key: String, _ start: ShelfSide) -> ShelfSide { defaults.string(forKey: key).flatMap(ShelfSide.init) ?? start }

    /// Where each widget shows now (docs/DOCK.md, "Widgets at the dock"): at the dock only while that is on; until then the
    /// song and the desktops on the bar, and today at the left edge.
    private var musicShown: MusicLook { musicLook == .dock && dock == nil ? .pill : musicLook }
    private var timelineShown: TimelineEdge { timelineEdge == .dock && dock == nil ? .left : timelineEdge }
    private var workspacesOnBar: Bool { workspacesPlace == .bar || workspacesPlace == .dock && dock == nil }

    private var timelineEdge: TimelineEdge { defaults.string(forKey: "timeline").flatMap(TimelineEdge.init) ?? .left }

    /// Off until the person turns it on, since it hears what every app plays.
    private var visualizerLook: VisualizerLook { defaults.string(forKey: "visualizer").flatMap(VisualizerLook.init) ?? .off }

    private var musicLook: MusicLook { defaults.string(forKey: "musicLook").flatMap(MusicLook.init) ?? .off }
    /// While the switch `dock` is on (docs/DOCK.md). Off until the person turns it on.
    private var dock: DockController?
    /// Waiting in Settings › Dock for the hotkey's key, with every hotkey off meanwhile, so that one another app holds reaches it.
    private var recorder: Any?
    private var hotkeysOff: HotkeysOff?
    /// The stored hotkey macOS refused, so that it isn't tried every 2 s.
    private var refusedHotkey: DockHotkey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needs nothing of the bar, so it can run beside another menu bar manager.
        if let index = CommandLine.arguments.firstIndex(of: "--music") {
            return MusicAlone.start(Array(CommandLine.arguments.dropFirst(index + 1)), defaults: defaults)
        }
        if let index = CommandLine.arguments.firstIndex(of: "--workspaces") {
            return WorkspacesAlone.start(Array(CommandLine.arguments.dropFirst(index + 1)), defaults: defaults)
        }
        if let index = CommandLine.arguments.firstIndex(of: "--dock") {
            return DockAlone.start(Array(CommandLine.arguments.dropFirst(index + 1)), defaults: defaults)
        }
        if let index = CommandLine.arguments.firstIndex(of: "--visualizer") {
            return VisualizerAlone.start(Array(CommandLine.arguments.dropFirst(index + 1)), defaults: defaults)
        }
        if let index = CommandLine.arguments.firstIndex(of: "--panels") {
            let folder = CommandLine.arguments.dropFirst(index + 1).first ?? "."
            func after(_ word: String) -> String? { CommandLine.arguments.firstIndex(of: word).flatMap { CommandLine.arguments.dropFirst($0 + 1).first } }
            // `--share 2/6`: the second of six runs that draw them together. `--named dock,tray`: those whose names have one of these.
            if let share = after("--share")?.split(separator: "/").compactMap({ Int($0) }), share.count == 2, share[1] > 0, 1 ... share[1] ~= share[0] { PanelPictures.share = (share[0] - 1, share[1]) }
            PanelPictures.named = after("--named")?.split(separator: ",").map(String.init) ?? []
            // `--only system,calls`: just those widgets' pictures.
            if let only = CommandLine.arguments.firstIndex(of: "--only") {
                PanelPictures.saveWidgets(to: folder, CommandLine.arguments.dropFirst(only + 1).first?.split(separator: ",").compactMap { WidgetKind(rawValue: String($0)) } ?? [])
            } else { PanelPictures.save(to: folder) }
            return NSApp.terminate(nil)
        }
        if let index = CommandLine.arguments.firstIndex(of: "--check") { return checkWidget(CommandLine.arguments.dropFirst(index + 1).first) }
        if CommandLine.arguments.contains("--update") { return Updates.printLatest() }
        // Without Accessibility the dock can't start: a Dock that a crashed run left hidden comes back first, whatever the switch.
        if !AXIsProcessTrusted() { DockController.putBackLeftover(defaults) }
        if !AXIsProcessTrusted(), CalendarReader.opensItself { return waitForAccess() }
        guard AXIsProcessTrusted() else {
            print("""
            Meniscus needs Accessibility to read the menu bar. Allow the app you run it from \
            under System Settings › Privacy & Security › Accessibility, then start it again.
            """)
            NSApp.terminate(nil)
            return
        }
        actuator.dryRun = ProcessInfo.processInfo.environment["MENISCUS_DRY_RUN"] == "1"
        if CommandLine.arguments.contains("--plan") { return printPlan() }
        if let index = CommandLine.arguments.firstIndex(of: "--menus") { return printMenus(CommandLine.arguments.dropFirst(index + 1).first) }
        if let index = CommandLine.arguments.firstIndex(of: "--pictures") { return savePictures(to: CommandLine.arguments.dropFirst(index + 1).first) }
        if CommandLine.arguments.contains("--lights") { return printLights() }

        // Before anything reads the look or the clock's face.
        defaults.meetLiquid()
        surface = Surface(theme: defaults.theme, clock: clock)
        surface.menus = appMenusShown
        surface.wishes = wishes
        // MENISCUS_LIGHTS=always shows the lights widget with nothing in use, to see where it goes.
        surface.alwaysShowLights = ProcessInfo.processInfo.environment["MENISCUS_LIGHTS"] == "always"
        surface.onAction = { [weak self] action, snapshot in self?.handle(action, on: snapshot) }
        // The dock's own closes as one of the bar's opens.
        surface.onPanelOpened = { [weak self] in
            self?.dock?.closePanels()
            self?.widgets.close()
        }
        // Later, when what closed it has begun.
        surface.onPanelClosed = { [weak self] in
            self?.overflowStuck = false
            DispatchQueue.main.async { self?.followOverflow() }
        }
        surface.onMenus = { [weak self] snapshot, cover in self?.openMenus(on: snapshot, cover: cover) }
        surface.onTitle = { [weak self] snapshot, index in self?.openTitle(index, on: snapshot) }
        surface.onReveal = { [weak self] snapshot, run in
            self?.foldMusic()
            if self?.surface.revealOpen == snapshot.display.id { self?.surface.closePanel() } else { self?.reveal(on: snapshot, under: run) }
        }
        // MENISCUS_MUSIC_TRIAL=1: a silent page in a session that is thrown away, to try it.
        let music = Music(defaults: defaults, trial: ProcessInfo.processInfo.environment["MENISCUS_MUSIC_TRIAL"] == "1")
        self.music = music
        surface.music = music.model
        music.theme = surface.theme
        music.onPill = { [weak self] in self?.surface.musicChanged() }
        music.onSettings = { [weak self] in self?.openSettings() }
        surface.onMusic = { [weak self] snapshot, pill in
            self?.surface.closePanel()
            self?.widgets.close()
            self?.music?.toggle(under: pill, on: snapshot.display)
        }
        music.onOpen = { [weak self] in self?.openMusicAtPointer() }
        music.onLook = { [weak self] in
            self?.followShelf()
            if self?.settings.isOpen == true { self?.refreshSettings() }
        }
        surface.onMusicMoved = { [weak self] snapshot, pill in self?.music?.follow(pill, on: snapshot.display) }
        music.look = musicShown
        listenToWidgets()
        desktops.onChange = { [weak self] tiles in self?.surface.update(desktops: tiles) }
        desktops.onStuck = { NSSound.beep() }
        surface.onWorkspaces = { [weak self] in self?.handle($0) }
        followDesktops()
        timeline.model.openCalendar = CalendarReader.open
        timeline.model.openSettings = { [weak self] in self?.openSettings() }
        timeline.model.setEdge = { [weak self] in self?.set(timeline: $0) }
        timeline.model.setOpacity = { [weak self] opacity in self?.change { $0.opacity = opacity } }
        followTimeline()
        followVisualizer()
        timeline.dockRoom = { [weak self] id in self?.dock?.room(on: id) }
        music.dockRoom = { [weak self] id in self?.dock?.room(on: id) }
        // A Dock hidden by a run that ended without stopping comes back, unless the dock carries on with it.
        if !defaults.bool(forKey: "dock") { DockController.putBackLeftover(defaults) }
        followDock()
        widgets.read()
        Microphone.shared.takeUpLeftover()
        privacy.onChange = { [weak self] state in self?.surface.update(lights: state) }
        selection.onChange = { [weak self] pid, index in self?.selectionChanged(pid: pid, index: index) }
        // Control-F2 moves the keyboard into the bar and ⇧⌘/ opens Help's search; either way
        // the highlight may go under our cover (007 H).
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if (event.keyCode == 120 && flags.contains(.control)) || (event.keyCode == 44 && flags.contains([.command, .shift])) {
                self?.watchSelection()
            }
        }
        observer.onChange = { [weak self] snapshots in
            if let self { Order.remember(snapshots, in: &self.leftOf) }
            self?.windows.readNow()
            self?.surface.update(snapshots: snapshots)
            self?.tidyOverflow()
            self?.followOverflow()
            self?.gatherer.consider()
            if self?.settings.isOpen == true { self?.refreshSettings() }
        }
        observer.onRefused = { [weak self] in self?.refusals.refused(by: $0) }
        refusals.isClear = { [weak self] in self?.askWhetherUnused($0) }
        windows.onChange = { [weak self] state in self?.windowsChanged(state) }
        windows.onWindows = { [weak self] in self?.desktops.windowsMoved() }
        gatherer.ourWindows = { [weak self] in self?.surface.allWindows ?? [] }
        gatherer.others = { [weak self] in self?.windows.state.others ?? [] }
        // Not while a menu, a panel, Mission Control or the settings window is open, and only
        // on a bar that is in its place. Nor while another app records or a camera is in use: someone on a call
        // keeps still without being away, and may be sharing the screen.
        gatherer.isClear = { [weak self] bar in
            guard let self, !self.settings.isOpen, !self.surface.panelOpen, self.letOut?.display != bar.display.id, self.music?.model.browsing != true else { return false }
            guard !self.privacy.state.camera, !self.isRecording() else { return false }
            let state = self.windows.state
            guard state.menuOwners.isEmpty, !state.missionControl else { return false }
            return Layout.barPlace(of: bar.display.frame, bars: state.bars, displays: self.displays.map(\.frame)) == .home(dy: 0)
        }
        gatherer.isUnused = { [weak self] in
            guard let self else { return true }
            return self.windows.state.menuOwners.isEmpty && self.letOut == nil && self.uncovering == nil && self.surface.revealOpen == nil
        }
        gatherer.onOverflow = { [weak self] _ in self?.coverLetOut() }
        gatherer.onSettled = { [weak self] ids in
            guard let self else { return }
            var wishes = self.wishes
            for id in ids { wishes.homes[id] = nil }
            self.wishes = wishes
        }
        gatherer.onArranged = { [weak self] order in
            self?.wishes.order = order
            if self?.settings.isOpen == true { self?.refreshSettings() }
        }
        gatherer.gather = gatherHidden
        gatherer.update(wishes: wishes)
        battery.onChange = { [weak self] in
            guard let self else { return }
            self.surface.update(battery: self.battery.latest, history: self.battery.history.samples)
        }

        displays = Geometry.displays(barWindows: WindowWatch.read().state.bars, previous: [])
        windows.update(displays: displays.map(\.frame))
        windows.start()
        observer.start(displays: displays)
        battery.start()
        privacy.start()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.reloadDisplays() } }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.windows.readNow()
                self?.surface.desktopChanged()
            }
        }
        // The theme can also be set from outside: defaults write com.marcuslai.Meniscus theme nord
        themeTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.readPreferences() }
        }
        Updates.shared.onTrouble = { [weak self] in
            self?.settings.model.page = .general
            self?.openSettings()
        }
        Updates.shared.start()
        print("Meniscus running: theme \(surface.theme.name), \(displays.count) display(s), battery \(battery.available ? "yes" : "no")")
    }

    /// Opened as an app, there is no terminal to say it in: macOS asks, and the bar starts once it is
    /// allowed.
    private func waitForAccess() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        // It may be allowed already and macOS couldn't tell, as after a login: then this process never hears of it.
        refusals = Refusals(defaults: defaults, untrusted: CommandLine.arguments.count == 1)
        themeTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            guard AXIsProcessTrusted() else { return }
            timer.invalidate()
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refusals = Refusals(defaults: self.defaults)
                self.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
            }
        }
    }

    /// Nothing is open, plays, moves, records or waits on the person, which starting anew would end. Asked afresh, since what
    /// `isRecording` knows is only for who asks all the time.
    private func askWhetherUnused(_ done: @escaping (Bool) -> Void) {
        func isUnused() -> Bool {
            !settings.isOpen && !surface.panelOpen && dock?.isPanelOpen != true && NSApp.modalWindow == nil
                && !widgets.isBusy && !gatherer.moving && windows.state.menuOwners.isEmpty && NSEvent.pressedMouseButtons == 0
                && music?.model.playback.playing != true && music?.model.browsing != true
                && !privacy.state.camera && !Updates.shared.state.isBusy
        }
        guard isUnused(), privacy.state.microphone else { return done(isUnused()) }
        DispatchQueue.global(qos: .utility).async {
            let anyone = Microphone.anyoneRecording()
            DispatchQueue.main.async { MainActor.assumeIsolated { done(!anyone && isUnused()) } }
        }
    }

    private func readPreferences() {
        surface.theme = defaults.theme
        music?.theme = surface.theme
        music?.look = musicShown
        surface.menus = appMenusShown
        surface.wishes = wishes
        followDesktops()
        followTimeline()
        followVisualizer()
        followDock()
        followShelf()
        widgets.read()
        gatherer.gather = gatherHidden
        gatherer.update(wishes: wishes)
    }

    /// Reads the desktops only while the widget is on.
    private func followDesktops() {
        if workspacesOnBar { return desktops.start() }
        desktops.stop()
        surface.update(desktops: [])
    }

    private func followTimeline() {
        timeline.theme = surface.theme
        timeline.display = defaults.string(forKey: "timelineDisplay")
        timeline.edge = timelineShown
    }

    /// What is at the dock, and where the rest shows meanwhile.
    private func followShelf() {
        music?.look = musicShown
        followDesktops()
        followTimeline()
        widgets.theme = surface.theme
        widgets.isDockOn = dock != nil
        guard let dock else { return }
        let display = NSScreen.screens.first { $0.uuid == defaults.string(forKey: "timelineDisplay") } ?? NSScreen.screens.first
        dock.shelfChoice = ShelfChoice(desktops: workspacesPlace == .dock ? side("workspacesSide", .left) : nil,
                                       music: musicLook == .dock ? side("musicSide", .right) : nil,
                                       timeline: timelineEdge == .dock ? display.map(Geometry.id(of:)) : nil,
                                       tray: widgets.tray, traySide: widgets.side)
    }

    /// What the widgets of the tray ask and tell (docs/WIDGETS.md).
    private func listenToWidgets() {
        surface.widgets = widgets
        surface.onWidgetsMoved = { [weak self] in DispatchQueue.main.async { self?.widgets.settle() } }
        widgets.onTray = { [weak self] in self?.followShelf() }
        widgets.onStrip = { [weak self] in
            guard let self else { return }
            self.surface.strip = self.widgets.strip
        }
        widgets.spot = { [weak self] kind, display in
            self?.dock?.shelf.anchor(kind, on: display).map(WidgetSpot.dock) ?? self?.surface.widgetFrame(kind, on: display)
        }
        widgets.onOpen = { [weak self] in
            self?.dock?.closePanels()
            self?.closePanels()
        }
        widgets.onCard = { [weak self] in self?.dock?.cardChanged() }
        widgets.onWaits = { [weak self] in self.map { $0.dock?.call(for: $0.widgets.waits) } }
        widgets.onSettings { [weak self] kind in
            self?.settings.model.widget = kind.map(WidgetEntry.tray)
            self?.settings.model.page = .widgets
            self?.openSettings()
        }
        settings.model.widgets = widgets
    }

    /// `--check KIND`: tries one widget's connection, prints how it went in counts, and quits. Draws nothing and asks nothing.
    private func checkWidget(_ name: String?) {
        let kinds = WidgetKind.allCases.filter { name == nil || $0.rawValue == name }
        guard !kinds.isEmpty else {
            print("widgets: \(WidgetKind.allCases.map(\.rawValue).joined(separator: " "))")
            return NSApp.terminate(nil)
        }
        Task { @MainActor in
            for kind in kinds {
                for line in await kind.type.check(WidgetHost(defaults: defaults, clock: clock)) { print("\(kind.rawValue): \(line)") }
            }
            NSApp.terminate(nil)
        }
    }

    private func followVisualizer() {
        visualizer.onHindrance = { [weak self] in
            if self?.settings.isOpen == true { self?.refreshSettings() }
        }
        visualizer.theme = surface.theme
        visualizer.look = visualizerLook
    }

    /// The dock with the switch, its size, its hiding and the bar's theme. Started once, and let go when the switch goes off.
    private func followDock() {
        guard defaults.bool(forKey: "dock") else {
            if dock != nil { stopRecording() }
            dock?.stop()
            dock = nil
            refusedHotkey = nil
            followShelf()
            return
        }
        // MENISCUS_DOCK_TALKS=1 prints its counts, as `--dock` does.
        let dock = self.dock ?? DockController(defaults: defaults, keepsList: true, talks: ProcessInfo.processInfo.environment["MENISCUS_DOCK_TALKS"] == "1")
        dock.onRoom = { [weak self] in
            self?.timeline.dockMoved()
            self?.music?.dockMoved()
        }
        dock.onBringsForward = { [weak self] in self?.closePanels() }
        dock.onPanel = { [weak self] in self?.closePanels() }
        dock.theme = surface.theme
        dock.size = Dock.size(stored: defaults.object(forKey: "dockSize") as? Double)
        dock.hides = defaults.bool(forKey: "dockHides")
        dock.comesUp = defaults.dockComesUp
        dock.noticeChoice = defaults.noticeChoice
        let hotkey = DockHotkey.read(defaults.data(forKey: "dockHotkey"))
        if dock.hotkey != hotkey, hotkey != refusedHotkey, !dock.use(hotkey) { refusedHotkey = hotkey }
        guard self.dock == nil else { return }
        self.dock = dock
        dock.shelf.music = music?.model
        dock.shelf.widgets = widgets
        dock.shelf.onPlaced = { [weak self] in DispatchQueue.main.async { self?.widgets.settle() } }
        // One that hangs from the bar has no need of the dock.
        dock.card = { [weak self, weak dock] in
            guard let open = self?.widgets.open, dock?.shelf.anchor(open.kind, on: open.display) != nil else { return nil }
            return open.display
        }
        dock.shelf.timeline = (timeline.model, clock)
        dock.shelf.onMusic = { [weak self] frame, display in
            self?.surface.closePanel()
            self?.widgets.close()
            self?.music?.toggle(under: frame, on: display)
        }
        dock.shelf.onMusicMoved = { [weak self] frame, display in self?.music?.follow(frame, on: display) }
        dock.player = { [weak self] in
            guard let music = self?.music, music.look == .dock, music.model.browsing, let (_, display) = self?.dock?.shelf.musicPlace else { return nil }
            return (music.window, display.id)
        }
        dock.shelf.onWorkspaces = { [weak self, weak dock] action in
            guard case let .go(id) = action else { return self?.handle(action) ?? () }
            self?.closePanels()
            dock?.goToDesktop(id)
        }
        dock.start(takingRealDock: true)
        dock.call(for: widgets.waits)
        followShelf()
    }

    /// Settings › Dock from the settings and the dock now, keeping what the page is in the middle of.
    private func dockSettings(from before: SettingsDock) -> SettingsDock {
        guard defaults.bool(forKey: "dock") else { return SettingsDock(size: Double(Dock.size(stored: defaults.object(forKey: "dockSize") as? Double)), hides: defaults.bool(forKey: "dockHides"), comesUp: defaults.dockComesUp, notices: defaults.noticeChoice, hotkey: DockHotkey.read(defaults.data(forKey: "dockHotkey"))) }
        var page = before
        page.on = true
        page.size = Double(Dock.size(stored: defaults.object(forKey: "dockSize") as? Double))
        page.hides = defaults.bool(forKey: "dockHides")
        (page.comesUp, page.notices) = (defaults.dockComesUp, defaults.noticeChoice)
        page.hotkey = dock?.hotkey ?? DockHotkey.read(defaults.data(forKey: "dockHotkey"))
        if let dock, dock.hotkeyTaken, page.taken == nil { page.taken = dock.hotkey.label }
        page.hiddenAlready = dock?.realDock == .asItIs
        return page
    }

    private func recordHotkey() {
        stopRecording()
        settings.model.state.dock.recording = true
        hotkeysOff = HotkeysOff()
        recorder = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.recorded(event) == true ? nil : event
        }
    }

    private func stopRecording() {
        if let recorder { NSEvent.removeMonitor(recorder) }
        recorder = nil
        hotkeysOff = nil
        if settings.model.state.dock.recording { settings.model.state.dock.recording = false }
    }

    /// Whether the key was the recorder's: only keys for the Settings window are, and `DockHotkey.recording` says what to do.
    private func recorded(_ event: NSEvent) -> Bool {
        guard settings.owns(event) else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let signs: [(NSEvent.ModifierFlags, MenuShortcut.Modifiers)] = [(.control, .control), (.option, .option), (.shift, .shift), (.command, .command)]
        let held = signs.filter { flags.contains($0.0) }.reduce(into: MenuShortcut.Modifiers()) { $0.insert($1.1) }
        let hotkey = DockHotkey(key: Int(event.keyCode), name: Self.keyName(event), modifiers: held.rawValue)
        switch DockHotkey.recording(hotkey) {
        case .cancel:
            stopRecording()
            return true
        case .passOn: return false
        case .refuse:
            NSSound.beep()
            return true
        case .take: break
        }
        stopRecording()
        if dock?.use(hotkey) == true {
            defaults.set(try? JSONEncoder().encode(hotkey), forKey: "dockHotkey")
            settings.model.state.dock.taken = nil
        } else {
            settings.model.state.dock.taken = hotkey.label
        }
        refreshSettings()
        return true
    }

    /// The key in capitals, Space, or its code for one that types nothing.
    private static func keyName(_ event: NSEvent) -> String {
        let char = event.charactersIgnoringModifiers ?? ""
        if char == " " { return "Space" }
        guard char.unicodeScalars.count == 1, let scalar = char.unicodeScalars.first, !CharacterSet.controlCharacters.contains(scalar),
              !(0xE000 ... 0xF8FF).contains(scalar.value) else { return "Key \(event.keyCode)" }
        return char.uppercased()
    }

    private func set(timeline edge: TimelineEdge) {
        defaults.set(edge.rawValue, forKey: "timeline")
        followShelf()
        if settings.isOpen { refreshSettings() }
    }

    private func handle(_ action: WorkspacesAction) {
        switch action {
        case let .go(id):
            closePanels()
            desktops.go(to: id)
        case .stay:
            closePanels()
        case .missionControl:
            closePanels()
            DesktopsWatch.openMissionControl()
        case .hide:
            WorkspacesPlace.off.write(defaults)
            followShelf()
            if settings.isOpen { refreshSettings() }
        case .settings: openSettings()
        case .quit: NSApp.terminate(nil)
        }
    }

    /// `--plan`: read the bar once, print what would be drawn where, and quit. Draws nothing.
    private func printPlan() {
        let state = WindowWatch.read().state
        displays = Geometry.displays(barWindows: state.bars, previous: [])
        let theme = defaults.theme
        func short(_ r: CGRect) -> String { "x \(Int(r.minX))–\(Int(r.maxX)) y \(Int(r.minY)) h \(Int(r.height))" }
        print("theme \(theme.name); bar windows \(state.bars.map(short)); Mission Control \(state.missionControl); others' windows on a bar \(state.others.map(short))")
        if let sample = BatteryRecorder.read() { print("battery \(sample.percent)% \(String(format: "%.1f", sample.watts)) W charging \(sample.charging)") }
        if let power = BatteryRecorder.power() {
            print("  from \(power.source): Mac \(power.system) W, adapter \(power.adapter.map { "\($0.watts) of \($0.limit ?? 0) W" } ?? "none"), battery \(power.battery) W, "
                + "\(power.temperature.map { "\($0) °C" } ?? "no temperature"), \(power.cycles ?? 0) cycles")
        }
        let desktops = self.desktops.readOnce()
        observer.onChange = { snapshots in
            for snapshot in snapshots {
                let d = snapshot.display
                print("\ndisplay \(d.id) \(short(d.frame)) bar \(d.barHeight) notch \(d.notch.map { "\($0)" } ?? "none") focused \(snapshot.focused)")
                func span(_ range: ClosedRange<CGFloat>?) -> String {
                    range.map { "\(Int($0.lowerBound))–\(Int($0.upperBound))" } ?? "none"
                }
                print("  menus \(span(snapshot.menus)), app's own \(span(snapshot.appMenus)) \(snapshot.menusSource.map { "\($0)" } ?? "")")
                if let bar = self.observer.menuBars[d.id] {
                    print("  menu bar of pid \(bar.pid): \(bar.titles.count) titles, Help is title \(bar.help.map(String.init) ?? "none")")
                }
                let cover = Plan.menusCover(snapshot, theme: theme)
                let runs = Arrange.hiddenRuns(snapshot, wishes: self.wishes, theme: theme)
                for item in snapshot.items {
                    print("  item \(short(item.frame)) \(item.source) \(item.kind) \(item.id)")
                }
                if snapshot.focused {
                    print("  next move: \(Order.next(snapshot, wishes: self.wishes, gather: self.gatherHidden).map { "\($0.item) \($0.side) \($0.anchor)" } ?? "none")")
                }
                let run = Plan.statusRun(snapshot)
                let pill = run.map { Plan.pillFrame(snapshot, run: $0, theme: theme) }
                print("  pill \(pill.map(short) ?? "none") over \(run?.items.map { "\($0.kind)" } ?? [])")
                print("  menus cover \(cover.map { "\(short($0.rect)) titles \($0.titles.count) button \($0.button.map(short) ?? "none")" } ?? "none")")
                if !snapshot.itemsComplete { print("  some of this bar's items are unknown: it was never read, and the other bar has overflow") }
                print("  hidden: \(self.wishes.hidden.count) wished, covers \(runs.map { "\(short($0.rect)) over \($0.items.count)" })")
                if let end = Arrange.menusEnd(snapshot, cover: cover, theme: theme) {
                    let free = Arrange.freeSpans(snapshot, theme: theme, menusEnd: end, pill: pill, others: state.others)
                    print("  free after the menus \(free.map { "\(Int($0.lowerBound))–\(Int($0.upperBound))" })")
                    let slot = Arrange.place(width: LightsView.width(LightsState(microphone: true, camera: true)),
                                             in: free, snapshot: snapshot, theme: theme)
                    print("  lights widget (both on) \(slot.map(short) ?? "nowhere: waits")")
                    let tiles = DesktopsWatch.tiles(desktops, on: d.id)
                    let strip = Arrange.place(widgets: [DesktopStrip.widths(tiles)], in: free, snapshot: snapshot, theme: theme)[0]
                    print("  workspaces (\(tiles.count) desktops, \(DesktopStrip.widths(tiles).map { Int($0) }) pt) \(strip.map(short) ?? "nowhere: waits")")
                    let sizes = MusicPillView.widths(String(repeating: "Title ", count: 10), theme)
                    let music = Arrange.place(widgets: [sizes], in: free, snapshot: snapshot, theme: theme)[0]
                    print("  music pill (long title, \(sizes.map { Int($0) }) pt) \(music.map(short) ?? "nowhere: waits")")
                } else {
                    print("  free after the menus: unknown, menus not read")
                }
                for shape in Plan.backdrop(snapshot, theme: theme, pill: pill, cover: cover?.rect, runs: runs) {
                    print("  shape \(shape.id) \(short(shape.rect))")
                }
            }
            NSApp.terminate(nil)
        }
        observer.start(displays: displays)
    }

    /// `--menus [BUNDLE-ID]`: read an app's menus as the "⋯" menu would (the front app's by
    /// default), print counts and timings, and quit. Names stay out: entries can name documents.
    private func printMenus(_ bundle: String?) {
        let app = bundle.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }
            ?? NSWorkspace.shared.frontmostApplication
        guard let pid = app?.processIdentifier else { return NSApp.terminate(nil) }
        var start = Date()
        func ms() -> Int {
            defer { start = Date() }
            return Int(Date().timeIntervalSince(start) * 1000)
        }
        let titles = MenuReader.titles(pid: pid)
        print("pid \(pid): \(titles.count) titles in \(ms()) ms, \(titles.filter { $0.frame.width == 0 }.count) without room on the bar, "
            + "\(app?.isActive == true ? "in front" : "not in front")")
        for (index, title) in titles.enumerated().dropFirst() {
            let entries = MenuReader.entries(under: title.element)
            let took = ms()
            let shown = MenuEntries.tidy(entries.map { (entry: $0.entry, payload: 0) }).map(\.entry)
            let other = entries.filter { $0.entry.kind == .other }.count
            let skipped = other > 0 ? ", \(other) it can't show" : ""
            print("  title \(index)\(index == titles.count - 1 ? " (Help)" : ""): "
                + "\(entries.count) entries in \(took) ms; shows \(shown.count): "
                + "\(shown.filter { $0.shortcut != nil }.count) shortcuts, \(shown.filter(\.alternate).count) alternates, "
                + "\(shown.filter(\.hasSubmenu).count) submenus, \(shown.filter { !$0.enabled }.count) reported disabled, "
                + "\(shown.filter(\.checked).count) checked\(skipped)")
        }
        NSApp.terminate(nil)
    }

    /// `--pictures [DIR]`: one capture of the focused bar, cut into items as the reveal bar
    /// does; prints their sizes and saves them as PNGs when given a folder. Changes nothing.
    private func savePictures(to folder: String?) {
        guard Capture.allowed else {
            print("Screen Recording is not allowed for this process: the reveal bar would show app icons.")
            return NSApp.terminate(nil)
        }
        observer.onChange = { [weak self] snapshots in
            guard let self, let focused = snapshots.first(where: \.focused) else { return }
            self.observer.onChange = nil
            let items = focused.items.filter(Wishes.canHide)
            let frames = Dictionary(items.map { ($0.id, $0.frame) }, uniquingKeysWith: { first, _ in first })
            let start = Date()
            Capture.pictures(of: frames, on: focused.display, ink: RGBA(0xFFFFFF)) { pictures in
                print("display \(focused.display.id): \(pictures.count) of \(items.count) items pictured in "
                    + "\(Int(Date().timeIntervalSince(start) * 1000)) ms")
                for (index, item) in items.enumerated() {
                    guard let picture = pictures[item.id] else {
                        print("  item \(index): no picture")
                        continue
                    }
                    print("  item \(index): \(Int(item.frame.width)) pt wide, \(picture.width)×\(picture.height) px")
                    if let folder {
                        let url = URL(fileURLWithPath: folder).appendingPathComponent("item-\(index).png")
                        let rep = NSBitmapImageRep(cgImage: picture)
                        try? rep.representation(using: .png, properties: [:])?.write(to: url)
                    }
                }
                NSApp.terminate(nil)
            }
        }
        observer.start(displays: Geometry.displays(barWindows: WindowWatch.read().state.bars, previous: []))
    }

    /// `--lights`: prints whether a microphone or a camera is in use, and every change for 20 s.
    private func printLights() {
        privacy.onChange = { state in print("microphone \(state.microphone ? "in use" : "idle"), camera \(state.camera ? "in use" : "idle")") }
        privacy.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { NSApp.terminate(nil) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // First: the macOS Dock back as it was, whatever else fails.
        dock?.stop()
        DockAlone.stop()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        music?.stop()
        widgets.stop()
        visualizer.look = .off
        selection.stop()
        gatherer.stop()
        if letOut != nil || gatherer.expanded != nil { actuator.closeOverflowNow() }
        battery.stop()
        observer.stop()
        windows.stop()
    }

    private func windowsChanged(_ state: WindowState) {
        if missionControl, !state.missionControl { desktops.desktopsMayHaveChanged() }
        missionControl = state.missionControl
        surface.update(windows: state)
        let frames = displays.map(\.frame)
        let shown = displays.filter { Layout.barPlace(of: $0.frame, bars: state.bars, displays: frames) != .away }
        observer.update(barsShown: Set(shown.map(\.id)), of: Set(displays.map(\.id)))
        // A menu of the front app opened: its title is highlighted, maybe under our cover.
        if let front = observer.frontBar?.pid, state.menuOwners.contains(front), !menuOwners.contains(front) {
            watchSelection()
        }
        menuOwners = state.menuOwners
        if var pending = uncovering {
            if !state.menuOwners.isEmpty, !pending.seen {
                pending.seen = true
                pending.fallback.cancel()
                uncovering = pending
            } else if state.menuOwners.isEmpty, pending.seen {
                recover()
            }
        }
        if state.menuOwners.isEmpty { followOverflow() }
        // A bar's height is known for sure only from its window; pick it up when it shows.
        let next = Geometry.displays(barWindows: state.bars, previous: displays)
        if next != displays { reloadDisplays(next) }
    }

    private func reloadDisplays(_ next: [DisplayInfo]? = nil) {
        displays = next ?? Geometry.displays(barWindows: windows.state.bars, previous: displays)
        windows.update(displays: displays.map(\.frame))
        observer.update(displays: displays)
    }

    private func handle(_ action: PillAction, on snapshot: BarSnapshot) {
        switch action {
        case .battery:
            foldMusic()
            surface.toggle(.battery, on: snapshot)
        case .clock:
            foldMusic()
            surface.toggle(.calendar, on: snapshot)
        case .controlCenter:
            closePanels()
            open(.controlCenter, on: snapshot)
        case .notificationCenter:
            closePanels()
            // A press on the Clock doesn't open Notification Center; a real click does (003 C).
            if let clock = snapshot.item(.clock) {
                actuator.click(on: clock.frame, through: surface.allWindows)
            }
        case let .join(link):
            closePanels()
            NSWorkspace.shared.open(link.url)
        case let .theme(id):
            change { $0.palette = id }
        case let .style(style):
            change { $0.style = style }
        case let .opacity(opacity):
            change { $0.opacity = opacity }
        case let .appMenus(choice):
            defaults.set(choice.rawValue, forKey: "appMenus")
            surface.menus = choice
            if settings.isOpen { refreshSettings() }
        case .nothing:
            closePanels()
            dock?.closePanels()
        case .music:
            openMusic(on: snapshot)
        case .settings:
            openSettings()
        case .update:
            Updates.shared.install()
        case .quit:
            NSApp.terminate(nil)
        }
    }

    /// Called all along a drag of the opacity slider, so only what it changes is brought up to date.
    private func change(_ edit: (inout Look) -> Void) {
        let before = defaults.look
        var look = before
        edit(&look)
        guard look != before else { return }
        defaults.look = look
        surface.theme = defaults.theme
        // The pictures are tinted in the theme's ink.
        if surface.theme.text != before.theme.text { revealPictures = [:] }
        music?.theme = surface.theme
        dock?.theme = surface.theme
        widgets.theme = surface.theme
        followTimeline()
        followVisualizer()
        settings.model.state.look = look
    }

    /// The panel under the music pill goes when another of our panels opens.
    private func foldMusic() {
        if music?.look.hangs == true { music?.fold() }
    }

    private func closePanels() {
        widgets.close()
        surface.closePanel()
        foldMusic()
    }

    /// From a right-click menu on the bar. While the player is off this turns the pill on,
    /// since the bar is where it was asked for.
    private func openMusic(on snapshot: BarSnapshot) {
        guard let music else { return }
        dock?.closePanels()
        widgets.close()
        if music.look == .off { music.model.act(.look(.pill)) }
        if music.look == .card { return music.model.act(.browse) }
        if music.look == .dock {
            guard let (frame, display) = dock?.shelf.musicPlace, !music.model.browsing else { return }
            surface.closePanel()
            return music.toggle(under: frame, on: display)
        }
        guard let anchor = surface.musicAnchor(on: snapshot.display.id), !music.model.browsing else { return }
        surface.closePanel()
        music.toggle(under: anchor, on: snapshot.display)
    }

    /// For a menu that doesn't know its bar: the one the pointer is on.
    private func openMusicAtPointer() {
        let pointer = Geometry.global(CGRect(origin: NSEvent.mouseLocation, size: .zero)).origin
        guard let snapshot = observer.snapshots.first(where: { $0.display.frame.contains(pointer) }) ?? observer.snapshots.first else { return }
        openMusic(on: snapshot)
    }

    /// Opens our menu of the app's menus under the "⋯" button (4.7). A bar without focus shows
    /// the menus of the app last active on it, which are the ones offered there.
    private func openMenus(on snapshot: BarSnapshot, cover: MenusCover) {
        let id = snapshot.display.id
        guard let bar = observer.menuBars[id] ?? (snapshot.focused ? observer.frontBar : nil),
              bar.titles.count > 1
        else { return }
        closePanels()
        dock?.closePanels()
        let menu = AppMenusMenu(bar: bar, after: cover.titles.count, actuator: actuator)
        appMenus = menu
        menu.onSearch = { [weak self] in
            guard let self, let help = bar.help, help < bar.titles.count else { return }
            // The real Help menu opens under its covered title with the search field focused
            // (007 F); give our own menu a moment to go first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                self.actuator.press(bar.titles[help].element, label: bar.titles[help].title)
                self.selection.watch(bar)
            }
        }
        surface.setMenusOpen(on: id)
        let anchor = CGPoint(x: cover.button?.minX ?? cover.rect.minX, y: snapshot.display.barRect.maxY + 4)
        // Out of the button's own action: the menu holds the main thread until it closes.
        DispatchQueue.main.async {
            menu.popUp(at: Geometry.appKit(anchor))
            self.surface.setMenusOpen(on: nil)
        }
    }

    // MARK: Hidden items (2b–2d)

    /// The reveal bar under a cover: every item hidden on that bar, each in one look. With Screen Recording allowed that is a
    /// picture of it, kept from the last time or taken now, its place kept empty until it comes; an app's icon without one is
    /// grey. Without, the apps' icons. What macOS has no room for it lets out at once, where that needs no click.
    private func reveal(on snapshot: BarSnapshot, under run: HiddenRun) {
        let id = snapshot.display.id
        let runs = surface.hiddenRuns(on: id), items = runs.flatMap(\.items).sorted { $0.frame.minX < $1.frame.minX }
        let collapsed = snapshot.overflow == .collapsed ? runs.compactMap(\.more).first : nil
        // Only as it opens: once macOS has closed it again, for an app that came to the front, the « is back.
        let opening = surface.revealOpen != id
        if opening { overflowStuck = false }
        let lettingOut = collapsed != nil && opening && !overflowStuck && letOut == nil && snapshot.focused
            && snapshot.overflowArrow?.source == .read
        if lettingOut {
            openOverflow(on: id, clicking: false)
            // Still shut a moment later: the « after all.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, self.surface.revealOpen == id, let since = self.letOut?.since, self.letOut?.display == id, self.letOut?.seen == false
                else { return }
                self.overflowStuck = true
                // Shut for sure, and forgotten, so the « can try again.
                self.actuator.setOverflow(open: false) { [weak self] _ in
                    guard let self, self.letOut?.since == since else { return }
                    self.letOut = nil
                    guard self.surface.revealOpen == id, let snapshot = self.observer.snapshots.first(where: { $0.display.id == id }),
                          let run = self.surface.hiddenRuns(on: id).first else { return }
                    self.reveal(on: snapshot, under: run)
                }
            }
        }
        let more = lettingOut || letOut?.display == id && overflowStuck == false && letOut?.seen == false ? nil : collapsed
        let press: (ItemID) -> Void = { [weak self] item in
            if item == more?.id { self?.openOverflow(on: id) } else { self?.pressHidden(item, on: id) }
        }
        let pictured = Capture.allowed
        // What macOS has no room for is left of all the others.
        let entries = [more].compactMap { $0 }.map {
            RevealEntry(id: $0.id, name: "Icons that have no room on the bar", picture: nil, icon: nil, width: RevealView.iconWidth, symbol: "chevron.left.2")
        } + items.map { item -> RevealEntry in
            let face = Self.face(of: item), picture = revealPictures[item.id]
            return RevealEntry(id: item.id, name: name(of: item).joined, picture: picture, icon: face.icon, width: item.frame.width, symbol: face.symbol,
                               waiting: pictured && picture == nil, grey: pictured)
        }
        revealed = items.count
        surface.showReveal(entries, on: snapshot, under: run, press: press)
        // Icons macOS just let out are still on their way to their place.
        DispatchQueue.main.asyncAfter(deadline: .now() + (letOut == nil ? 0 : 0.6)) { [weak self] in
            guard let self, self.surface.revealOpen == id else { return }
            let frames = Dictionary(self.surface.hiddenRuns(on: id).flatMap(\.items).map { ($0.id, $0.frame) }, uniquingKeysWith: { first, _ in first })
            Capture.glyphs(of: frames, on: snapshot.display, ink: self.surface.theme.text) { [weak self] pictures in
                guard let self, self.surface.revealOpen == id else { return }
                self.revealPictures.merge(pictures) { $1 }
                // Others have been let out meanwhile, and have their own turn.
                guard self.revealed == items.count else { return }
                // One that got none keeps its icon: the place kept for it goes.
                let pictured = entries.map { entry -> RevealEntry in
                    var entry = entry
                    entry.picture = self.revealPictures[entry.id]
                    entry.waiting = false
                    return entry
                }
                self.surface.showReveal(pictured, on: snapshot, under: run, press: press)
            }
        }
    }

    /// Has macOS let out the icons that have no room, for the reveal bar to list them too. They stay
    /// covered, and go back when the reveal bar closes.
    /// `clicking`: also where it takes a real click, which the reveal bar does only for its «.
    private func openOverflow(on display: UInt32, clicking: Bool = true) {
        guard letOut == nil, let snapshot = observer.snapshots.first(where: { $0.display.id == display }),
              let arrow = snapshot.overflowArrow else { return }
        let read = snapshot.focused && arrow.source == .read
        guard read || clicking else { return }
        letOut = (display, Date(), false, false)
        if read { return actuator.setOverflow(open: true) }
        // Nothing can be read off a bar without focus, so one real click has to do. It takes the focus there.
        actuator.click(on: arrow.frame, through: surface.allWindows)
        for delay in [0.3, 0.5, 0.8] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.observer.refresh(full: true) }
        }
    }

    /// Lists what was let out while the reveal bar is open, and closes the overflow once that and any
    /// menu are closed. On a bar without focus it waits, covered, for the focus to come back.
    private func followOverflow() {
        guard let (display, since, seen, closing) = letOut, !closing else { return }
        guard let snapshot = observer.snapshots.first(where: { $0.display.id == display }) else { return letOut = nil }
        if surface.revealOpen == display {
            let open = snapshot.overflow == .expanded
            if open {
                letOut?.seen = true
            } else if seen, snapshot.focused {
                // macOS closes it when another app comes to the front.
                letOut = nil
            }
            let runs = surface.hiddenRuns(on: display)
            if open ? runs.flatMap(\.items).count != revealed : letOut == nil, let run = runs.first { reveal(on: snapshot, under: run) }
        } else if uncovering == nil, menuOwners.isEmpty, snapshot.focused {
            letOut?.closing = true
            actuator.setOverflow(open: false) { [weak self] closed in
                guard let self, self.letOut?.since == since else { return }
                if !closed { print("macOS's overflow didn't close") }
                self.letOut = nil
                // Opened again meanwhile, it listed icons that are gone now.
                if self.surface.revealOpen == display, let run = self.surface.hiddenRuns(on: display).first,
                   let snapshot = self.observer.snapshots.first(where: { $0.display.id == display }) { self.reveal(on: snapshot, under: run) }
            }
        }
    }

    /// An overflow found open when we start, over hidden icons, is most likely one a run that was cut short
    /// had opened.
    private func tidyOverflow() {
        guard !tidied, let snapshot = observer.snapshots.first(where: \.focused) else { return }
        tidied = true
        if snapshot.overflow == .expanded, !wishes.hidden.isEmpty, letOut == nil { letOut = (snapshot.display.id, .distantPast, true, false) }
    }

    /// Whatever opened the overflow, the bar looks as if it were closed.
    private func coverLetOut() { surface.letOut = letOut?.display ?? gatherer.expanded }

    /// Another process records, for the gatherer. `PrivacyWatch` only says that a device with a microphone runs, which a
    /// headset playing music does too, as do the speakers our equalizer plays through; so then every process is asked
    /// (`Microphone.anyoneRecording`, ours left out), off the main thread as that takes up to 60 ms. An answer counts for
    /// 2 s; until the next is in, it counts as yes.
    private func isRecording() -> Bool {
        guard privacy.state.microphone else { return false }
        guard let last = recorded else { return true }
        guard Date().timeIntervalSince(last.at) > 2 else { return last.anyone }
        recorded = nil
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let anyone = Microphone.anyoneRecording()
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.recorded = (anyone, Date()) } }
        }
        return true
    }

    /// Opens a hidden item's menu: the item comes out from under its cover while the menu is
    /// open, since the menu opens at the item's real place (D4).
    private func pressHidden(_ id: ItemID, on display: UInt32) {
        closePanels()
        guard let snapshot = observer.snapshots.first(where: { $0.display.id == display }),
              let item = snapshot.items.first(where: { $0.id == id }) else { return }
        recover()
        surface.uncover(id, true)
        let fallback = DispatchWorkItem { [weak self] in self?.recover() }
        uncovering = (id, false, fallback)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.uncoverTimeout, execute: fallback)
        if snapshot.focused, item.source == .read {
            actuator.press(id)
        } else {
            actuator.click(on: item.frame, through: surface.allWindows)
        }
    }

    private func recover() {
        guard let pending = uncovering else { return }
        pending.fallback.cancel()
        uncovering = nil
        surface.uncover(pending.id, false)
        followOverflow()
    }

    private static func appleName(_ name: String) -> String { appleNames[name] ?? name.capitalized }

    /// What to show for an item without a picture of it. Apple's own all belong to one process, whose icon
    /// is a blank square, so they get a symbol.
    private static func face(of item: Item) -> (icon: NSImage?, symbol: String?) {
        if case let .apple(name) = item.kind { return (nil, appleSymbols[name] ?? "menubar.rectangle") }
        return (NSRunningApplication(processIdentifier: item.pid)?.icon, nil)
    }

    private static let appleSymbols = [
        "now-playing": "play.circle", "wifi": "wifi", "focusmode": "moon.fill", "screenmirroring": "rectangle.on.rectangle",
        "keyboardbrightness": "light.max", "sound": "speaker.wave.2.fill", "display": "sun.max.fill", "siri": "siri",
        "textinput": "keyboard", "timemachine": "clock.arrow.circlepath", "user": "person.crop.circle", "spotlight": "magnifyingglass",
    ]

    /// Apple's items give no title of their own, only an identifier.
    private static let appleNames = [
        "now-playing": "Now Playing", "wifi": "Wi-Fi", "focusmode": "Focus", "airdrop": "AirDrop",
        "screenmirroring": "Screen Mirroring", "keyboardbrightness": "Keyboard Brightness",
    ]

    /// An item's app name, and its own title when that says more.
    private func name(of item: Item) -> (app: String, detail: String, joined: String) {
        let app = NSRunningApplication(processIdentifier: item.pid)?.localizedName ?? item.id.owner
        if case let .apple(name) = item.kind {
            let title = item.title.isEmpty ? Self.appleName(name) : item.title
            return (title, "Apple", title)
        }
        let detail = item.title == app ? "" : item.title
        return (app, detail, detail.isEmpty ? app : "\(app): \(detail)")
    }

    private func openSettings() {
        closePanels()
        let model = settings.model
        model.setHidden = { [weak self] id, hidden in
            guard let self else { return }
            var wishes = self.wishes
            if hidden {
                // Where it goes back to, unless it is still on its way there.
                let bar = self.observer.snapshots.first { $0.focused && $0.items.contains { $0.id == id } }
                    ?? self.observer.snapshots.first { $0.items.contains { $0.id == id } }
                if self.gatherHidden, wishes.homes[id] == nil {
                    wishes.homes[id] = bar.flatMap { Order.neighbour(of: id, on: $0, wishes: wishes) }
                }
                wishes.hidden.insert(id)
            } else {
                wishes.hidden.remove(id)
                if !self.gatherHidden { wishes.homes[id] = nil }
            }
            self.wishes = wishes
            self.surface.wishes = wishes
            self.gatherer.update(wishes: wishes)
            self.refreshSettings()
        }
        model.setLook = { [weak self] look in self?.change { $0 = look } }
        model.arrange = { [weak self] ids in
            guard let self else { return }
            var wishes = self.wishes
            let known = wishes.order.isEmpty ? self.settings.model.state.items.filter(\.onBar).map(\.id) : wishes.order
            wishes.order = Order.adopting(ids, into: known)
            self.wishes = wishes
            self.gatherer.update(wishes: wishes)
            self.refreshSettings()
        }
        model.setGather = { [weak self] on in
            guard let self else { return }
            self.defaults.set(on, forKey: "gatherHidden")
            self.gatherer.gather = on
            self.refreshSettings()
        }
        model.setMenus = { [weak self] choice in
            guard let self else { return }
            self.defaults.set(choice.rawValue, forKey: "appMenus")
            self.surface.menus = choice
            self.refreshSettings()
        }
        model.setMusic = { [weak self] look in
            self?.music?.model.act(.look(look))
            self?.refreshSettings()
        }
        model.setWorkspaces = { [weak self] place in
            guard let self else { return }
            place.write(self.defaults)
            self.followShelf()
            self.refreshSettings()
        }
        model.setMusicSide = { [weak self] side in
            self?.defaults.set(side.rawValue, forKey: "musicSide")
            self?.followShelf()
            self?.refreshSettings()
        }
        model.setWorkspacesSide = { [weak self] side in
            self?.defaults.set(side.rawValue, forKey: "workspacesSide")
            self?.followShelf()
            self?.refreshSettings()
        }
        model.setTimeline = { [weak self] in self?.set(timeline: $0) }
        model.setTimelineDisplay = { [weak self] id in
            self?.defaults.set(id, forKey: "timelineDisplay")
            self?.followShelf()
            self?.refreshSettings()
        }
        model.setVisualizer = { [weak self] look in
            self?.defaults.set(look.rawValue, forKey: "visualizer")
            self?.followVisualizer()
            self?.refreshSettings()
        }
        model.setLogin = { [weak self] on in
            LoginItem.set(on)
            self?.refreshSettings()
        }
        model.setDock = { [weak self] on in
            guard let self else { return }
            self.stopRecording()
            self.defaults.set(on, forKey: "dock")
            self.followDock()
            self.refreshSettings()
        }
        model.setDockSize = { [weak self] size in
            guard let self, size != self.settings.model.state.dock.size else { return }
            self.defaults.set(size, forKey: "dockSize")
            self.followDock()
            self.settings.model.state.dock = self.dockSettings(from: self.settings.model.state.dock)
        }
        model.setDockHides = { [weak self] hides in
            guard let self else { return }
            self.defaults.set(hides, forKey: "dockHides")
            self.followDock()
            self.refreshSettings()
        }
        model.setDockComesUp = { [weak self] on in
            guard let self else { return }
            self.defaults.set(on, forKey: "dockComesUp")
            self.followDock()
            self.refreshSettings()
        }
        model.setNotices = { [weak self] choice in
            guard let self else { return }
            // Also when it is pressed once more.
            let shows = choice.on && (choice.place != self.defaults.noticeChoice.place || choice == self.defaults.noticeChoice)
            self.defaults.noticeChoice = choice
            self.followDock()
            self.refreshSettings()
            if shows { self.dock?.showNoticePlace() }
        }
        model.recordHotkey = { [weak self] in self?.recordHotkey() }
        model.stopRecording = { [weak self] in self?.stopRecording() }
        model.copyDockApps = { [weak self] in
            guard let self, let dock = self.dock else { return }
            self.settings.model.state.dock.copied = dock.copyMacOSApps()
        }
        model.allowCapture = { [weak self] in
            Capture.requestAccess()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.refreshSettings(capture: true) }
        }
        // Another window, or another app: hotkeys go back on.
        settings.onResignKey = { [weak self] in self?.stopRecording() }
        settings.onClose = { [weak self] in
            self?.stopRecording()
            self?.settingsPictures = [:]
            self?.gatherer.consider()
        }
        clock.reload()
        refreshSettings(capture: true)
        settings.show()
    }

    /// The settings rows: the items on the focused bar from left to right, as they will be once they are
    /// arranged, those macOS has no room for first, as its overflow holds the leftmost; then any other bar's,
    /// then hidden items not on any bar now.
    private func refreshSettings(capture: Bool = false) {
        let wishes = self.wishes
        let ordered = observer.snapshots.sorted { $0.focused && !$1.focused }
        // An item not on the bar, by its app.
        func away(_ id: ItemID, hidden: Bool, noRoom: Bool = false) -> SettingsItem {
            var url: URL?, name = id.owner, symbol: String?
            if case let .apple(apple) = Identity.kind(of: id) {
                (name, symbol) = (Self.appleName(apple), Self.appleSymbols[apple])
            } else if let found = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id.owner) {
                (url, name) = (found, FileManager.default.displayName(atPath: found.path))
            }
            return SettingsItem(id: id, name: name, detail: "", icon: url.map { NSWorkspace.shared.icon(forFile: $0.path) }, symbol: symbol,
                                picture: nil, pictureWidth: 22, hidden: hidden, onBar: noRoom, movable: false, noRoom: noRoom)
        }
        // Named as the observer names them.
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier ?? $0.localizedName })
        let crowded = Order.crowdedOut(ordered, left: leftOf, running: running, wishes: wishes)
        var seen = Set(crowded)
        var rows = crowded.map { away($0, hidden: false, noRoom: true) }
        for snapshot in ordered {
            for item in snapshot.items where Wishes.canHide(item) && seen.insert(item.id).inserted {
                let name = name(of: item), face = Self.face(of: item)
                rows.append(SettingsItem(id: item.id, name: name.app, detail: name.detail, icon: face.icon, symbol: face.symbol,
                                         picture: settingsPictures[item.id], pictureWidth: item.frame.width,
                                         hidden: wishes.hidden.contains(item.id), onBar: true,
                                         movable: Order.canMove(item, among: Order.placed(snapshot))))
            }
        }
        let order = Order.arranged(rows.map(\.id), by: wishes.order)
        rows.sort { order.firstIndex(of: $0.id)! < order.firstIndex(of: $1.id)! }
        for id in wishes.hidden.sorted(by: { $0.description < $1.description }) where !seen.contains(id) {
            rows.append(away(id, hidden: true))
        }
        let screens = NSScreen.screens.map { DisplayChoice(id: $0.uuid, name: $0.localizedName) }
        let display = defaults.string(forKey: "timelineDisplay")
        settings.model.state = SettingsState(items: rows, menus: appMenusShown, gatherHidden: gatherHidden,
                                             captureAllowed: Capture.allowed, music: musicLook, workspaces: workspacesPlace,
                                             timeline: timelineEdge, musicSide: side("musicSide", .right), workspacesSide: side("workspacesSide", .left),
                                             dockOn: dock != nil,
                                             timelineDisplay: screens.first { $0.id == display }?.id ?? screens.first?.id ?? "", displays: screens,
                                             visualizer: visualizerLook, hindrance: visualizer.hindrance, login: LoginItem.now, look: defaults.look,
                                             dock: dockSettings(from: settings.model.state.dock))

        // Pictures from the focused bar, where positions are read.
        guard capture, let focused = ordered.first(where: \.focused) else { return }
        let frames = Dictionary(focused.items.filter(Wishes.canHide).map { ($0.id, $0.frame) },
                                uniquingKeysWith: { first, _ in first })
        // White, as each lies on something dark in the list.
        Capture.pictures(of: frames, on: focused.display, ink: RGBA(0xFFFFFF)) { [weak self] pictures in
            guard let self, !pictures.isEmpty, self.settings.isOpen else { return }
            self.settingsPictures = pictures
            self.refreshSettings()
        }
    }

    /// Opens the real menu under the drawn logo (0) or title: with a press on the bar with focus, or
    /// with a click on the real one, which also moves focus there.
    private func openTitle(_ index: Int, on snapshot: BarSnapshot) {
        closePanels()
        let span = index == 0 ? snapshot.menus.map { $0.lowerBound...($0.lowerBound + 30) }
            : index <= snapshot.titles.count ? snapshot.titles[index - 1].span : nil
        guard let span else { return }
        let bar = observer.menuBars[snapshot.display.id] ?? observer.frontBar
        if snapshot.focused, let title = bar?.titles.first(where: { abs($0.frame.minX - span.lowerBound) < 2 }) {
            actuator.press(title.element, label: title.title)
        } else {
            actuator.click(on: CGRect(x: span.lowerBound, y: snapshot.display.barRect.minY, width: 30, height: snapshot.display.barHeight), through: surface.allWindows)
        }
    }

    private func watchSelection() {
        guard let bar = observer.frontBar else { return }
        selection.watch(bar)
    }

    private func selectionChanged(pid: pid_t, index: Int?) {
        guard let bar = observer.frontBar, bar.pid == pid, let index, index < bar.titles.count else {
            return surface.update(highlight: nil)
        }
        let title = bar.titles[index]
        surface.update(highlight: MenuHighlight(title: index == 0 ? nil : title.title, frame: title.frame, bold: index == 1))
    }

    /// Press the real item where Accessibility describes it; on a display without focus,
    /// click where it is drawn instead, which also moves focus there.
    private func open(_ kind: Kind, on snapshot: BarSnapshot) {
        guard let item = snapshot.item(kind) else { return }
        if snapshot.focused, item.source == .read {
            actuator.press(item.id)
        } else {
            actuator.click(on: item.frame, through: surface.allWindows)
        }
    }
}
