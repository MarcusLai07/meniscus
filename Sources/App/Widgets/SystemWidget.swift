// System (docs/WIDGETS.md): how busy, how full and how hot the Mac is, and which apps make it so. The model for the other
// widgets: what it knows is `@Published`, reading is the Engine's, and its views only draw.

import AppKit
import BarModel
import Engine
import SwiftUI

final class SystemWidget: Widget {
    enum Page { case all, apps, heat }

    static let span: TimeInterval = 300
    @Published fileprivate(set) var latest: SystemReading?
    @Published fileprivate(set) var past: [(time: Date, value: Double)] = []
    @Published fileprivate(set) var apps: [AppLoad]?
    @Published fileprivate(set) var page = Page.all { didSet { if page != oldValue { pace() } } }
    @Published fileprivate(set) var warmth: [(time: Date, value: Double)] = []
    fileprivate(set) var uptime = ProcessInfo.processInfo.systemUptime
    private var spell = BusySpell()
    private var isHot = false, isBusy = false
    private lazy var reader = SystemReader { [weak self] reading, apps in self?.take(reading, apps) }

    init(_ host: WidgetHost) {
        super.init(.system, host: host, symbol: "cpu")
        parts = SystemPart.chosen(stored: host.defaults.stringArray(forKey: "systemParts"))
        wide = isSeveral ? SystemPart.width(parts.count) : nil
    }

    override func start() { pace() }
    override func stop() {
        reader.stop()
        (past, warmth, latest, apps) = ([], [], nil, nil)
    }
    override func opened() { pace() }
    override func closed() {
        page = .all
        pace()
    }

    private func pace() {
        guard isOn else { return }
        let showsApps = isOpen && page == .apps
        if !showsApps, apps != nil { apps = nil }
        reader.start(SystemReader.Pace(every: isOpen ? 2 : 4, sensors: isOpen ? 0 : readsHeat ? 15 : nil, apps: showsApps))
    }

    fileprivate func take(_ reading: SystemReading, _ apps: [AppLoad]?) {
        // One that was still on its way as it was turned off.
        guard isOn else { return }
        uptime = ProcessInfo.processInfo.systemUptime
        latest = reading
        if let apps, isOpen, page == .apps { self.apps = apps }
        let start = reading.time.addingTimeInterval(-Self.span)
        if let cpu = reading.cpu { past = past.filter { $0.time > start } + [(reading.time, cpu)] }
        if let chip = reading.temperatures.chip { warmth = warmth.filter { $0.time > start } + [(reading.time, chip)] }
        let long = spell.isLong(reading.cpu ?? 0, at: reading.time)
        say(isHot: reading.heat.rawValue >= HeatLevel.hot.rawValue, isBusy: long)
    }

    override func faceChanged() {
        pace()
        say(isHot: isHot, isBusy: isBusy)
    }

    fileprivate func say(isHot: Bool, isBusy: Bool) {
        (self.isHot, self.isBusy) = (isHot, isBusy)
        let glance = said, wide = isSeveral ? SystemPart.width(parts.count) : nil
        if wide != self.wide { self.wide = wide }
        if glance != self.glance { self.glance = glance }
        let live: CGFloat? = isHot || isBusy ? 104 : nil
        if live != self.live { self.live = live }
    }

    private static let symbols: [SystemPart: String] = [.cpu: "cpu", .heat: "thermometer.medium", .graphics: "square.on.square", .memory: "memorychip",
                                                        .disk: "internaldrive", .network: "arrow.up.arrow.down"]
    private static let levels: [HeatLevel: Double] = [.normal: 0, .warm: 0.4, .hot: 0.8, .critical: 1]

    /// Those the tile shows side by side.
    @Published private(set) var parts = SystemPart.usual
    var isSeveral: Bool { face == "several" }
    private var readsHeat: Bool { face == "heat" || isSeveral && parts.contains(.heat) }

    func set(_ part: SystemPart, shown: Bool) {
        parts = SystemPart.changed(parts, part, on: shown)
        host.defaults.set(parts.map(\.rawValue), forKey: "systemParts")
        faceChanged()
    }

    static func strain(_ level: HeatLevel) -> Double { levels[level] ?? 0 }

    /// How far a reading is from good; nil for what is neither good nor bad.
    func strain(_ part: SystemPart) -> Double? {
        switch part {
        case .cpu: latest?.cpu.map(LevelScale.load.strain)
        case .graphics: latest?.graphics.map(LevelScale.load.strain)
        case .memory: latest?.pressure
        case .disk: latest?.disk.map { LevelScale.disk.strain(1 - $0.free / $0.all) }
        // Without the sensors, Apple's own level says it.
        case .heat: latest.map { reading in reading.temperatures.chip.map(LevelScale.chip.strain) ?? Self.strain(reading.heat) }
        case .network: nil
        }
    }

    /// One reading as a tile shows it. `alone`: with the words there is room for then.
    fileprivate func figure(_ part: SystemPart, alone: Bool = false) -> WidgetFigure {
        func made(_ name: String, _ value: String?, _ level: Double?, short: String? = nil) -> WidgetFigure { WidgetFigure(name: name, short: short, value: value ?? "–", level: level ?? 0, strain: strain(part)) }
        switch part {
        case .cpu: return made("CPU", latest?.cpu.map(Self.percent), latest?.cpu)
        case .graphics: return made(alone ? "Graphics" : "GPU", latest?.graphics.map(Self.percent), latest?.graphics, short: "GPU")
        case .memory:
            let used = latest?.memory.map { $0.used / $0.all }
            return made(alone ? "Memory" : "RAM", used.map(Self.percent), used, short: "RAM")
        case .disk:
            let used = latest?.disk.map { 1 - $0.free / $0.all }
            guard alone else { return made("Disk", used.map(Self.percent), used) }
            let free = latest?.disk.map { SystemWords.bytes($0.free, by: 1000).split(separator: " ").map(String.init) }
            return made("\(free?.last ?? "GB") free", free?.first, used, short: free?.last ?? "GB")
        case .network:
            let sum = latest?.network.map { $0.down + $0.up }, rate = sum.map(SystemWords.rate)
            return made(rate?.unit ?? "KB/s", rate?.value, sum.map(SystemWords.level(ofRate:)))
        case .heat:
            let chip = latest?.temperatures.chip
            // From a chip at rest to one at its hottest.
            return made(alone ? "Chip" : "Heat", chip.map { Degrees.words($0, letter: false) } ?? latest?.heat.name, chip.map { min(max(($0 - 25) / 80, 0), 1) } ?? latest.map { Self.strain($0.heat) })
        }
    }

    /// The one the tile is for, if it is for one.
    private var part: SystemPart? { SystemPart(rawValue: face) }

    private var said: WidgetGlance {
        if isSeveral { return WidgetGlance(symbol: "cpu", text: parts.map { let one = figure($0); return "\(one.name) \(one.value)" }.joined(separator: ", "), figures: parts.map { figure($0) }) }
        // The CPU's stands for all four columns.
        let part = part ?? .cpu, one = figure(part, alone: true), unit = part == .disk ? one.name.replacingOccurrences(of: " free", with: "") : part == .network ? one.name : nil
        return WidgetGlance(symbol: Self.symbols[part] ?? "cpu", text: latest == nil || one.value == "–" ? nil : [one.value, unit].compactMap { $0 }.joined(separator: " "))
    }

    static func percent(_ part: Double) -> String { "\(Int((part * 100).rounded()))%" }

    // MARK: Drawing

    override var opensUp: String? { "Open up when it is hot, or busy for minutes" }
    override var note: String { "Reads the Mac’s own counters. It needs no permission, and nothing leaves this Mac." }

    override func tile(_ look: TileLook) -> AnyView {
        if let one = part ?? (isSeveral && parts.count == 1 ? parts.first : nil) { return AnyView(TileFigure(figure: figure(one, alone: true), alone: true, look: look)) }
        let disk = latest?.disk.map { 1 - $0.free / $0.all }, memory = latest?.memory.map { $0.used / $0.all }
        return AnyView(SystemColumns(levels: [latest?.cpu, latest?.graphics, memory, disk], strains: [.cpu, .graphics, .memory, .disk].map(strain), look: look))
    }

    override func wideTile(_ look: TileLook) -> AnyView {
        AnyView(HStack(spacing: 0) { ForEach(parts, id: \.self) { TileFigure(figure: self.figure($0), look: look).frame(width: look.size(38)) } })
    }

    override func settings(_ theme: Theme) -> AnyView? {
        guard isSeveral else { return nil }
        return AnyView(SettingsGroup(title: "Side by side", note: "At the dock the tile is as wide as they need. Without room for that it shows the four columns.", dense: true, theme: theme) {
            ForEach(SystemPart.allCases, id: \.self) { part in
                SettingsSwitch(label: part.name, isOn: Binding(get: { self.parts.contains(part) }, set: { self.set(part, shown: $0) }), theme: theme)
            }
        })
    }

    override func liveTile(_ look: TileLook) -> AnyView {
        let hot = latest?.heat ?? .normal
        return AnyView(TileLine(title: hot.rawValue > 0 ? hot.name : "Busy", line: "CPU \(latest?.cpu.map(Self.percent) ?? "–")", look: look) {
            Image(systemName: hot.rawValue > 0 ? "thermometer.high" : "cpu").font(.system(size: look.size(17), weight: .semibold)).frame(width: look.size(18))
        })
    }

    override func card(_ theme: Theme) -> AnyView { AnyView(SystemCard(widget: self, theme: theme)) }

    // MARK: Made up, and tried

    override class func samples(_ host: WidgetHost) -> [(name: String, widget: Widget)] {
        func sample(_ page: Page, hot: Bool = false, sensors: Bool = true, empty: Bool = false) -> Widget {
            let widget = SystemWidget(host), now = PanelPictures.now
            widget.uptime = 4 * 86400 + 60
            guard !empty else { return widget }
            var reading = SystemReading(time: now)
            (reading.cpu, reading.graphics, reading.heat) = (hot ? 0.96 : 0.34, 0.22, hot ? .hot : .normal)
            (reading.memory, reading.disk, reading.network) = ((11.4 * 1_073_741_824, 16 * 1_073_741_824), (212e9, 494e9), (2.9e6, 0.2e6))
            reading.pressure = hot ? 0.5 : 0
            if sensors { reading.temperatures = Temperatures(chip: hot ? 91 : 58, battery: 33) }
            widget.latest = reading
            let wave: [Double] = [0.18, 0.24, 0.2, 0.3, 0.26, 0.48, 0.42, 0.56, 0.36, 0.33, 0.44, 0.34]
            widget.past = wave.indices.map { (now.addingTimeInterval(Double($0 - wave.count + 1) * 27), wave[$0]) }
            widget.warmth = wave.indices.map { (now.addingTimeInterval(Double($0 - wave.count + 1) * 27), 44 + wave[$0] * 40) }
            let made: [(String, Double, Double)] = [("Lantern", 0.41, 2.1e9), ("Harbour", 0.18, 3.4e9), ("Quill", 0.09, 0.6e9), ("Tally", 0.04, 0.2e9)]
            widget.apps = made.map { AppLoad(id: "/\($0.0).app", name: $0.0, cpu: $0.1, memory: $0.2) }
            widget.page = page
            widget.say(isHot: hot, isBusy: false)
            return widget
        }
        return [("all", sample(.all)), ("apps", sample(.apps)), ("heat", sample(.heat)), ("levels", sample(.heat, hot: true, sensors: false)), ("hot", sample(.all, hot: true)), ("starting", sample(.all, empty: true))]
    }

    override class func check(_ host: WidgetHost) async -> [String] {
        await withCheckedContinuation { done in
            var count = 0, keep: SystemReader?
            keep = SystemReader { reading, apps in
                count += 1
                // The second has what needs two.
                guard count == 2 else { return }
                keep?.stop()
                keep = nil
                func has(_ value: Any?) -> String { value == nil ? "no" : "yes" }
                done.resume(returning: ["cpu \(has(reading.cpu)), graphics \(has(reading.graphics)), memory \(has(reading.memory)), disk \(has(reading.disk)), network \(has(reading.network))",
                                        "degrees: chip \(has(reading.temperatures.chip)), battery \(has(reading.temperatures.battery)); level \(reading.heat.rawValue)",
                                        "\(apps?.count ?? 0) apps, \(apps?.filter { $0.cpu > 0 }.count ?? 0) at work"])
            }
            keep?.start(SystemReader.Pace(every: 1, sensors: 0, apps: true))
        }
    }
}

/// CPU, graphics, memory and disk as four columns.
private struct SystemColumns: View {
    var levels: [Double?]
    var strains: [Double?]
    var look: TileLook

    var body: some View {
        let width = look.size(5), most = look.size(26), colours = look.theme.liquid
        if look.theme.cut != nil { CutLevels(levels: levels, colours: strains.map(look.theme.level), look: look).animation(Motion.spring, value: levels) } else { HStack(alignment: .bottom, spacing: look.size(3.5)) {
            ForEach(levels.indices, id: \.self) { index in
                TileColumn(level: levels[index] ?? 0, colour: look.theme.level(strains[index]) ?? colours[min(index * colours.count / levels.count, colours.count - 1)], width: width, height: most, theme: look.theme)
            }
        }
        .animation(Motion.spring, value: levels) }
    }
}

private struct SystemCard: View {
    @ObservedObject var widget: SystemWidget
    var theme: Theme
    @State private var byMemory = false

    var body: some View {
        VStack(alignment: .leading, spacing: theme.pool.gap) {
            switch widget.page {
            case .all: if let cut = theme.cut { all(cut) } else { all }
            case .apps: apps
            case .heat: heat
            }
        }
    }

    private func title(_ text: String, _ note: String) -> some View {
        HStack(spacing: 8) {
            back
            CardTitle(text, note: note, theme: theme)
        }
    }

    private var back: some View { CardIcon(symbol: "chevron.left", name: "Back", size: 24, theme: theme) { widget.page = .all } }

    // MARK: Everything

    @ViewBuilder private var all: some View {
        let now = widget.latest, gap = theme.pool.gap
        CardTitle("System", note: SystemWords.up(widget.uptime), theme: theme)
        Button { widget.page = .apps } label: {
            graph(now?.cpu.map(SystemWidget.percent) ?? "–", "CPU, last 5 min", widget.past, top: 1, .load)
        }
        .buttonStyle(.plain).help("Which apps")
        Grid(horizontalSpacing: gap, verticalSpacing: gap) {
            GridRow {
                CardFigure(symbol: "memorychip", title: "Memory", value: now?.memory.map { SystemWords.bytes($0.used, by: 1024) } ?? "–",
                           note: now?.memory.map { "of \(Int(($0.all / 1_073_741_824).rounded()))" } ?? "", level: now?.memory.map { $0.used / $0.all } ?? 0, strain: widget.strain(.memory), theme: theme)
                CardFigure(symbol: "square.on.square", title: "Graphics", value: now?.graphics.map(SystemWidget.percent) ?? "–", level: now?.graphics ?? 0, strain: widget.strain(.graphics), theme: theme)
            }
            GridRow { diskAndNetwork }
        }
        heatRow
    }

    @ViewBuilder private var diskAndNetwork: some View {
        let now = widget.latest, rate = now?.network.map { SystemWords.rate($0.down + $0.up) }
        CardFigure(symbol: "internaldrive", title: "Disk", value: now?.disk.map { SystemWords.bytes($0.free, by: 1000) } ?? "–", note: "free",
                   level: now?.disk.map { 1 - $0.free / $0.all } ?? 0, strain: widget.strain(.disk), theme: theme)
        CardFigure(symbol: "arrow.up.arrow.down", title: "Network", value: rate?.value ?? "–", note: rate?.unit ?? "",
                   level: now?.network.map { SystemWords.level(ofRate: $0.down + $0.up) } ?? 0, theme: theme)
    }

    /// In a cut style: its gauges side by side, its meters one under another, or a sentence and a table.
    @ViewBuilder private func all(_ cut: Cut) -> some View {
        let now = widget.latest
        CardTitle("System", note: SystemWords.up(widget.uptime), theme: theme)
        switch cut.meter {
        case .scale, .dots, .field:
            Button { widget.page = .apps } label: { CutGauges(figures: [.cpu, .graphics, .memory].map { widget.figure($0, alone: true) }, theme: theme).contentShape(Rectangle()) }.buttonStyle(.plain).help("Which apps")
            line
            HStack(spacing: theme.pool.gap) { diskAndNetwork }
            heatRow
        case .cells, .bar:
            line
            VStack(spacing: 9) {
                ForEach([SystemPart.cpu, .graphics, .memory, .disk], id: \.self) { CutRow(figure: row($0), theme: theme) }
                Button { widget.page = .heat } label: { CutRow(figure: row(.heat), theme: theme) }.buttonStyle(.plain).help("Heat")
            }
            VStack(spacing: 4) { rates(now) }
        case .rule:
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                Figure(text: now?.cpu.map { "\(Int(($0 * 100).rounded()))" } ?? "–", size: 72, weight: .light, theme: theme).frame(height: 62)
                Text("per cent\nof the CPU").font(theme.font(15))
            }
            .accessibilityElement(children: .combine)
            line
            VStack(spacing: 0) {
                CutLine(name: "Graphics", value: now?.graphics.map(SystemWidget.percent) ?? "–", theme: theme)
                CutLine(name: "Memory", value: now?.memory.map { SystemWords.bytes($0.used, by: 1024) } ?? "–", note: now?.memory.map { "of \(Int(($0.all / 1_073_741_824).rounded()))" }, theme: theme)
                CutLine(name: "Disk", value: now?.disk.map { SystemWords.bytes($0.free, by: 1000) } ?? "–", note: "free", theme: theme)
                rates(now)
                Button { widget.page = .heat } label: {
                    CutLine(name: "Heat", value: now?.temperatures.chip.map { Degrees.words($0, letter: true) } ?? "", note: (now?.heat ?? .normal).name.lowercased(), theme: theme).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func row(_ part: SystemPart) -> WidgetFigure {
        var figure = widget.figure(part)
        figure.name = part == .cpu ? "CPU" : part == .heat ? "Heat" : widget.figure(part, alone: part != .disk).name
        return figure
    }

    @ViewBuilder private func rates(_ now: SystemReading?) -> some View {
        ForEach([("Down", now?.network?.down), ("Up", now?.network?.up)], id: \.0) { name, rate in
            CutLine(name: name, value: rate.map { let rate = SystemWords.rate($0); return "\(rate.value) \(rate.unit)" } ?? "–", theme: theme)
        }
    }

    /// The last minutes of the CPU, which open what makes it busy.
    private var line: some View {
        Button { widget.page = .apps } label: {
            VStack(spacing: 5) {
                CardGraph(points: widget.past, top: 1, span: SystemWidget.span, scale: .load, theme: theme).frame(height: 54)
                HStack { Text("CPU, last 5 min"); Spacer(); Text("now") }.font(theme.font(11.5)).named(theme).foregroundStyle(Color(theme.secondaryText))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Which apps")
    }

    private var heatRow: some View {
        let now = widget.latest
        return Button { widget.page = .heat } label: {
            CardPool(theme: theme) {
                HStack(spacing: 8) {
                    Image(systemName: "thermometer.medium").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(theme.level(widget.strain(.heat)) ?? theme.text)).frame(width: 18)
                    Text("Heat").font(theme.font(13.5, .bold))
                    Spacer(minLength: 0)
                    if let chip = now?.temperatures.chip { Text(Degrees.words(chip, letter: true)).font(theme.font(13.5, .bold, digits: true)) }
                    Text((now?.heat ?? .normal).name.lowercased()).font(theme.font(12.5, .medium)).foregroundStyle(Color(theme.secondaryText))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func graph(_ value: String, _ words: String, _ points: [(time: Date, value: Double)], top: Double?, _ scale: LevelScale) -> some View {
        ZStack(alignment: .top) {
            CardGraph(points: points, top: top, span: SystemWidget.span, scale: scale, theme: theme).padding(.top, 30)
            HStack(alignment: .firstTextBaseline) {
                Figure(text: value, size: 28, weight: .heavy, theme: theme)
                Spacer()
                Text(words).font(theme.font(12, .semibold))
            }
            .padding(.horizontal, theme.beside(14)).padding(.top, 8)
        }
        .frame(height: 104)
        .background(theme.tray).clipShape(RoundedRectangle(cornerRadius: theme.pool.radius, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // MARK: Which apps

    @ViewBuilder private var apps: some View {
        let choice = DockChoice(label: "By", selection: $byMemory, options: [(false, "CPU"), (true, "Memory")], theme: theme.beside(heading: "Busiest")).fixedSize()
        if theme.cut != nil {
            HStack(spacing: 8) {
                back
                CardTitle(text: "Busiest", theme: theme) { choice }
            }
        } else {
            HStack(spacing: 8) {
                title("Busiest", "")
                choice
            }
        }
        let all = (widget.apps ?? []).sorted { byMemory ? $0.memory > $1.memory : $0.cpu > $1.cpu }.prefix(5)
        CardPool(theme: theme, spacing: 12) {
            if all.isEmpty { Text("Looking…").font(theme.font(13, .medium)).foregroundStyle(Color(theme.secondaryText)) }
            ForEach(all) { app in
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.id)).resizable().frame(width: 26, height: 26)
                    VStack(spacing: 4) {
                        HStack {
                            Text(app.name).font(theme.font(13, .semibold)).lineLimit(1)
                            Spacer()
                            Text(byMemory ? SystemWords.bytes(app.memory, by: 1024) : SystemWidget.percent(app.cpu)).font(theme.font(13, .bold, digits: true))
                        }
                        CardMeter(level: byMemory ? app.memory / max(all.first?.memory ?? 1, 1) : app.cpu / max(all.first?.cpu ?? 1, 0.01), height: 5, theme: theme)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        CardButton(title: "Open Activity Monitor", wide: true, theme: theme) {
            widget.host.closeCard()
            if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") { NSWorkspace.shared.open(app) }
        }
    }

    // MARK: Heat

    @ViewBuilder private var heat: some View {
        let now = widget.latest, level = now?.heat ?? .normal
        if let chip = now?.temperatures.chip {
            title("Heat", level.name.lowercased())
            graph(Degrees.words(chip, letter: true), widget.warmth.map(\.value).max().map { "peak \(Degrees.words($0, letter: true))" } ?? "", widget.warmth, top: 110, .chip)
            CardPool(theme: theme, spacing: 9) {
                row("Chip", Degrees.words(chip, letter: true))
                if let battery = now?.temperatures.battery { row("Battery", Degrees.words(battery, letter: true)) }
            }
            levels(level)
        } else {
            title("Heat", "in four levels")
            levels(level)
        }
    }

    private func levels(_ level: HeatLevel) -> some View {
        CardPool(theme: theme, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(level.name).font(theme.font(22, .heavy))
                Text(level.note).font(theme.font(12.5, .medium)).foregroundStyle(Color(theme.secondaryText))
            }
            HStack(spacing: 6) {
                ForEach(HeatLevel.allCases, id: \.self) { one in
                    VStack(spacing: 5) {
                        CardMeter(level: one == level ? 1 : 0, strain: SystemWidget.strain(one), theme: theme)
                        Text(one.name).font(theme.font(11, one == level ? .bold : .medium)).foregroundStyle(Color(one == level ? theme.text : theme.secondaryText))
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).font(theme.font(13, .medium)).foregroundStyle(Color(theme.secondaryText))
            Spacer()
            Text(value).font(theme.font(13.5, .bold, digits: true))
        }
    }
}
