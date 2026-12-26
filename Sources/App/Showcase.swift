// The README's pictures: `--panels DIR --named readme`, which scripts/readme-pictures.sh turns into docs/images. A desktop with
// everything on it in each style, moments of what moves, and close-ups. All of it is made up, as in PanelPictures.

import AppKit
import BarModel
import SwiftUI

extension EnvironmentValues {
    /// Drawn for the README, over nothing that has to be hidden.
    @Entry var isShowcase = false
}

extension PanelPictures {
    static let screen = CGSize(width: 1470, height: 860)
    /// Each style in colours that suit it.
    static func look(_ style: BarStyle) -> Theme {
        var theme = Theme(.named(style == .liquid ? "meniscus" : style == .classic ? "classic" : colours[style]), style: style)
        theme.levels = true
        return theme
    }

    static func showcase(_ folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let suite = "com.marcuslai.Meniscus.pictures.\(ProcessInfo.processInfo.processIdentifier)", defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        Degrees.fixed = false
        defer {
            defaults.removePersistentDomain(forName: suite)
            Degrees.fixed = nil
        }
        let host = WidgetHost(defaults: defaults, clock: ClockModel(access: .allowed, sample: AgendaEvent.samples(now)))
        for style in BarStyle.allCases { draw(desktop(look(style), host, title: style.name), screen, folder, "readme-style-\(style)") }
        for palette in Palette.all {
            var theme = Theme(palette, style: .liquid)
            theme.levels = true
            draw(desktop(theme, host, title: palette.name), screen, folder, "readme-colours-\(palette.id)")
        }
        // A panel out of the bar, a little past its place, and back in.
        let out = (0 ... 16).map { step in 1 - pow(1 - Double(step) / 16, 4) * cos(Double(step) / 16 * 5) }, back = [0.86, 0.6, 0.34, 0.14, 0.04, 0]
        let theme = look(.liquid)
        for (index, by) in (out + back).enumerated() {
            let part = desktop(theme, host, by: by).offset(x: 760 - screen.width).frame(width: 760, height: 780, alignment: .topLeading).clipped()
            draw(part, CGSize(width: 760, height: 780), folder, String(format: "readme-pour-%02d", index))
        }
        for frame in 0 ..< 48 {
            let row = HStack(spacing: 14) {
                ForEach([VisualizerLook.aurora, .curtain, .tide], id: \.self) { look in
                    wall(theme, look, CGSize(width: 480, height: 300), frame: frame, light: 0.9)
                    .overlay { Text("\(look)".capitalized).font(theme.font(34, .bold)).foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 10) }
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            draw(row, CGSize(width: 1468, height: 300), folder, String(format: "readme-lights-%02d", frame))
        }
        cards(theme, host, folder)
        player(theme, folder)
        // For the list of what is what. A phone shows it at a quarter of the size.
        draw(numbered(theme, host, round: 19), screen, folder, "readme-numbered")
        draw(numbered(theme, host, round: 50), screen, folder, "readme-numbered-phone")
        draw(shared(theme, host), CGSize(width: screen.width, height: screen.width / 2), folder, "readme-social")
    }

    /// The card a link to the repository shows, twice as wide as high.
    private static func shared(_ theme: Theme, _ host: WidgetHost) -> some View {
        let size = CGSize(width: screen.width, height: screen.width / 2), display = DisplayInfo(id: 1, frame: CGRect(origin: .zero, size: size), barHeight: 33)
        let battery = BatterySample(time: now, percent: 80, watts: 9.4, charging: false, pluggedIn: false, minutesLeft: 214)
        return ZStack(alignment: .top) {
            wall(theme, .aurora, size)
            bar(theme, battery, wall: false)
            dock(theme, host, display, lifted: false)
            VStack(spacing: 18) {
                Text("Meniscus").font(theme.font(150, .heavy))
                Text("Your menu bar, your dock and your day. One look.").font(theme.font(44, .semibold)).opacity(0.94)
            }
            .foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 18).frame(width: size.width, height: size.height)
        }
        .frame(width: size.width, height: size.height, alignment: .top).environment(\.isShowcase, true)
    }

    /// The desktop with a number on each part, in the order the README has them.
    private static func numbered(_ theme: Theme, _ host: WidgetHost, round: CGFloat) -> some View {
        // Beside each part, and never over what is on it.
        let out = round - 19
        let places = [CGPoint(x: 190 + out, y: 17), CGPoint(x: 566 + out, y: 17), CGPoint(x: 1038 - out, y: 17), CGPoint(x: 1137 - out, y: 372), CGPoint(x: 76 + out, y: 470), CGPoint(x: 258 - round, y: 818), CGPoint(x: 1212 + round, y: 818)]
        return ZStack(alignment: .topLeading) {
            desktop(theme, host)
            ForEach(places.indices, id: \.self) { index in
                Text("\(index + 1)").font(.system(size: round * 1.15, weight: .black, design: .rounded)).foregroundStyle(Color(RGBA(0x120E24)))
                    .frame(width: round * 2, height: round * 2).background(.white, in: Circle()).overlay { Circle().strokeBorder(theme.pour, lineWidth: round * 0.15) }
                    .compositingGroup()
                    .shadow(color: .black.opacity(0.7), radius: 10)
                    .position(x: places[index].x, y: min(max(places[index].y, round + 2), screen.height - round - 2))
            }
        }
        .frame(width: screen.width, height: screen.height)
    }

    // MARK: The desktop

    /// The wallpaper with the light on it, in the theme's colours. Each beat is 16 frames; after three it is where it began.
    static func wall(_ theme: Theme, _ look: VisualizerLook, _ size: CGSize, frame: Int = 0, light: Double = 0.55) -> some View {
        let turn = Double(frame) / 48 * 2 * .pi, beat = pow(1 - Double(frame % 16) / 16, 2)
        // There and back, as what moves on has no end to join to its beginning.
        var moment = VisualizerMoment(look: look, time: 41 + 0.9 * (1 - cos(turn)), glow: theme.glow)
        for _ in 0 ..< 60 { moment.spectrum.take(sound(-1.9 + 0.7 * beat, -0.055 + 0.01 * sin(turn)), after: 1 / 30) }
        let whole = CGSize(width: 1470, height: 956), height = (whole.height * look.reach).rounded(), scale = size.width / whole.width
        let picture = VisualizerPainter.shared?.picture(moment, CGSize(width: whole.width, height: height)), dark = RGBA(0x0A0E1F)
        return ZStack(alignment: look == .tide ? .bottom : .top) {
            LinearGradient(colors: [dark.mixed(with: theme.glow[2], 0.14), dark.mixed(with: theme.glow[1], 0.42)].map { Color($0) }, startPoint: .top, endPoint: .bottom)
            if let picture { Image(decorative: picture, scale: 1).resizable().frame(width: size.width, height: height * scale).opacity(light) }
        }
        .frame(width: size.width, height: size.height).clipped()
    }

    /// `by`: how far the clock's panel is out.
    static func desktop(_ theme: Theme, _ host: WidgetHost, by: Double = 1, title: String = "") -> some View {
        let display = DisplayInfo(id: 1, frame: CGRect(origin: .zero, size: screen), barHeight: 33), battery = BatterySample(time: now, percent: 80, watts: 9.4, charging: false, pluggedIn: false, minutesLeft: 214)
        let clock = ClockModel(access: .allowed, sample: AgendaEvent.samples(now), face: theme.kit == .standard ? .neon : .liquid)
        let room = screen.height - 39 - 100, size = CGSize(width: theme.panel.clock.width, height: min(theme.panel.clock.height, room))
        let panel = AnyView(ClockPanel(theme: theme, model: clock, openCalendar: { _ in }).frame(width: size.width, height: size.height))
        let opened = theme.kit == .liquid && by > 0 ? Opened(kind: .calendar, size: size, content: panel, by: by) : nil
        return ZStack(alignment: .topLeading) {
            wall(theme, .aurora, screen)
            Text(title).font(theme.font(96, .heavy)).foregroundStyle(.white).lineLimit(1).shadow(color: .black.opacity(0.45), radius: 24)
                .frame(width: 800, height: 140).position(x: 725, y: 400)
            today(theme, clock)
            dock(theme, host, display)
            if theme.kit != .liquid { panel.offset(x: screen.width - 6 - size.width, y: 39) }
            bar(theme, battery, opened: opened, wall: false)
        }
        .frame(width: screen.width, height: screen.height, alignment: .topLeading).clipped().environment(\.isShowcase, true)
    }

    /// The Timeline on the left edge, with the card of a call beside it.
    static func today(_ theme: Theme, _ clock: ClockModel, pointed: Bool = true) -> some View {
        let model = DayTimelineModel(), height = screen.height - 39 - 8
        (model.theme, model.edge) = (theme, .left)
        let (top, ruler, events) = DayRulerView.read(clock, now: now, height: height), call = ruler.blocks(events).first { $0.event.link != nil && $0.event.start > now }!
        let pointer = (call.top + call.bottom) / 2, sizes = theme.card
        (model.pointer, model.hovered) = pointed ? (pointer, [call.event]) : (nil, [])
        let card = DayCardView(model: model, clock: clock)
        var high = top + pointer - 45
        if sizes.reach > 0 {
            (high, model.neck) = Neck.place(at: top + pointer, height: NSHostingView(rootView: card.environment(\.moment, now)).fittingSize.height, rail: 0 ... height, round: sizes.ends)
            model.holds = high + model.neck.at
        }
        return HStack(alignment: .top, spacing: sizes.away - sizes.reach) {
            DayRulerView(model: model, clock: clock).frame(width: DayRulerView.width, height: height)
            if pointed { card.padding(.top, high) }
        }
        .offset(y: 39)
    }

    /// The dock with five tiles beside it.
    static func dock(_ theme: Theme, _ host: WidgetHost, _ display: DisplayInfo, lifted: Bool = true) -> some View {
        let (center, shown, row) = laid(host, display), look = ShelfLook()
        (look.theme, look.icon) = (theme, row.dock.icon)
        let tray = TrayModel()
        tray.tiles = center.tray
        return ZStack(alignment: .topLeading) {
            DockView(theme: theme, layout: row.dock, shown: shown, lifted: lifted ? shown[5].id : nil).offset(x: row.dock.capsule.minX, y: row.dock.capsule.minY)
            ForEach(row.pieces, id: \.frame.minX) { piece in
                ShelfTrayView(model: tray, center: center, look: look, display: 1).frame(width: piece.frame.width, height: piece.frame.height).offset(x: piece.frame.minX, y: piece.frame.minY)
            }
        }
        .frame(width: screen.width, height: screen.height, alignment: .topLeading)
    }

    /// What is on the dock and beside it, and where.
    static func laid(_ host: WidgetHost, _ display: DisplayInfo) -> (center: WidgetCenter, shown: [DockShown], row: DockRow) {
        let center = WidgetCenter(defaults: host.defaults, clock: host.clock)
        for kind in [WidgetKind.system, .weather, .reminders, .calls, .mail] { center.use(kind.type.samples(host).first?.widget ?? kind.make(host), at: .dock) }
        let shown = apps(running: [0, 2, 3, 6], front: 3)
        return (center, shown, Dock.row(tiles: shown.count, size: 46, on: display, shelf: Shelf(left: [], right: [.tray(center.tray)], tube: false)))
    }

    static let made: [(name: String, symbol: String, colours: (UInt32, UInt32))] = [
        ("Lantern", "flame.fill", (0xFFB347, 0xF2622E)), ("Quill", "pencil.line", (0x5AA9FF, 0x2F62F0)), ("Harbour", "sailboat.fill", (0x54D6C8, 0x1690A8)), ("Tally", "chart.bar.fill", (0x7BE08A, 0x23A862)),
        ("Fern", "leaf.fill", (0xBFE36B, 0x62A83A)), ("Atlas", "map.fill", (0xFF8C8C, 0xE0404F)), ("Pebble", "message.fill", (0x86E3A0, 0x25B35A)), ("Juniper", "camera.fill", (0xC9CCD6, 0x7D8396)),
        ("Mosaic", "square.grid.2x2.fill", (0xC79BFF, 0x7A48E0)), ("Orbit", "globe", (0x8FA2FF, 0x4650D8)), ("Kettle", "cup.and.saucer.fill", (0xFFA6CF, 0xE0508F))]

    static func icon(_ index: Int) -> NSImage {
        let (_, symbol, colours) = made[index]
        return NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            let shape = NSBezierPath(roundedRect: rect.insetBy(dx: 5.5, dy: 5.5), xRadius: 12.5, yRadius: 12.5)
            NSGradient(starting: NSColor(Color(RGBA(colours.0))), ending: NSColor(Color(RGBA(colours.1))))?.draw(in: shape, angle: -90)
            let style = NSImage.SymbolConfiguration(pointSize: 25, weight: .semibold).applying(.init(paletteColors: [.white]))
            guard let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(style) else { return true }
            glyph.draw(in: NSRect(x: rect.midX - glyph.size.width / 2, y: rect.midY - glyph.size.height / 2, width: glyph.size.width, height: glyph.size.height))
            return true
        }
    }

    static func apps(running: [Int], front: Int) -> [DockShown] {
        Dock.tiles(items: made.indices.map { .app("sample.\($0)") }, running: running.map { RunningApp("sample.\($0)", front: $0 == front) }).enumerated().map { index, tile in
            tile.what == .trash ? DockShown(tile: tile, icon: NSImage(named: NSImage.trashEmptyName), name: "Trash") : DockShown(tile: tile, icon: icon(index), name: made[index].name, badge: index == 6 ? "3" : nil)
        }
    }

    // MARK: Close-ups

    /// A card of each widget, in five columns.
    private static func cards(_ theme: Theme, _ host: WidgetHost, _ folder: URL) {
        let columns: [[WidgetKind]] = [[.system, .notes], [.weather, .reminders], [.tools, .calls], [.agents, .mail], [.photos, .windows]]
        let sized = columns.map { kinds in
            kinds.compactMap { kind -> (AnyView, CGSize)? in
                guard let widget = kind.type.samples(host).first?.widget else { return nil }
                let card = WidgetCard(widget: widget, theme: theme), size = DockPanel.size(card.environment(\.moment, now), width: widget.cardWidth, in: CGSize(width: 1446, height: 2000))
                return (AnyView(card.frame(width: size.width, height: size.height)), size)
            }
        }
        let width = sized.map { $0.map(\.1.width).max() ?? 0 }.reduce(0, +) + 16 * 6, height = (sized.map { $0.map(\.1.height).reduce(0, +) + 16 }.max() ?? 0) + 32
        let all = HStack(alignment: .top, spacing: 16) { ForEach(sized.indices, id: \.self) { column in VStack(spacing: 16) { ForEach(sized[column].indices, id: \.self) { sized[column][$0].0 } } } }
        let size = CGSize(width: width, height: height)
        draw(all.padding(16).frame(width: width, height: height, alignment: .top).background(wall(theme, .aurora, CGSize(width: max(width, height * 1.54), height: height))), size, folder, "readme-widgets")
    }

    /// The song as a card, and the equalizer.
    private static func player(_ theme: Theme, _ folder: URL) {
        let model = MusicModel()
        model.playback = Playback(song: Song(title: "Slow tide", artist: "Paper Harbour", length: 220), playing: true, position: 83, at: now)
        (model.theme, model.awake, model.volume, model.cover, model.shaping) = (theme, true, 0.6, cover, .shaping)
        model.equalizer = Equalizer(on: true, gains: [5, 4, 2, 0, -1, -2, 0, 1.5, 3, 4])
        let sizes = theme.player, shape = RoundedRectangle(cornerRadius: sizes.corner, style: .continuous), sound = CGSize(width: sizes.sound.width, height: sizes.sound.height - MusicSize.strip)
        let row = HStack(alignment: .center, spacing: 40) {
            MusicView(model: model).frame(width: sizes.card.width, height: sizes.card.height).clipShape(shape)
            SoundView(model: model, isPossible: true).frame(width: sound.width, height: sound.height).background(Color(theme.panelFill)).clipShape(shape)
        }
        let size = CGSize(width: 1000, height: sound.height + 60)
        draw(row.frame(width: size.width, height: size.height).background(wall(theme, .aurora, size)), size, folder, "readme-player")
    }
}
