// Tools (docs/widgets/tools.md): a grid of small tools, each with a page of its own on the same card. What it knows is here,
// the pages are drawn in `ToolsCards.swift`, and what touches macOS is the Engine's.

import AppKit
import BarModel
import Engine
import SwiftUI

/// A screenshot taken here.
struct ToolShot: Identifiable {
    var url: URL
    var time: Date
    var picture: NSImage?
    var id: URL { url }
}

enum ToolMemo: Equatable {
    case idle
    /// Asked for, and the microphone not yet running.
    case starting
    case recording(TimeInterval)
}

final class ToolsWidget: Widget {
    @Published var page: ToolKind? { didSet { if page != oldValue { arrived() } } }
    @Published private(set) var hidden: [String] = []

    /// Muted for every app. Nil: this microphone has no switch.
    @Published var muted: Bool?

    @Published var colours: [ToolColour] = []
    @Published private(set) var copied: String?

    @Published var shots: [ToolShot] = []
    @Published var mayCapture = false
    @Published private(set) var copiesShots = false

    @Published var quantity = ToolQuantity.length
    /// What was typed, and on which side of the two.
    @Published var typed: [ToolQuantity: (side: Int, text: String)] = [:]
    @Published var units: [ToolQuantity: [String]] = [:]
    @Published var rates: MoneyRates?
    @Published var isAsking = false
    @Published var noRates = false

    @Published var memo = ToolMemo.idle
    @Published var levels: [Double] = []
    @Published var lastMemo: URL?
    @Published var micAccess = ToolsRecorder.Access.notAsked

    @Published var sound: NoiseSound?
    @Published var volume = 0.6
    /// Minutes until it stops; nil leaves it playing.
    @Published var stopsIn: Int?

    @Published var habits = Habits()
    @Published var editsHabits = false
    @Published var drafts: [Int: String] = [:]
    @Published var newHabit = ""

    /// Something went wrong, in a sentence.
    @Published var trouble: String?

    /// Set for pictures, so that they read nothing of the person's.
    var folderName: String?
    var now: () -> Date = Date.init
    var decimal = Locale.current.decimalSeparator ?? "."

    private lazy var recorder = ToolsRecorder()
    private lazy var noise = ToolsNoise()
    private lazy var shooter = ToolsShots()
    private var sampler: NSColorSampler?
    private var meter: Timer?, sleeper: Timer?, flash: Timer?
    private var asking: Task<Void, Never>?
    /// The page to open the card on again, after it made way for picking or a screenshot.
    private var comeBack: ToolKind?
    /// Counts up, so that an answer to what has since been given up changes nothing.
    private var take = 0
    /// The same for memos: one given up while the microphone was still starting.
    private var memoTake = 0

    init(_ host: WidgetHost) {
        super.init(.tools, host: host, symbol: "square.grid.2x2")
        (hidden, copiesShots) = (host.defaults.stringArray(forKey: "toolsHidden") ?? [], host.defaults.bool(forKey: "toolsShotCopy"))
    }

    // MARK: On and off

    override func start() {
        let defaults = host.defaults
        hidden = defaults.stringArray(forKey: "toolsHidden") ?? []
        copiesShots = defaults.bool(forKey: "toolsShotCopy")
        colours = (defaults.stringArray(forKey: "toolsColours") ?? []).prefix(7).compactMap(ToolColour.init(hex:))
        habits = Habits(stored: defaults.data(forKey: "toolsHabits"))
        volume = min(max(defaults.object(forKey: "toolsVolume") as? Double ?? 0.6, 0), 1)
        quantity = defaults.string(forKey: "toolsQuantity").flatMap(ToolQuantity.init) ?? .length
        let stored = defaults.dictionary(forKey: "toolsUnits") as? [String: [String]] ?? [:]
        units = Dictionary(uniqueKeysWithValues: ToolQuantity.allCases.compactMap { quantity in
            stored[quantity.rawValue].flatMap { $0.count == 2 ? (quantity, $0) : nil }
        })
        rates = defaults.data(forKey: "toolsRates").flatMap { try? JSONDecoder().decode(MoneyRates.self, from: $0) }
        shots = (defaults.array(forKey: "toolsShots") as? [[String: Any]] ?? []).prefix(2).compactMap { one in
            guard let path = one["path"] as? String, let time = one["time"] as? Date else { return nil }
            return ToolShot(url: URL(fileURLWithPath: path), time: time)
        }
        Microphone.shared.listen(self) { [weak self] in self?.hear() }
        hear()
    }

    override var goesOn: Bool { sound != nil || memo != .idle }

    override func stop() {
        take += 1
        keepHabitNames()
        stopMemo()
        noise.stop()
        shooter.cancel()
        asking?.cancel()
        [meter, sleeper, flash].forEach { $0?.invalidate() }
        (meter, sleeper, flash, asking, sampler, comeBack) = (nil, nil, nil, nil, nil, nil)
        (sound, stopsIn, copied, page, isAsking, trouble) = (nil, nil, nil, nil, false, nil)
        Microphone.shared.forget(self)
        muted = nil
        say()
    }

    override func opened() {
        if let comeBack { (page, self.comeBack) = (comeBack, nil) } else if page == nil, let tool { page = tool }
        mayCapture = Capture.allowed
        micAccess = ToolsRecorder.access
        loadShots()
        pace()
    }

    override func closed() {
        keepHabitNames()
        (page, editsHabits, trouble, newHabit) = (nil, false, nil, "")
        pace()
    }

    private func arrived() {
        guard isOn else { return }
        trouble = nil
        keepHabitNames()
        editsHabits = false
        if page == .shot { mayCapture = Capture.allowed }
        if page == .memo { micAccess = ToolsRecorder.access }
        if page == .convert, quantity == .money { askRates() }
        pace()
    }

    /// The one the tile stands for, if not for all.
    private var tool: ToolKind? { ToolKind(rawValue: face) }
    private var symbol: String { muted == true ? "mic.slash" : tool?.symbol ?? "square.grid.2x2" }

    override func faceChanged() { say() }

    /// What the tile and the bar say.
    func say() {
        let recording: TimeInterval? = if case let .recording(time) = memo { time } else { nil }
        let symbol = recording != nil ? "waveform" : symbol
        let glance = WidgetGlance(symbol: symbol, text: recording.map(ToolsWords.clock))
        if glance != self.glance { self.glance = glance }
        let theme = Theme.classic
        let live: CGFloat? = recording != nil ? TileLine<Image>.width("Recording", "0:00:00", mark: 18, theme)
            : muted == true ? TileLine<Image>.width("Mic off", "everywhere", mark: 18, theme) : nil
        if live != self.live { self.live = live }
    }

    // MARK: The grid

    var shown: [ToolKind] { ToolKind.shown(hidden: hidden) }

    func show(_ tool: ToolKind, _ on: Bool) {
        hidden = on ? hidden.filter { $0 != tool.rawValue } : hidden + [tool.rawValue]
        host.defaults.set(hidden, forKey: "toolsHidden")
    }

    func setCopiesShots(_ on: Bool) {
        copiesShots = on
        host.defaults.set(on, forKey: "toolsShotCopy")
    }

    /// With a moment's "Copied" where it was clicked.
    func copy(_ text: String, as key: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        flashCopied(key)
    }

    private func flashCopied(_ key: String) {
        copied = key
        flash?.invalidate()
        flash = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.copied = nil } }
    }

    // MARK: Microphone

    private func hear() {
        guard isOn else { return }
        let now = Microphone.shared.isMuted
        if now != muted { muted = now }
        say()
    }

    func setMuted(_ on: Bool) {
        trouble = Microphone.shared.mute(on) ? nil : "macOS didn’t let the microphone be changed."
        hear()
    }

    // MARK: Colour

    /// The card makes way, and comes back with what was picked.
    func pick() {
        guard isOn, sampler == nil else { return }
        host.closeCard()
        let sampler = NSColorSampler()
        self.sampler = sampler
        let mine = take
        sampler.show { [weak self] color in
            MainActor.assumeIsolated {
                guard let self, self.isOn, self.take == mine else { return }
                self.sampler = nil
                if let color = color?.usingColorSpace(.sRGB) {
                    self.picked(ToolColour(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent))
                }
                self.reopen(on: .colour)
            }
        }
    }

    private func picked(_ colour: ToolColour) {
        colours = ToolColour.kept(colours, adding: colour)
        host.defaults.set(colours.map(\.hex), forKey: "toolsColours")
    }

    /// One of the seven, shown large again.
    func choose(_ colour: ToolColour) { picked(colour) }

    private func reopen(on page: ToolKind) {
        comeBack = page
        host.openCard(.tools)
        // It didn't open: nothing is left over for the next time.
        if !isOpen { comeBack = nil }
    }

    // MARK: Screenshots

    func allowCapture() { Capture.requestAccess() }

    func shoot(_ kind: ShotKind) {
        guard isOn else { return }
        guard Capture.allowed else {
            mayCapture = false
            return
        }
        host.closeCard()
        let mine = take
        // After the card has faded, so that it isn't in the picture.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isOn, self.take == mine else { return }
                let folder = ToolsShots.folder(), time = self.now()
                let name = ToolsWords.file("Screenshot", "png", now: time, timeZone: .current) { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
                let url = folder.appendingPathComponent(name)
                self.shooter.take(kind, to: url) { [weak self] written, fine in
                    guard let self, self.isOn, self.take == mine else { return }
                    if written { self.took(url, at: time) }
                    self.reopen(on: .shot)
                    // Giving up on choosing leaves no file, and is no trouble.
                    if !written, !kind.waits, !fine { self.trouble = "The screenshot couldn’t be taken." }
                }
            }
        }
    }

    private func took(_ url: URL, at time: Date) {
        shots = Array(([ToolShot(url: url, time: time)] + shots.filter { $0.url != url }).prefix(2))
        host.defaults.set(shots.map { ["path": $0.url.path, "time": $0.time] as [String: Any] }, forKey: "toolsShots")
        if copiesShots { copyShot(shots[0]) }
    }

    func copyShot(_ shot: ToolShot) {
        guard let data = try? Data(contentsOf: shot.url) else {
            trouble = "That screenshot has been moved."
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: .png)
        flashCopied("shot")
    }

    func open(_ shot: ToolShot) {
        host.closeCard()
        NSWorkspace.shared.open(shot.url)
    }

    /// Reads the small pictures, and forgets those whose file has gone.
    private func loadShots() {
        let there = shots.filter { FileManager.default.fileExists(atPath: $0.url.path) }
        if there.count != shots.count { shots = there }
        let missing = shots.filter { $0.picture == nil }.map(\.url)
        guard !missing.isEmpty else { return }
        let mine = take
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let read = missing.map { ($0, ToolsShots.thumbnail($0, side: 300)) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.isOn, self.take == mine else { return }
                    for (url, image) in read {
                        guard let at = self.shots.firstIndex(where: { $0.url == url }) else { continue }
                        if let image { self.shots[at].picture = NSImage(cgImage: image, size: .zero) } else { self.shots.remove(at: at) }
                    }
                }
            }
        }
    }

    // MARK: Converter

    func choose(_ quantity: ToolQuantity) {
        self.quantity = quantity
        host.defaults.set(quantity.rawValue, forKey: "toolsQuantity")
        if quantity == .money { askRates() }
    }

    func unit(_ side: Int, of quantity: ToolQuantity) -> String { units[quantity]?[side] ?? (side == 0 ? quantity.start.from : quantity.start.to) }

    func set(unit: String, side: Int) {
        var pair = [self.unit(0, of: quantity), self.unit(1, of: quantity)]
        pair[side] = unit
        units[quantity] = pair
        host.defaults.set(Dictionary(uniqueKeysWithValues: units.map { ($0.key.rawValue, $0.value) }), forKey: "toolsUnits")
    }

    /// What stands in a side: what was typed there, or what the other side comes to.
    func field(_ side: Int) -> String {
        let entry = typed[quantity] ?? (0, quantity.start.amount)
        if entry.side == side { return entry.text }
        guard let amount = ToolNumber.parse(entry.text, decimal: decimal),
              let result = quantity.convert(amount, from: unit(entry.side, of: quantity), to: unit(side, of: quantity), rates: rates) else { return "" }
        return ToolNumber.words(result, money: quantity == .money, decimal: decimal)
    }

    func type(_ text: String, side: Int) {
        // A field says its text again as it gets the keyboard.
        guard text != field(side) else { return }
        typed[quantity] = (side, String(text.prefix(24)))
    }

    /// Once a day, and only while money is looked at.
    func askRates() {
        guard isOn, asking == nil, rates?.isOld(now()) ?? true else { return }
        (isAsking, noRates) = (true, false)
        let mine = take
        asking = Task { @MainActor [weak self] in
            let new = await ToolsRates.fetch()
            guard let self, self.isOn, self.take == mine else { return }
            (self.asking, self.isAsking, self.noRates) = (nil, false, new == nil)
            if let new {
                self.rates = new
                self.host.defaults.set(try? JSONEncoder().encode(new), forKey: "toolsRates")
            }
        }
    }

    // MARK: Voice memo

    static var memoFolder: URL {
        (FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music"))
            .appendingPathComponent("Meniscus", isDirectory: true)
    }

    /// The only place that asks for the microphone, and only a click comes here.
    func record() {
        guard isOn, memo == .idle else { return }
        trouble = nil
        switch ToolsRecorder.access {
        case .denied:
            micAccess = .denied
        case .notAsked:
            ToolsRecorder.requestAccess { [weak self] allowed in
                guard let self, self.isOn else { return }
                self.micAccess = allowed ? .allowed : .denied
                // The question closed the card, maybe: a recording starts only where it can be seen.
                if allowed, self.isOpen { self.record() }
            }
        case .allowed:
            micAccess = .allowed
            let folder = Self.memoFolder
            let name = ToolsWords.file("Memo", "m4a", now: now(), timeZone: .current) { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
            let url = folder.appendingPathComponent(name)
            (memo, lastMemo, levels) = (.starting, url, [])
            memoTake += 1
            let mine = memoTake
            recorder.start(to: url) { [weak self] started in
                guard let self, self.isOn, self.memoTake == mine else { return }
                // Stopped before it had begun: where nothing was recorded, there is no memo.
                guard self.memo == .starting else {
                    if !started, self.lastMemo == url { self.lastMemo = nil }
                    return
                }
                if started {
                    self.memo = .recording(0)
                    self.pace()
                } else {
                    (self.memo, self.lastMemo, self.trouble) = (.idle, nil, "The recording couldn’t be started.")
                }
                self.say()
            }
        }
    }

    func stopMemo() {
        guard memo != .idle else { return }
        recorder.stop()
        memo = .idle
        pace()
        say()
    }

    func binMemo() {
        stopMemo()
        guard let url = lastMemo else { return }
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            lastMemo = nil
        } catch {
            trouble = "It couldn’t be moved to the Trash."
        }
    }

    func revealMemo() {
        guard let url = lastMemo else { return }
        host.closeCard()
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// The level moves while it is looked at; otherwise the time, once a second.
    private func pace() {
        guard isOn, case .recording = memo else {
            meter?.invalidate()
            meter = nil
            return
        }
        let every = isOpen && page == .memo ? 0.12 : 1
        guard meter?.timeInterval != every else { return }
        meter?.invalidate()
        meter = Timer.scheduledTimer(withTimeInterval: every, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.listen() } }
    }

    private func listen() {
        recorder.read { [weak self] now in
            guard let self, self.isOn, case let .recording(before) = self.memo else { return }
            guard let now else {
                self.stopMemo()
                self.trouble = "The recording stopped by itself."
                return
            }
            if self.isOpen, self.page == .memo { self.levels = Array((self.levels + [now.level]).suffix(16)) }
            if Int(now.time) != Int(before) {
                self.memo = .recording(now.time)
                self.say()
            }
        }
    }

    // MARK: Sounds

    /// A click on the one that plays stops it.
    func play(_ new: NoiseSound) {
        guard isOn else { return }
        trouble = nil
        guard new != sound else { return hush() }
        sound = new
        noise.play(new, volume: volume) { [weak self] in
            guard let self, self.isOn else { return }
            self.hush()
            self.trouble = "The sound couldn’t be played."
        }
        if sleeper == nil { setTimer(stopsIn) }
    }

    func hush() {
        noise.fadeOut()
        sleeper?.invalidate()
        (sound, sleeper) = (nil, nil)
    }

    func set(volume: Double) {
        self.volume = min(max(volume, 0), 1)
        host.defaults.set(self.volume, forKey: "toolsVolume")
        noise.set(volume: self.volume)
    }

    func setTimer(_ minutes: Int?) {
        stopsIn = minutes
        sleeper?.invalidate()
        sleeper = nil
        guard let minutes, sound != nil else { return }
        sleeper = Timer.scheduledTimer(withTimeInterval: Double(minutes) * 60, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.hush() } }
    }

    // MARK: Habits

    private func keep(_ new: Habits) {
        guard new != habits else { return }
        habits = new
        host.defaults.set(new.stored, forKey: "toolsHabits")
    }

    func addHabit() {
        var new = habits
        guard new.add(newHabit) else { return }
        keep(new)
        newHabit = ""
    }

    func toggle(habit: Int) {
        var new = habits
        new.toggle(habit, now: now(), calendar: .current)
        keep(new)
    }

    func remove(habit: Int) {
        var new = habits
        new.remove(habit)
        drafts[habit] = nil
        keep(new)
    }

    func keepHabitNames() {
        guard !drafts.isEmpty else { return }
        var new = habits
        for (id, name) in drafts { new.rename(id, name) }
        drafts = [:]
        keep(new)
    }

    // MARK: Drawing

    override var cardTakesKeys: Bool { true }
    override var opensUp: String? { "Open up while the microphone is off or a memo records" }
    override var note: String {
        "Microphone for a voice memo and Screen Recording for a screenshot, each asked by its button. Money rates are the European Central Bank’s, from frankfurter.dev; nothing of yours is sent."
    }

    override func tile(_ look: TileLook) -> AnyView { AnyView(TileSymbol(name: symbol, look: look)) }

    override func liveTile(_ look: TileLook) -> AnyView {
        if case let .recording(time) = memo { return line("Recording", ToolsWords.clock(time), "waveform", look) }
        guard muted == true else { return tile(look) }
        return line("Mic off", "everywhere", "mic.slash", look)
    }

    private func line(_ title: String, _ words: String, _ symbol: String, _ look: TileLook) -> AnyView {
        AnyView(TileLine(title: title, line: words, look: look) {
            Image(systemName: symbol).font(.system(size: look.size(17), weight: .semibold)).frame(width: look.size(18))
        })
    }

    override func card(_ theme: Theme) -> AnyView { AnyView(ToolsCard(widget: self, theme: theme)) }

    override func settings(_ theme: Theme) -> AnyView? { AnyView(ToolsSettings(widget: self, theme: theme)) }

    // MARK: Made up, and tried

    override class func samples(_ host: WidgetHost) -> [(name: String, widget: Widget)] {
        func sample(_ page: ToolKind?, _ change: (ToolsWidget) -> Void = { _ in }) -> Widget {
            let widget = ToolsWidget(host), time = PanelPictures.now
            (widget.now, widget.decimal, widget.folderName) = ({ time }, ".", "Desktop")
            (widget.hidden, widget.muted, widget.mayCapture, widget.micAccess) = ([], false, true, .allowed)
            widget.colours = ["#3E7BFA", "#E0662F", "#2FB26E", "#8A55D7", "#D9A21B", "#E0457B", "#1FA2B8"].compactMap(ToolColour.init(hex:))
            widget.shots = [(0x2F6B7A, 0x8CC7D8, -300), (0x4A5FA8, 0xB7C8F2, -900)].enumerated().map { index, made in
                ToolShot(url: URL(fileURLWithPath: "/made-up/\(index).png"), time: time.addingTimeInterval(TimeInterval(made.2)), picture: hills(RGBA(UInt32(made.1)), RGBA(UInt32(made.0))))
            }
            widget.rates = MoneyRates(day: "2026-12-16", rates: ["EUR": 1, "USD": 1.08, "GBP": 0.84, "JPY": 171.2], fetched: time)
            var habits = Habits()
            for name in ["Walk", "Read", "Stretch"] { habits.add(name) }
            let week = Habits.week(time, .current)
            widget.habits = Habits(zip(habits.all, [[0, 1, 3, 4, 5], [0, 1, 2, 3, 4], [1, 4, 5]]).map { habit, days in
                Habit(id: habit.id, name: habit.name, days: Set(days.map { week[$0] }))
            })
            widget.page = page
            change(widget)
            widget.say()
            return widget
        }
        let wave: [Double] = [0.18, 0.4, 0.8, 0.6, 0.25, 0.7, 0.95, 0.5, 0.3, 0.65, 0.35, 0.15, 0.55, 0.28, 0.5, 0.2]
        return [("grid", sample(nil)), ("mic", sample(.mic)), ("muted", sample(.mic) { $0.muted = true }), ("grid-muted", sample(nil) { $0.muted = true }),
                ("no-switch", sample(.mic) { $0.muted = nil }), ("colour", sample(.colour)), ("no-colour", sample(.colour) { $0.colours = [] }),
                ("shot", sample(.shot)), ("shot-ask", sample(.shot) { $0.mayCapture = false; $0.shots = [] }),
                ("length", sample(.convert)), ("money", sample(.convert) { $0.quantity = .money }),
                ("no-rates", sample(.convert) { $0.quantity = .money; $0.rates = nil; $0.noRates = true }),
                ("recording", sample(.memo) { $0.memo = .recording(24); $0.levels = wave }),
                ("memo", sample(.memo) { $0.lastMemo = URL(fileURLWithPath: "/made-up/memo.m4a") }), ("memo-denied", sample(.memo) { $0.micAccess = .denied }),
                ("sounds", sample(.sounds) { $0.sound = .rain; $0.stopsIn = 25 }), ("habits", sample(.habits)),
                ("habits-edit", sample(.habits) { $0.editsHabits = true }), ("no-habits", sample(.habits) { $0.habits = Habits() })]
    }

    /// A made-up screenshot: a sun over two hills.
    private static func hills(_ sky: RGBA, _ ground: RGBA) -> NSImage {
        NSImage(size: CGSize(width: 130, height: 82), flipped: true) { rect in
            NSColor(Color(sky)).setFill()
            rect.fill()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: CGRect(x: 86, y: 16, width: 20, height: 20)).fill()
            let path = NSBezierPath()
            path.move(to: CGPoint(x: 0, y: 82))
            for point in [(0, 58), (30, 32), (56, 52), (80, 38), (130, 66), (130, 82)] { path.line(to: CGPoint(x: point.0, y: point.1)) }
            NSColor(Color(ground)).setFill()
            path.fill()
            return true
        }
    }

    override class func check(_ host: WidgetHost) async -> [String] {
        let owner = NSObject()
        Microphone.shared.listen(owner) {}
        let muted = Microphone.shared.isMuted
        Microphone.shared.forget(owner)
        let rates = await ToolsRates.fetch()
        let access = switch ToolsRecorder.access {
        case .allowed: "allowed"
        case .notAsked: "not asked yet"
        case .denied: "not allowed"
        }
        return ["mute switch \(muted == nil ? "not there" : "there")",
                rates.map { "rates reached, \($0.rates.count) currencies, of \($0.day)" } ?? "rates not reached",
                "screenshot \(Capture.allowed ? "allowed" : "not allowed yet")",
                "microphone for a memo: \(access)"]
    }
}
