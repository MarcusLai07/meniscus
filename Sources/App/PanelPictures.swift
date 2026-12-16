// `--panels DIR`: pictures of the clock's and the battery's panels and of the pill in every palette, the
// bar in every style, the clock faces and the settings pages, with made-up events and icons. Draws nothing on the screen and asks for nothing.

import AppKit
import BarModel
import Engine
import SwiftUI

@MainActor
enum PanelPictures {
    static func save(to path: String) {
        let folder = URL(fileURLWithPath: path), now = Date()
        func sample(_ percent: Int, charging: Bool = false, plugged: Bool = false) -> BatterySample {
            BatterySample(time: now, percent: percent, watts: 9.4, charging: charging, pluggedIn: charging || plugged, minutesLeft: 214)
        }
        let history = (0 ..< 360).map { minute in
            BatterySample(time: now.addingTimeInterval(Double(minute - 360) * 60), percent: 100 - minute / 8, watts: 8 + 5 * sin(Double(minute) / 23) + Double(minute % 7) / 3,
                          charging: false, pluggedIn: false, temperature: 33 + sin(Double(minute) / 40))
        }
        for theme in Theme.all {
            for (name, access) in [("events", CalendarReader.Access.allowed), ("ask", .unasked)] where name == "events" || theme.id == "classic" {
                let model = ClockModel(access: access, sample: access == .allowed ? AgendaEvent.samples(now) : [])
                draw(ClockPanel(theme: theme, model: model, openCalendar: { _ in }), ClockPanel.size, folder, "clock-\(name)-\(theme.id)")
                if name == "events" { draw(ClockPanel(theme: theme, model: model, openCalendar: { _ in }, picked: now), ClockPanel.size, folder, "clock-today-\(theme.id)") }
            }
            let powers = [("out", PowerReading(system: 9.4, adapter: nil, battery: -9.4, charging: false, temperature: 33.3, cycles: 75), sample(55)),
                          ("both", PowerReading(system: 27.7, adapter: .init(watts: 13.5, limit: 15), battery: -14.2, charging: false, temperature: 33.3, cycles: 75), sample(80, plugged: true)),
                          ("in", PowerReading(system: 11.2, adapter: .init(watts: 58.6, limit: 70), battery: 46.1, charging: true, temperature: 35.8, cycles: 75), sample(62, charging: true)),
                          ("rest", PowerReading(system: 7.2, adapter: .init(watts: 7.7, limit: 15), battery: 0, charging: false, temperature: 34, cycles: 75), sample(80, plugged: true))]
            for (name, power, latest) in powers where name == "both" || theme.id == "tokyo" {
                let panel = BatteryView(theme: theme, latest: latest, history: history, sample: (power, 100)) {}
                draw(panel, DropPanel.size(panel, width: BatteryView.width), folder, "battery-\(name)-\(theme.id)")
            }
            let pills = VStack(spacing: 6) {
                ForEach([sample(100), sample(55), sample(34), sample(18), sample(72, charging: true), sample(80, plugged: true), sample(100, plugged: true)], id: \.self) { battery in
                    pill(theme, battery).frame(width: 211, height: 24)
                }
            }
            draw(pills.padding(8).background(Color(theme.barFill ?? RGBA(0x3A5FA0))), CGSize(width: 227, height: 220), folder, "pill-\(theme.id)")
        }
        // The Timeline at both edges, with the pointer on a call and away; and the clock counting down.
        for palette in ["synthwave", "tokyo", "classic", "nord"] {
            let theme = Theme.named(palette)
            let noon = Calendar.current.date(bySettingHour: 13, minute: 20, second: 0, of: now) ?? now
            for edge in [TimelineEdge.left, .right] {
                timeline(theme, edge, noon, folder, "timeline-\(edge)-\(palette)")
            }
            let cues = VStack(spacing: 6) {
                ForEach([8.0, 10, 0], id: \.self) { minutes in
                    let start = now.addingTimeInterval(minutes * 60)
                    let event = AgendaEvent(id: "cue", title: "Planning", start: start, end: start.addingTimeInterval(1800), color: RGBA(0xBF5AF2),
                                            link: minutes == 10 ? nil : MeetingLink.find(in: ["https://zoom.us/j/0"]))
                    pill(theme, sample(55), [event]).frame(width: 211, height: 24)
                }
            }
            draw(cues.padding(8).background(Color(theme.barFill ?? RGBA(0x3A5FA0))), CGSize(width: 227, height: 100), folder, "cue-\(palette)")
        }
        // The Visualizer on a dark and a pale wallpaper, with a loud beat, soft treble and nothing.
        let dark = [RGBA(0x1B2A5E), RGBA(0x4A74C8)], pale = [RGBA(0xF1ECE2), RGBA(0xBFD2E6)]
        for look in [VisualizerLook.aurora, .curtain] {
            light(look, sound(-1.2, -0.07), dark, folder, "light-\(look)-loud-dark")
            light(look, sound(-1.2, -0.07), pale, folder, "light-\(look)-loud-pale")
            light(look, sound(-5.2, 0.055), dark, folder, "light-\(look)-soft-dark")
            light(look, nil, dark, folder, "light-\(look)-rest-dark")
        }
        for style in BarStyle.allCases {
            draw(VStack(spacing: 5) { ForEach(Palette.all) { BarPreview(theme: Theme($0, style: style)) } }.padding(6), CGSize(width: 420, height: 35 * Palette.all.count + 7), folder, "style-\(style)")
        }
        for palette in ["tokyo", "synthwave", "classic"] {
            let rows = VStack(spacing: 6) {
                ForEach(BarStyle.allCases, id: \.self) { style in
                    ForEach(AppMenus.allCases, id: \.self) { menus in left(Theme(.named(palette), style: style), menus) }
                }
            }
            draw(rows.padding(6), CGSize(width: 520, height: 36 * 15 + 6), folder, "left-\(palette)")
        }
        for palette in Palette.all {
            let theme = Theme(palette, style: .neon)
            draw(VStack(spacing: 0) { tray(theme, out: nil); tray(theme, out: 4) }, CGSize(width: 440, height: 172), folder, "tray-\(theme.id)")
        }
        for face in ClockFace.allCases {
            draw(PanelChrome(theme: .classic) { ClockRow(theme: .classic, face: face) }, CGSize(width: 320, height: 136), folder, "face-\(face)")
        }
        let calendars = [("Home", "iCloud", 0x30D158), ("Work", "iCloud", 0xBF5AF2), ("Birthdays", "Other", 0xFF9F0A)].map {
            CalendarChoice(id: $0.0, name: $0.0, account: $0.1, color: RGBA(UInt32($0.2)))
        }
        let settings = SettingsModel(), clock = ClockModel(access: .allowed, sample: [], calendars: calendars, off: ["Work"])
        settings.state.items = (1 ... 7).map { index in
            SettingsItem(id: ItemID(owner: "sample.\(index)", key: "#0"), name: "App \(index)", detail: "", icon: NSImage(systemSymbolName: "\(index).square", accessibilityDescription: nil),
                         pictureWidth: 22, hidden: index > 5, onBar: true, movable: index != 2)
        }
        settings.state.look = Look(palette: "custom")
        for page in SettingsPage.allCases {
            settings.page = page
            draw(SettingsView(model: settings, clock: clock, updates: Updates(sample: .latest(Date()), version: Version("0.2.0"))).background(Color(NSColor.windowBackgroundColor)),
                 SettingsView.size, folder, "settings-\(page.rawValue.lowercased())")
        }
        settings.state.login = .refused
        let release = Release(version: Version("0.3.0")!, notes: "**New**\n- A widget for the weather, with the week ahead in a panel that opens below it.\n- Icons keep their order when a display is unplugged.\n\n**Fixed**\n- The clock no longer skips a second.",
                              zip: URL(filePath: "/"), size: 1, digest: "")
        let states: [(String, UpdateState)] = [("offered", .offered(release)), ("installing", .installing(release)), ("failed", .failed("The GitHub CLI isn’t signed in as Somebody. Sign in with: gh auth login", release))]
        for (name, state) in states {
            draw(SettingsView(model: settings, clock: clock, updates: Updates(sample: state, version: Version("0.2.0"))).background(Color(NSColor.windowBackgroundColor)),
                 SettingsView.size, folder, "update-\(name)")
        }
        print("saved to \(folder.path); calendars: \(CalendarReader().access)")
    }

    /// The left end of a bar and a run of hidden icons beside a shown one, as the planner lays them out.
    private static func left(_ theme: Theme, _ menus: AppMenus) -> some View {
        let display = DisplayInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 508, height: 400), barHeight: 30)
        let names: [(String, CGFloat, CGFloat)] = [("", 10, 34), ("Finder", 43, 62), ("File", 104, 38), ("Edit", 141, 41), ("View", 181, 45), ("Window", 225, 64), ("Help", 288, 46)]
        let titles = names.dropFirst().map { BarTitle(name: $0.0, span: $0.1 ... ($0.1 + $0.2)) }
        let items = (0 ..< 4).map { index in
            Item(id: ItemID(owner: "sample.\(index)", key: "#0"), pid: 1, title: "", frame: CGRect(x: 370 + CGFloat(index) * 33, y: 0, width: 34, height: 30), source: .read, kind: .thirdParty)
        }
        let bar = BarSnapshot(display: display, focused: true, items: items, menus: 10 ... 334, appMenus: 43 ... 334, titles: titles, menusSource: .read)
        let runs = Arrange.hiddenRuns(bar, wishes: Wishes(hidden: Set(items.prefix(3).map(\.id))), theme: theme)
        let cover = menus.drawn.flatMap { Plan.menusCover(bar, theme: theme, showing: $0) }
        let shapes = Plan.backdrop(bar, theme: theme, pill: nil, cover: cover?.rect, runs: runs)
        let back = BackdropModel(), front = CoverModel(), hidden = HiddenCoverModel()
        back.apply(BackdropState(theme: theme, shapes: shapes))
        let shown = cover ?? Plan.appleCover(bar, theme: theme)!, x = shown.rect.minX, run = runs[0]
        front.apply(CoverState(theme: theme, apple: shown.apple.offsetBy(dx: -x, dy: 0), titles: shown.titles.map { BarTitle(name: $0.name, span: ($0.span.lowerBound - x) ... ($0.span.upperBound - x)) },
                               button: shown.button?.offsetBy(dx: -x, dy: 0), island: shown.island?.offsetBy(dx: -x, dy: 0), menus: menus))
        hidden.apply(HiddenCoverState(theme: theme, menus: menus, handle: run.handle.offsetBy(dx: -run.rect.minX, dy: 0),
                                      pieces: shapes.filter { $0.role == BarShape.Role.items && $0.rect.intersects(run.rect) }.map { $0.rect.offsetBy(dx: -run.rect.minX, dy: 0) }))
        return ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(RGBA(0x4E7AC4)), Color(RGBA(0x4470B8))], startPoint: .leading, endPoint: .trailing)
            BackdropView(model: back)
            if menus == .all { ForEach(titles, id: \.name) { title in Text(title.name).font(.system(size: 13)).foregroundStyle(.white).at(CGRect(x: title.span.lowerBound, y: 0, width: title.span.upperBound - title.span.lowerBound, height: 30)) } }
            Image(systemName: "wifi").foregroundStyle(.white).at(items[3].frame)
            CoverView(model: front).at(shown.rect)
            HiddenCoverView(model: hidden).at(run.rect)
        }
        .frame(width: 508, height: 30).clipped()
    }

    /// Hidden icons with the reveal bar open under their arrow, or with the menu of one open instead.
    private static func tray(_ theme: Theme, out: Int?) -> some View {
        let display = DisplayInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 440, height: 400), barHeight: 30)
        let symbols = ["circle.hexagongrid.fill", "shippingbox.fill", "paperplane.fill", "bolt.fill", "play.circle", "leaf.fill", "moon.fill", "wifi", "hare.fill", "tortoise.fill", "gauge"]
        let items = symbols.indices.map { index in
            Item(id: ItemID(owner: "sample.\(index)", key: "#0"), pid: 1, title: "", frame: CGRect(x: 60 + CGFloat(index) * 33, y: 0, width: 34, height: 30), source: .read, kind: .thirdParty)
        }
        let bar = BarSnapshot(display: display, focused: true, items: items, menus: nil)
        let runs = Arrange.hiddenRuns(bar, wishes: Wishes(hidden: Set(items.prefix(9).map(\.id))), theme: theme, uncovered: Set(out.map { [items[$0].id] } ?? []))
        let shapes = Plan.backdrop(bar, theme: theme, pill: nil, runs: runs), back = BackdropModel()
        back.apply(BackdropState(theme: theme, shapes: shapes))
        let entries = items.prefix(9).enumerated().map { index, item in
            // Apps have an icon and macOS's own items a symbol.
            [4, 6, 7].contains(index) ? RevealEntry(id: item.id, name: "", width: 34, symbol: symbols[index])
                : RevealEntry(id: item.id, name: "", icon: NSWorkspace.shared.icon(for: [.application, .folder, .png, .mp3, .zip][index % 5]), width: 34)
        }
        let size = RevealView.size(entries, barHeight: 30)
        return ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(RGBA(0x4E7AC4)), Color(RGBA(0x24407A))], startPoint: .top, endPoint: .bottom)
            BackdropView(model: back).frame(height: 30)
            ForEach(items.indices.filter { $0 > 8 || $0 == out }, id: \.self) { index in Image(systemName: symbols[index]).foregroundStyle(.white).at(items[index].frame) }
            ForEach(Array(runs.enumerated()), id: \.offset) { _, run in
                let model = HiddenCoverModel()
                let _ = model.apply(HiddenCoverState(theme: theme, open: out == nil, handle: run.handle.offsetBy(dx: -run.rect.minX, dy: 0),
                                                     pieces: shapes.filter { $0.role == BarShape.Role.items && $0.rect.intersects(run.rect) }.map { $0.rect.offsetBy(dx: -run.rect.minX, dy: 0) }))
                HiddenCoverView(model: model).at(run.rect)
            }
            if out == nil {
                RevealView(theme: theme, entries: entries, barHeight: 30, press: { _ in })
                    .at(CGRect(x: min(runs[0].handle.midX - size.width / 2, 434 - size.width).rounded(), y: 36, width: size.width, height: size.height))
            }
        }
        .frame(width: 440, height: 86).clipped()
    }

    /// Made-up loudness, so many tens at the bass and so many more with each band.
    private static func sound(_ bass: Double, _ slope: Double) -> [Double] {
        (0 ..< Spectrum.count).map { band in
            let at = Double(band), uneven = 0.35 * (1 + sin(at * 1.7))
            return pow(10, bass + slope * at - uneven)
        }
    }

    private static func light(_ look: VisualizerLook, _ powers: [Double]?, _ wall: [RGBA], _ folder: URL, _ name: String) {
        var moment = VisualizerMoment(look: look, time: 41, glow: Theme.named("synthwave").glow)
        for _ in 0 ..< 60 { moment.spectrum.take(powers, after: 1 / 30) }
        let size = CGSize(width: 1470, height: 956), height = look == .curtain ? 344 : size.height
        guard let picture = VisualizerPainter.shared?.picture(moment, CGSize(width: size.width, height: height)) else { return }
        draw(ZStack(alignment: .top) {
            LinearGradient(colors: wall.map { Color($0) }, startPoint: .top, endPoint: .bottom)
            Image(decorative: picture, scale: 1).padding(.top, look == .curtain ? 33 : 0)
        }, size, folder, name)
    }

    private static func timeline(_ theme: Theme, _ edge: TimelineEdge, _ now: Date, _ folder: URL, _ name: String) {
        let clock = ClockModel(access: .allowed, sample: AgendaEvent.samples(now)), model = DayTimelineModel(), height: CGFloat = 820
        // Glass isn't drawn off screen.
        (model.theme, model.edge) = (theme, edge)
        let (top, ruler, events) = DayRulerView.read(clock, now: now, height: height)
        let call = ruler.blocks(events).first { $0.event.link != nil && $0.event.start > now }!
        model.pointer = (call.top + call.bottom) / 2
        model.hovered = [call.event]
        let card = DayCardView(model: model, clock: clock, at: now), rail = DayRulerView(model: model, clock: clock, at: now).frame(width: DayRulerView.width, height: height)
        let placed = card.padding(.top, top + model.pointer! - 45)
        let row = HStack(alignment: .top, spacing: 8) {
            if edge == .left { rail; placed } else { placed; rail }
        }
        draw(row.padding(8).background(Color(RGBA(0x3A5FA0))), CGSize(width: 320, height: height + 16), folder, name)
    }

    private static func pill(_ theme: Theme, _ battery: BatterySample, _ events: [AgendaEvent] = []) -> some View {
        let model = PillModel()
        model.apply(PillState(theme: theme, showsBattery: true, showsControlCenter: true, showsClock: true, battery: battery))
        return PillView(model: model, clock: ClockModel(access: .allowed, sample: events))
    }

    private static func draw<Content: View>(_ content: Content, _ size: CGSize, _ folder: URL, _ name: String) {
        let view = NSHostingView(rootView: content.environment(\.colorScheme, .dark))
        // What doesn't fit loses its edges.
        let least = NSHostingController(rootView: content).sizeThatFits(in: CGSize(width: size.width, height: 0)).height
        if least > size.height + 0.5 { print("\(name) needs \(least) of height and gets \(size.height)") }
        view.sizingOptions = []
        view.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        // A few turns of the run loop, for what is drawn only once it appears.
        for _ in 0 ..< 6 { RunLoop.current.run(until: Date().addingTimeInterval(0.03)); view.layoutSubtreeIfNeeded() }
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
    }
}

extension AgendaEvent {
    /// Made-up events around a moment, for pictures and for trying things without a calendar.
    static func samples(_ now: Date) -> [AgendaEvent] {
        let today = Calendar.current.startOfDay(for: now), zoom = MeetingLink.find(in: ["https://zoom.us/j/0"])
        func event(_ title: String, _ start: Date, _ hours: Double, _ color: UInt32, allDay: Bool = false, place: String? = nil, link: MeetingLink? = nil) -> AgendaEvent {
            AgendaEvent(id: "\(title) \(start)", title: title, start: start, end: start.addingTimeInterval(hours * 3600), allDay: allDay, color: RGBA(color), place: place, link: link)
        }
        func day(_ days: Double, _ hour: Double) -> Date { today.addingTimeInterval(days * 86400 + hour * 3600) }
        return [event("Design review", now.addingTimeInterval(-900), 0.75, 0x0A84FF, link: zoom), event("Coffee with Sam", now.addingTimeInterval(1500), 1, 0xFF9F0A, place: "Corner café"),
                event("Planning", now.addingTimeInterval(2700), 1.25, 0xBF5AF2, link: zoom), event("Stand-up", day(0, 9), 0.25, 0x64D2FF, link: zoom), event("Rent is due", day(0, 0), 24, 0x30D158, allDay: true),
                event("Dentist", day(1, 9), 0.5, 0xFF453A), event("Team day", day(2, 0), 24, 0x30D158, allDay: true),
                event("Flight home", day(5, 18), 3, 0xBF5AF2), event("Gym", day(-3, 7), 1, 0xFF9F0A), event("Dinner", day(5, 20), 2, 0x0A84FF)]
    }
}
