// `--panels DIR`: pictures of the clock's and the battery's panels and of the pill in every palette, the
// bar, its widgets and the player in every style, solid and see-through, the clock faces and the settings pages, with made-up
// events, songs and icons. Draws nothing on the screen and asks for nothing.

import AppKit
import BarModel
import Engine
import SwiftUI

@MainActor
enum PanelPictures {
    /// The moment they all show: a Thursday morning. The same at every run, so that two can be compared (scripts/same-pictures.sh).
    static let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 10, minute: 9, second: 26))!

    /// The colours each of the cut styles was first drawn in.
    static let colours: [BarStyle: String] = [.console: "gruvbox", .instrument: "ember", .matrix: "mono", .blocks: "synthwave", .sticker: "catppuccin", .broadsheet: "nord"]

    /// Each cut style in those colours and on paper, with levels in their colours.
    static var cuts: [(String, Theme)] {
        BarStyle.allCases.filter { $0.cut != nil }.flatMap { style in
            [("\(style)", Theme(.named(colours[style]), style: style)), ("\(style)-pale", Look(palette: "custom", style: style, base: RGBA(0xFAF4E8), accent: RGBA(0x2A6FDB)).theme)].map { name, theme in
                var theme = theme
                theme.levels = true
                return (name, theme)
            }
        }
    }

    /// Which pictures this run draws, so that several can share the work (scripts/pictures.sh): every so-manieth, and those with
    /// one of these in their names.
    static var share = (part: 0, of: 1), named: [String] = []
    private static var turn = 0

    private static func isWanted(_ name: String) -> Bool {
        guard named.isEmpty || named.contains(where: name.contains) else { return false }
        defer { turn += 1 }
        return turn % share.of == share.part
    }

    static func save(to path: String) {
        let folder = URL(fileURLWithPath: path), noon = Calendar.current.date(bySettingHour: 13, minute: 20, second: 0, of: now) ?? now
        // Many, and only for the README.
        if named.contains(where: { $0.hasPrefix("readme") }) { return showcase(folder) }
        if named == ["film"] { return ShowcaseFilm().draw(folder, share) }
        MainActor.assumeIsolated { saveWidgets(to: path) }
        func sample(_ percent: Int, charging: Bool = false, plugged: Bool = false) -> BatterySample {
            BatterySample(time: now, percent: percent, watts: 9.4, charging: charging, pluggedIn: charging || plugged, minutesLeft: 214)
        }
        let history: [BatterySample] = (0 ..< 360).map { minute in
            let at = Double(minute), watts: Double = 8 + 5 * sin(at / 23) + Double(minute % 7) / 3, temperature: Double = 33 + sin(at / 40)
            return BatterySample(time: now.addingTimeInterval((at - 360) * 60), percent: 100 - minute / 8, watts: watts,
                                 charging: false, pluggedIn: false, temperature: temperature)
        }
        for theme in Theme.all {
            for (name, access) in [("events", CalendarReader.Access.allowed), ("ask", .unasked)] where name == "events" || theme.id == "classic" {
                let model = ClockModel(access: access, sample: access == .allowed ? AgendaEvent.samples(now) : [])
                draw(ClockPanel(theme: theme, model: model, openCalendar: { _ in }), theme.panel.clock, folder, "clock-\(name)-\(theme.id)")
                if name == "events" { draw(ClockPanel(theme: theme, model: model, openCalendar: { _ in }, picked: now), theme.panel.clock, folder, "clock-today-\(theme.id)") }
            }
            let powers = [("out", PowerReading(system: 9.4, adapter: nil, battery: -9.4, charging: false, temperature: 33.3, cycles: 75), sample(55)),
                          ("both", PowerReading(system: 27.7, adapter: .init(watts: 13.5, limit: 15), battery: -14.2, charging: false, temperature: 33.3, cycles: 75), sample(80, plugged: true)),
                          ("in", PowerReading(system: 11.2, adapter: .init(watts: 58.6, limit: 70), battery: 46.1, charging: true, temperature: 35.8, cycles: 75), sample(62, charging: true)),
                          ("rest", PowerReading(system: 7.2, adapter: .init(watts: 7.7, limit: 15), battery: 0, charging: false, temperature: 34, cycles: 75), sample(80, plugged: true))]
            for (name, power, latest) in powers where name == "both" || theme.id == "tokyo" {
                let panel = BatteryView(theme: theme, latest: latest, history: history, sample: (power, 100)) {}
                draw(panel, DropPanel.size(panel, width: theme.panel.battery), folder, "battery-\(name)-\(theme.id)")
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
            for edge in [TimelineEdge.left, .right] {
                timeline(theme, edge, noon, folder, "timeline-\(edge)-\(palette)")
            }
            let cues = VStack(spacing: 6) {
                ForEach([8.0, 10, 0], id: \.self) { minutes in
                    pill(theme, sample(55), [cue(minutes)]).frame(width: 211, height: 24)
                }
            }
            draw(cues.padding(8).background(Color(theme.barFill ?? RGBA(0x3A5FA0))), CGSize(width: 227, height: 100), folder, "cue-\(palette)")
        }
        dock(folder)
        // The Visualizer on a dark and a pale wallpaper, with a loud beat, soft treble and nothing.
        let dark = [RGBA(0x1B2A5E), RGBA(0x4A74C8)], pale = [RGBA(0xF1ECE2), RGBA(0xBFD2E6)]
        for look in [VisualizerLook.aurora, .curtain, .tide] {
            light(look, sound(-1.2, -0.07), dark, folder, "light-\(look)-loud-dark")
            light(look, sound(-1.2, -0.07), pale, folder, "light-\(look)-loud-pale")
            light(look, sound(-5.2, 0.055), dark, folder, "light-\(look)-soft-dark")
            light(look, nil, dark, folder, "light-\(look)-rest-dark")
        }
        // A picture for each style and palette, so that a new one changes none of the others.
        for style in BarStyle.allCases {
            for palette in Palette.all {
                draw(BarPreview(theme: Theme(palette, style: style)).padding(6), CGSize(width: 420, height: 42), folder, "style-\(style)-\(palette.id)")
            }
            for palette in ["tokyo", "synthwave", "classic"] {
                inBoth(palette, style) { theme, clear in
                    let rows = VStack(spacing: 6) { ForEach(AppMenus.allCases, id: \.self) { menus in left(theme, menus) } }
                    draw(rows.padding(6), CGSize(width: 520, height: 36 * 3 + 6), folder, "left-\(style)-\(palette)\(clear)")
                }
            }
            inBoth("tokyo", style) { theme, clear in
                let batteries = [sample(55), sample(18), sample(72, charging: true)]
                let pills = VStack(spacing: 6) { ForEach(batteries, id: \.self) { pill(theme, $0).frame(width: 211, height: 27) } }
                draw(onWall(pills, theme), CGSize(width: 227, height: 109), folder, "bar-pill-\(style)\(clear)")
                draw(VStack(spacing: 0) { tray(theme, out: nil); tray(theme, out: 4) }, CGSize(width: 440, height: 172), folder, "bar-tray-\(style)\(clear)")
                widgets(theme, folder, "\(style)\(clear)")
                player(theme, folder, "\(style)\(clear)")
                timeline(theme, .left, noon, folder, "timeline-style-\(style)\(clear)")
            }
        }
        // The Timeline in Liquid: both edges, light and dark colours, see-through.
        for palette in ["meniscus", "ocean", "synthwave", "mono", "gruvbox"] {
            for edge in [TimelineEdge.left, .right] { timeline(Theme(.named(palette), style: .liquid), edge, noon, folder, "liquid-timeline-\(edge)-\(palette)") }
            timeline(Theme(.named(palette), style: .liquid, opacity: 0.05), .left, noon, folder, "liquid-timeline-clear-\(palette)")
        }
        // On colours of one's own that text only just reads on.
        timeline(Look(palette: "custom", style: .liquid, base: RGBA(0x0066FF), accent: RGBA(0xFF5CAA)).theme, .left, noon, folder, "liquid-timeline-own")
        // The player in Liquid with a cover, as its window cuts it: playing, on its way, in trouble, and a long title.
        for palette in ["meniscus", "ocean", "mono", "gruvbox"] {
            let theme = Theme(.named(palette), style: .liquid), shape = RoundedRectangle(cornerRadius: theme.player.corner, style: .continuous)
            let songs = [("Slow tide", true, false, nil), ("Slow tide", false, true, nil), ("Slow tide", false, false, MusicTrouble.unreachable), ("The very long title of a song that has no end", true, false, nil)]
            let cards = VStack(spacing: 10) {
                ForEach(songs.indices, id: \.self) { index in
                    let model = MusicModel(), (title, playing, loading, trouble) = songs[index]
                    let _ = model.playback = Playback(song: Song(title: title, artist: "Paper Harbour", length: 220), playing: playing, position: 83, at: now)
                    let _ = (model.theme, model.awake, model.loading, model.trouble, model.cover) = (theme, index != 1, loading, trouble, cover)
                    MusicView(model: model).frame(width: theme.player.card.width, height: theme.player.card.height).clipShape(shape)
                }
                let model = MusicModel(), _ = model.playback = Playback(song: Song(title: "Slow tide", artist: "Paper Harbour", length: 220), playing: true, position: 83, at: now)
                let _ = (model.theme, model.awake, model.browsing, model.cover) = (theme, true, true, cover)
                MusicView(model: model).frame(width: MusicSize.open.width, height: MusicSize.strip)
            }
            draw(cards.padding(10).background(Color(RGBA(0x3A5FA0))), CGSize(width: 440, height: 604), folder, "liquid-player-\(palette)")
        }
        // Liquid on a whole bar, also in two colours of one's own.
        let own = Look(palette: "custom", style: .liquid, base: RGBA(0xFAF4E8), accent: RGBA(0x2A6FDB))
        for look in ["meniscus", "ocean", "gruvbox"].map({ Look(palette: $0, style: .liquid) }) + [own] {
            for opacity in [1, UserDefaults.usualOpacity] {
                let theme = Theme(look.colours, style: .liquid, opacity: opacity), clear = opacity < 1 ? "-clear" : ""
                draw(bar(theme, sample(80)), CGSize(width: 1470, height: 45), folder, "bar-liquid-\(look.palette)\(clear)")
                if look.palette == "ocean" { draw(bar(theme, sample(80), filled: true), CGSize(width: 1470, height: 45), folder, "bar-liquid-filled\(clear)") }
                if look.palette == "ocean" { draw(bar(theme, sample(34), lit: true), CGSize(width: 1470, height: 45), folder, "bar-liquid-lit\(clear)") }
                if look.palette == "ocean" { for at in [6.0, 83, 219] { draw(bar(theme, sample(8, charging: true), beside: at), CGSize(width: 1470, height: 45), folder, "bar-liquid-beside-\(Int(at))\(clear)") } }
            }
        }
        let cues = VStack(spacing: 9) { ForEach([8.0, 10, 0], id: \.self) { pill(Theme(.named("meniscus"), style: .liquid), sample(55), [cue($0)]).frame(width: 211, height: 27) } }
        draw(onWall(cues, Theme(.named("meniscus"), style: .liquid)), CGSize(width: 240, height: 115), folder, "cue-liquid")
        // The battery in Liquid, four times as large: at every level, and charging with bubbles.
        for palette in ["meniscus", "ocean", "mono"] {
            let theme = Theme(.named(palette), style: .liquid)
            let states: [(BatterySample, Double?)] = [(sample(100), nil), (sample(80), nil), (sample(55), nil), (sample(34), nil), (sample(12), nil), (sample(80, plugged: true), nil),
                                                      (sample(72, charging: true), nil), (sample(72, charging: true), 1.9), (sample(96, charging: true), 2.6)]
            let row = HStack(spacing: 10) { ForEach(states.indices, id: \.self) { LiquidBattery(sample: states[$0].0, theme: theme, still: states[$0].1) } }
            draw(row.foregroundStyle(Color(theme.text)).scaleEffect(4).frame(width: 1560, height: 90).background(Color(theme.pillFill)), CGSize(width: 1560, height: 90), folder, "liquid-battery-\(palette)")
        }
        // How the panels pour out of the bar, and let go of it.
        let sea = Theme(.named("meniscus"), style: .liquid), hazy = Theme(.named("ocean"), style: .liquid, opacity: 0.4)
        let pours: [(CGFloat, CGFloat)] = [(0, 0), (0.06, 0), (0.15, 0), (0.3, 0), (0.5, 0), (0.75, 0), (1, 0), (1.04, 0)]
        let calendar = Opened(kind: .calendar, size: sea.panel.clock, content: AnyView(ClockPanel(theme: sea, model: ClockModel(access: .allowed, sample: AgendaEvent.samples(now)), openCalendar: { _ in })))
        film(sea, sample(80), calendar, pours, folder, "pour-clock")
        func icons(_ count: Int, _ theme: Theme) -> Opened {
            let entries = (0 ..< count).map { index in
                let id = ItemID(owner: "sample.\(index)", key: "#0")
                return index % 3 == 2 ? RevealEntry(id: id, name: "", width: 34, symbol: ["moon.fill", "wifi", "hare.fill"][index / 3 % 3])
                    : RevealEntry(id: id, name: "", icon: NSWorkspace.shared.icon(for: [.application, .folder, .png, .mp3, .zip][index % 5]), width: 34)
            }
            return Opened(kind: .hidden, size: RevealView.size(entries, theme, barHeight: 33), content: AnyView(RevealView(theme: theme, entries: entries, barHeight: 33, press: { _ in })))
        }
        film(hazy, sample(80), icons(8, hazy), pours, folder, "pour-tray")
        film(sea, sample(80), icons(8, sea), [(1, 0), (1, 0.3), (1, 0.6), (1, 1)], folder, "pour-loose")
        // The hidden icons: few, none, more than there is room for under the arrow, see-through, and on a bar with no pieces to pour from.
        for (name, count, look, filled) in [("few", 3, sea, false), ("none", 0, sea, false), ("many", 24, sea, false), ("clear", 8, hazy, false), ("filled", 8, sea, true)] {
            let panel = icons(count, look)
            draw(open(look, sample(80), panel, filled: filled), CGSize(width: panel.part.upperBound - panel.part.lowerBound, height: panel.size.height + 59), folder, "open-liquid-tray-\(name)")
        }
        // The clock's panel in Liquid under its bar, also see-through; with nothing in it, and on its own.
        for (name, look) in [("meniscus", Theme(.named("meniscus"), style: .liquid)), ("ocean", Theme(.named("ocean"), style: .liquid)), ("synthwave", Theme(.named("synthwave"), style: .liquid)),
                             ("mono", Theme(.named("mono"), style: .liquid)), ("clear", Theme(.named("ocean"), style: .liquid, opacity: 0.4))] {
            let model = ClockModel(access: .allowed, sample: AgendaEvent.samples(now), face: .liquid)
            let panel = Opened(kind: .calendar, size: look.panel.clock, content: AnyView(ClockPanel(theme: look, model: model, openCalendar: { _ in })))
            draw(open(look, sample(80), panel), CGSize(width: 430, height: panel.size.height + 59), folder, "open-liquid-clock-\(name)")
        }
        for (name, model, picked) in [("today", ClockModel(access: .allowed, sample: AgendaEvent.samples(now), face: .liquid), now), ("ask", ClockModel(access: .unasked, sample: [], face: .liquid), nil),
                                      ("empty", ClockModel(access: .allowed, sample: [], face: .liquid), Optional<Date>.none)] {
            draw(ClockPanel(theme: sea, model: model, openCalendar: { _ in }, picked: picked), sea.panel.clock, folder, "liquid-clock-\(name)")
        }
        // The battery's panel in Liquid: each way the power can go, new, after a night asleep, nearly empty, and in other colours.
        let powers: [(String, PowerReading, BatterySample, [BatterySample])] = [
            ("out", PowerReading(system: 9.4, adapter: nil, battery: -9.4, charging: false, temperature: 33.3, cycles: 75), sample(55), history),
            ("both", PowerReading(system: 27.7, adapter: .init(watts: 13.5, limit: 15), battery: -14.2, charging: false, temperature: 33.3, cycles: 75), sample(80, plugged: true), history),
            ("in", PowerReading(system: 11.2, adapter: .init(watts: 58.6, limit: 70), battery: 46.1, charging: true, temperature: 35.8, cycles: 75), sample(62, charging: true), history),
            ("rest", PowerReading(system: 7.2, adapter: .init(watts: 7.7), battery: 0, charging: false, temperature: 34, cycles: 75), sample(100, plugged: true), []),
            ("slept", PowerReading(system: 8.1, adapter: nil, battery: -8.1, charging: false, temperature: 30, cycles: 75), sample(55), history.filter { abs(now.timeIntervalSince($0.time) - 12000) > 7200 }),
            ("low", PowerReading(system: 8.1, adapter: nil, battery: -8.1, charging: false, temperature: 30, cycles: 75), sample(8), history.map { var one = $0; one.percent = max(8, one.percent - 47); return one })]
        // Green, yellow and red, in both kits: every panel side by side, and the pill's battery under them.
        for (kit, plain) in [("liquid", sea), ("pale", Look(palette: "custom", style: .liquid, base: RGBA(0xFAF4E8), accent: RGBA(0x2A6FDB)).theme), ("classic", Theme.classic)] {
            var theme = plain
            theme.levels = true
            let row = VStack(spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(powers, id: \.0) { one in BatteryView(theme: theme, latest: one.2, history: one.3, sample: (one.1, one.0 == "low" ? 78 : 100)) {}.frame(width: theme.panel.battery) }
                }
                HStack(spacing: 14) {
                    ForEach([100, 80, 60, 45, 30, 20, 8], id: \.self) { BatteryGlyph(sample: sample($0), theme: theme).padding(8).background(Island(theme: theme)) }
                    BatteryGlyph(sample: sample(30, charging: true), theme: theme).padding(8).background(Island(theme: theme))
                    BatteryGlyph(sample: sample(80, plugged: true), theme: theme).padding(8).background(Island(theme: theme))
                }
                .foregroundStyle(Color(theme.text))
            }
            draw(row.padding(16).background(Color(RGBA(0x2A3A5F))), CGSize(width: theme.panel.battery * 6 + 120, height: 640), folder, "levels-battery-\(kit)")
        }
        // The six cut styles: the clock's panel and the battery's side by side, in the colours each was drawn in and in others.
        for (name, theme) in cuts {
            let model = ClockModel(access: .allowed, sample: AgendaEvent.samples(now), face: .liquid), low = powers[5]
            let row = HStack(alignment: .top, spacing: 14) {
                ClockPanel(theme: theme, model: model, openCalendar: { _ in }).frame(width: theme.panel.clock.width, height: theme.panel.clock.height)
                BatteryView(theme: theme, latest: powers[1].2, history: history, sample: (powers[1].1, 100)) {}.frame(width: theme.panel.battery)
                BatteryView(theme: theme, latest: low.2, history: low.3, sample: (low.1, 78)) {}.frame(width: theme.panel.battery)
            }
            draw(row.padding(16).background(Color(RGBA(0x2A3A5F))), CGSize(width: theme.panel.clock.width + theme.panel.battery * 2 + 60, height: theme.panel.clock.height + 32), folder, "cut-panels-\(name)")
        }
        for (name, power, latest, past) in powers {
            let panel = BatteryView(theme: sea, latest: latest, history: past, sample: (power, 100)) {}
            draw(panel, DropPanel.size(panel, width: sea.panel.battery), folder, "liquid-battery-panel-\(name)")
        }
        for (name, look) in [("meniscus", Theme(.named("meniscus"), style: .liquid)), ("ocean", Theme(.named("ocean"), style: .liquid)), ("synthwave", Theme(.named("synthwave"), style: .liquid)),
                             ("mono", Theme(.named("mono"), style: .liquid))] {
            let view = BatteryView(theme: look, latest: powers[1].2, history: history, sample: (powers[1].1, 100)) {}
            let panel = Opened(kind: .battery, size: DropPanel.size(view, width: look.panel.battery), content: AnyView(view))
            draw(open(look, sample(80, plugged: true), panel), CGSize(width: 430, height: panel.size.height + 59), folder, "open-liquid-battery-\(name)")
        }
        // The sizes and weights to choose for the words.
        let texts: [(String, BarStyle, TextLook)] = [("small", .liquid, TextLook(size: .small)), ("small-light", .liquid, TextLook(size: .small, isBold: false)),
                                                     ("medium-light", .liquid, TextLook(size: .medium, isBold: false)), ("light", .liquid, TextLook(isBold: false)),
                                                     ("small-classic", .classic, TextLook(size: .small)), ("large-classic", .classic, TextLook())]
        for (name, style, text) in texts {
            let look = Look(palette: "ocean", style: style, text: text).theme, model = ClockModel(access: .allowed, sample: AgendaEvent.samples(now), face: .liquid)
            let view = BatteryView(theme: look, latest: powers[1].2, history: history, sample: (powers[1].1, 100)) {}
            let battery = Opened(kind: .battery, size: DropPanel.size(view, width: look.panel.battery), content: AnyView(view))
            let calendar = Opened(kind: .calendar, size: look.panel.clock, content: AnyView(ClockPanel(theme: look, model: model, openCalendar: { _ in })))
            for (kind, panel) in [("battery", battery), ("clock", calendar)] {
                // A bar is laid out here for Liquid only.
                if look.kit == .liquid { draw(open(look, sample(80, plugged: true), panel), CGSize(width: 430, height: panel.size.height + 59), folder, "text-\(name)-\(kind)") }
                else { draw(panel.content, panel.size, folder, "text-\(name)-\(kind)") }
            }
            if look.kit == .liquid { draw(bar(look, sample(80)), CGSize(width: 1470, height: 45), folder, "text-\(name)-bar") }
            timeline(look, .left, noon, folder, "text-\(name)-timeline")
            // In Classic the sound and signing in keep the sizes they had: both pictures are the same.
            if look.kit == .standard { panels(look, folder, "text-\(name)") }
        }
        for palette in Palette.all {
            let theme = Theme(palette, style: .classic)
            draw(VStack(spacing: 0) { tray(theme, out: nil); tray(theme, out: 4) }, CGSize(width: 440, height: 172), folder, "tray-\(theme.id)")
        }
        for face in ClockFace.allCases {
            draw(PanelChrome(theme: .classic) { ClockRow(theme: .classic, face: face) }, CGSize(width: 320, height: 136), folder, "face-\(face)")
            let small = Look(text: TextLook(size: .small)).theme
            draw(PanelChrome(theme: small) { ClockRow(theme: small, face: face) }, CGSize(width: 320, height: 136), folder, "text-small-face-\(face)")
        }
        let calendars = [("Home", "iCloud", 0x30D158), ("Work", "iCloud", 0xBF5AF2), ("Birthdays", "Other", 0xFF9F0A)].map {
            CalendarChoice(id: $0.0, name: $0.0, account: $0.1, color: RGBA(UInt32($0.2)))
        }
        let settings = SettingsModel()
        var clock = ClockModel(access: .allowed, sample: [], calendars: calendars, off: ["Work"])
        // The first has no room on the bar, the second is pinned, the last two are hidden.
        settings.state.items = (1 ... 7).map { index in
            SettingsItem(id: ItemID(owner: "sample.\(index)", key: "#0"), name: "App \(index)", detail: "", icon: NSImage(systemSymbolName: "\(index).square", accessibilityDescription: nil),
                         pictureWidth: 22, hidden: index > 5, onBar: true, movable: index > 2, noRoom: index == 1)
        }
        settings.state.look = Look(palette: "custom")
        let usual = Kit.standard.settings.window
        func whole(_ page: SettingsPage, _ height: CGFloat, _ name: String, _ widget: WidgetEntry? = nil) {
            (settings.page, settings.widget) = (page, widget)
            defer { settings.widget = nil }
            draw(SettingsView(model: settings, clock: clock, updates: Updates(sample: .latest(now), version: Version("0.2.0")), height: height).background(Color(NSColor.windowBackgroundColor)),
                 CGSize(width: settings.theme.kit.settings.window.width, height: height), folder, "settings-\(name)")
        }
        let large: [WidgetEntry] = [.music, .workspaces, .timeline, .visualizer]
        for page in SettingsPage.allCases { whole(page, usual.height, page.rawValue.lowercased()) }
        // The dock on, with what its page shows only at times.
        let dockOn = SettingsDock(on: true, size: 56, hides: true, taken: "⌃⌥Space", hiddenAlready: true, copied: 2)
        settings.state.dock = dockOn
        whole(.dock, 1080, "dock-on")
        settings.state.dock = SettingsDock()
        // All of a page at once, in a window as high as it needs.
        settings.state.look = Look(palette: "ocean", style: .liquid, opacity: 0.4, text: TextLook(size: .medium, isBold: false))
        whole(.look, 620, "look-whole")
        // What a page shows only at times: two colours of one's own, more icons and calendars than fit, and what is in the way.
        let few = (clock, settings.state)
        settings.state.look.palette = "custom"
        whole(.look, 720, "look-own")
        settings.state.items = (1 ... 40).map { index in
            SettingsItem(id: ItemID(owner: "sample.\(index)", key: "#0"), name: "App \(index)", detail: index % 4 == 0 ? "Icon \(index)" : "", icon: NSImage(systemSymbolName: "\(index).square", accessibilityDescription: nil),
                         symbol: index % 7 == 0 ? "wifi" : nil, pictureWidth: 22, hidden: index > 34, onBar: index % 9 != 0, movable: index % 5 != 0)
        }
        settings.state.captureAllowed = true
        let icons = settings.state.items
        whole(.icons, usual.height, "icons-many")
        whole(.icons, 1700, "icons-whole")
        settings.state.items = []
        whole(.icons, usual.height, "icons-none")
        clock = ClockModel(access: .allowed, sample: [], calendars: (0 ..< 30).map { index in
            CalendarChoice(id: "\(index)", name: "Calendar \(index + 1)", account: ["Home", "Work", "Club", "Other"][index % 4], color: RGBA([0x30D158, 0xBF5AF2, 0xFF9F0A, 0x0A84FF, 0xFF453A][index % 5]))
        }, off: ["1", "2", "5", "9", "13", "17", "21", "25", "29"])
        let many = clock
        whole(.clock, usual.height, "clock-many")
        whole(.clock, 1500, "clock-whole")
        for (name, access) in [("ask", CalendarReader.Access.unasked), ("refused", .refused)] {
            clock = ClockModel(access: access, sample: [])
            whole(.clock, usual.height, "clock-\(name)")
        }
        (settings.state.timeline, settings.state.displays, settings.state.timelineDisplay) = (.right, [DisplayChoice(id: "1", name: "Built-in Display"), DisplayChoice(id: "2", name: "Display 2")], "2")
        (settings.state.music, settings.state.visualizer, settings.state.hindrance) = (.pill, .curtain, .silence)
        whole(.widgets, 420, "widgets-whole")
        for entry in large { whole(.widgets, 420, "widgets-whole-\(entry.id)", entry) }
        (clock, settings.state) = few
        (settings.state.look, settings.page) = (Look(palette: "custom"), .general)
        settings.state.login = .refused
        let release = Release(version: Version("0.3.0")!, notes: "**New**\n- A widget for the weather, with the week ahead in a panel that opens below it.\n- Icons keep their order when a display is unplugged.\n\n**Fixed**\n- The clock no longer skips a second.",
                              zip: URL(filePath: "/"), size: 1, digest: "")
        let states: [(String, UpdateState)] = [("offered", .offered(release)), ("installing", .installing(release)), ("failed", .failed("GitHub has been asked too often from this network. Try again in an hour.", release))]
        for (name, state) in states {
            draw(SettingsView(model: settings, clock: clock, updates: Updates(sample: state, version: Version("0.2.0"))).background(Color(NSColor.windowBackgroundColor)),
                 usual, folder, "update-\(name)")
        }
        // The same window in Liquid.
        (clock, settings.state) = few
        for (name, look) in [("", Look(palette: "meniscus", style: .liquid, opacity: 0.4)), ("-gruvbox", Look(palette: "gruvbox", style: .liquid, opacity: 0.4)),
                             ("-pale", Look(palette: "custom", style: .liquid, base: RGBA(0xF1ECE2), accent: RGBA(0xFF5CAA), opacity: 0.4)),
                             ("-small", Look(palette: "ocean", style: .liquid, opacity: 0.4, text: TextLook(size: .small, isBold: false)))] {
            (settings.state.look, settings.opened) = (look, look)
            whole(.look, Kit.liquid.settings.window.height, "liquid-look\(name)")
            whole(.look, 1040, "liquid-look-whole\(name)")
        }
        let height = Kit.liquid.settings.window.height, ours = Look(palette: "meniscus", style: .liquid, opacity: 0.4)
        (settings.state.look, settings.opened) = (ours, ours)
        for style in BarStyle.allCases where style.cut != nil {
            settings.state.look = Look(palette: colours[style] ?? "meniscus", style: style)
            settings.opened = settings.state.look
            for (page, height) in [(SettingsPage.look, 1040.0), (.clock, 900), (.icons, 700), (.dock, 700)] { whole(page, height, "cut-\(page)-\(style)") }
            whole(.widgets, 420, "cut-widgets-\(style)-timeline", .timeline)
        }
        (settings.state.look, settings.opened) = (ours, ours)
        settings.isSolid = true
        whole(.look, 1040, "liquid-look-solid")
        settings.isSolid = false
        settings.state.look = Look(palette: "meniscus", style: .classic)
        whole(.look, 1040, "liquid-look-other")
        settings.state.look = ours
        whole(.clock, height, "liquid-clock")
        clock = many
        whole(.clock, height, "liquid-clock-many")
        whole(.clock, 1700, "liquid-clock-whole")
        for (name, access) in [("ask", CalendarReader.Access.unasked), ("refused", .refused)] {
            clock = ClockModel(access: access, sample: [])
            whole(.clock, height, "liquid-clock-\(name)")
        }
        clock = few.0
        whole(.icons, height, "liquid-icons")
        (settings.state.items, settings.state.captureAllowed) = (icons, true)
        whole(.icons, height, "liquid-icons-many")
        whole(.icons, 2100, "liquid-icons-whole")
        settings.state.items = []
        whole(.icons, height, "liquid-icons-none")
        (settings.state.items, settings.state.captureAllowed) = (few.1.items, few.1.captureAllowed)
        whole(.widgets, height, "liquid-widgets")
        (settings.state.timeline, settings.state.displays, settings.state.timelineDisplay) = (.right, [DisplayChoice(id: "1", name: "Built-in Display"), DisplayChoice(id: "2", name: "Display 2")], "2")
        (settings.state.music, settings.state.visualizer, settings.state.hindrance) = (.pill, .curtain, .silence)
        whole(.widgets, 420, "liquid-widgets-whole")
        for entry in large { whole(.widgets, 420, "liquid-widgets-whole-\(entry.id)", entry) }
        (settings.state.music, settings.state.visualizer, settings.state.hindrance, settings.state.workspaces, settings.state.timeline) = (.card, .aurora, nil, .off, .off)
        whole(.widgets, 420, "liquid-widgets-other")
        for entry in large { whole(.widgets, 420, "liquid-widgets-other-\(entry.id)", entry) }
        // All three at the dock, with the dock still off.
        (settings.state.music, settings.state.workspaces, settings.state.timeline, settings.state.dockOn) = (.dock, .dock, .dock, false)
        whole(.widgets, 420, "liquid-widgets-dock")
        for entry in large { whole(.widgets, 420, "liquid-widgets-dock-\(entry.id)", entry) }
        whole(.dock, height, "liquid-dock")
        settings.state.dock = dockOn
        whole(.dock, 1260, "liquid-dock-on")
        settings.state.dock = SettingsDock()
        // Names longer than there is room for, and the light that isn't above.
        let long = "One with a name that is a good deal longer than the place it has here, and goes on"
        settings.state.visualizer = .tide
        (settings.state.timeline, settings.state.displays, settings.state.timelineDisplay) = (.left, [DisplayChoice(id: "1", name: long), DisplayChoice(id: "2", name: "Display 2")], "1")
        whole(.widgets, 420, "liquid-widgets-long", .timeline)
        (settings.state.items[1].name, settings.state.items[2].detail, settings.state.items[6].name, settings.state.items[6].detail) = (long, long, long, long)
        whole(.icons, height, "liquid-icons-long")
        clock = ClockModel(access: .allowed, sample: [], calendars: [CalendarChoice(id: "1", name: long, account: long, color: RGBA(0x30D158)), CalendarChoice(id: "2", name: "Home", account: long, color: RGBA(0xBF5AF2))], off: ["2"])
        whole(.clock, height, "liquid-clock-long")
        clock = few.0
        settings.state = few.1
        (settings.state.look, settings.page, settings.state.login) = (ours, .general, .on)
        let notes = Release(version: Version("0.3.0")!, notes: "**New**\n" + (1 ... 14).map { "- Something new that is said in a line or so, number \($0)." }.joined(separator: "\n")
            + "\n\n**Fixed**\n" + (1 ... 14).map { "- Something that went wrong, number \($0), with [a link](https://example.com)." }.joined(separator: "\n"), zip: URL(filePath: "/"), size: 1, digest: "")
        for (name, state) in states + [("unknown", .unknown), ("checking", .checking), ("latest", .latest(now)), ("long", .offered(notes))] {
            settings.state.login = name == "offered" ? .refused : .on
            let tall = name == "long" ? 1300 : height
            draw(SettingsView(model: settings, clock: clock, updates: Updates(sample: state, version: name == "unknown" ? nil : Version("0.2.0")), height: tall),
                 CGSize(width: 600, height: tall), folder, "update-liquid-\(name)")
        }
        settings.state = few.1
        // The window itself, with its title bar.
        for (name, look) in [("liquid", ours), ("liquid-pale", Look(palette: "custom", style: .liquid, base: RGBA(0xF1ECE2), accent: RGBA(0xFF5CAA))), ("classic", Look(palette: "custom")), ("sticker", Look(palette: "catppuccin", style: .sticker))] where isWanted("settings-window-\(name)") {
            let opened = SettingsWindow(clock: clock)
            (opened.model.state, opened.model.page) = (settings.state, name == "liquid" ? .clock : .look)
            opened.model.state.look = look
            let window = opened.make()
            for _ in 0 ..< 6 { RunLoop.current.run(until: Date().addingTimeInterval(0.03)); window.layoutIfNeeded() }
            if let frame = window.contentView?.superview, let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) {
                frame.cacheDisplay(in: frame.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("settings-window-\(name).png"))
                print("window \(name): \(window.frame.size), page \(window.contentView?.frame ?? .zero)")
            }
        }
        // Both windows say the same to VoiceOver, whatever is chosen in them.
        func spoken(_ page: SettingsPage, _ name: String, _ updates: UpdateState? = nil) {
            settings.page = page
            same("settings \(name)", [BarStyle.classic, .liquid].map { style in
                settings.opened.style = style
                return Spoken.lines(SettingsView(model: settings, clock: clock, updates: Updates(sample: updates ?? .latest(now), version: Version("0.2.0")), height: 3000), CGSize(width: settings.theme.kit.settings.window.width, height: 3000))
            })
        }
        if let hindrance = Spoken.hindrance {
            print("what Settings and the player say to VoiceOver isn't compared \(hindrance)")
        } else {
            settings.state.look = Look(palette: "custom", style: .liquid)
            for page in SettingsPage.allCases { spoken(page, page.rawValue) }
            // And what a page has only at times.
            let usual = settings.state
            (settings.state.items, settings.state.captureAllowed, settings.state.login) = (icons, true, .refused)
            spoken(.icons, "Icons, many")
            settings.state.items = []
            spoken(.icons, "Icons, none")
            clock = many
            spoken(.clock, "Clock, many")
            clock = ClockModel(access: .unasked, sample: [])
            spoken(.clock, "Clock, not asked")
            clock = few.0
            (settings.state.timeline, settings.state.displays, settings.state.timelineDisplay) = (.right, [DisplayChoice(id: "1", name: "Built-in Display"), DisplayChoice(id: "2", name: "Display 2")], "2")
            (settings.state.music, settings.state.visualizer, settings.state.hindrance) = (.pill, .curtain, .silence)
            spoken(.widgets, "Widgets, other")
            for entry in large {
                settings.widget = entry
                spoken(.widgets, "Widgets, \(entry.title)")
            }
            settings.widget = nil
            settings.state.dock = dockOn
            spoken(.dock, "Dock, on")
            settings.state.dock = SettingsDock()
            for (name, state) in states + [("checking", .checking)] { spoken(.general, "General, \(name)", state) }
            settings.state = usual
            let themes = [BarStyle.classic, .liquid].map { Theme(.named("ocean"), style: $0) }
            for index in soundStates.indices { same("the sound, \(index + 1)", themes.map { Spoken.lines(sound($0, index), CGSize(width: 420, height: 600)) }) }
            for index in offers.indices { same("signing in, \(index + 1)", themes.map { Spoken.lines(signIn($0, index), CGSize(width: 420, height: 600)) }) }
        }
        print("saved to \(folder.path); calendars: \(CalendarReader().access)")
    }

    /// What VoiceOver finds in macOS's own look and in Liquid, which has to be the same.
    private static func same(_ what: String, _ both: [[String]]) {
        // Then one of them wasn't read, and everything would seem to differ.
        guard both.allSatisfy({ $0.count >= 5 }) else { return print("\(what): VoiceOver found only \(both[0].count) things, and \(both[1].count) in Liquid") }
        for change in both[1].difference(from: both[0]) {
            switch change {
            case let .insert(_, line, _): print("\(what) says in Liquid only: \(line)")
            case let .remove(_, line, _): print("\(what) doesn't say in Liquid: \(line)")
            }
        }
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
        let shown = cover ?? Plan.appleCover(bar, theme: theme)!, x = shown.rect.minX, run = runs[0]
        let (shapes, sides) = sided(Plan.backdrop(bar, theme: theme, pill: nil, cover: cover?.rect, runs: runs), theme, bar, cover, runs)
        let back = BackdropModel(), front = CoverModel(), hidden = HiddenCoverModel()
        back.apply(BackdropState(theme: theme, shapes: shapes))
        front.apply(CoverState(theme: theme, apple: shown.apple.offsetBy(dx: -x, dy: 0), titles: shown.titles.map { BarTitle(name: $0.name, span: ($0.span.lowerBound - x) ... ($0.span.upperBound - x)) },
                               button: shown.button?.offsetBy(dx: -x, dy: 0), island: shown.island?.offsetBy(dx: -x, dy: 0), sides: sides, ruler: BarPlace(shown.rect, on: display.barRect, theme), menus: menus))
        hidden.apply(HiddenCoverState(theme: theme, menus: menus, handle: run.handle.offsetBy(dx: -run.rect.minX, dy: 0), ruler: BarPlace(run.rect, on: display.barRect, theme),
                                      pieces: shapes.filter { $0.role == BarShape.Role.items && $0.rect.intersects(run.rect) }.map { $0.offsetBy(dx: -run.rect.minX, dy: 0) }))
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

    /// The shapes with what is beside them, in a look that draws them by that, and the same for the menus' piece.
    private static func sided(_ shapes: [BarShape], _ theme: Theme, _ bar: BarSnapshot, _ cover: MenusCover?, _ runs: [HiddenRun]) -> (shapes: [BarShape], menus: Sides?) {
        guard theme.kit == .liquid else { return (shapes, nil) }
        let pieces = BarPieces(bar, shapes: shapes, cover: cover, pill: nil, runs: runs, widgets: [:])
        let all = shapes.map { shape in
            var shape = shape
            shape.sides = pieces.sides[shape.role == .menus ? .menus : .icons(shape.id)]
            return shape
        }
        return (all, pieces.sides[.menus])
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
        let shapes = sided(Plan.backdrop(bar, theme: theme, pill: nil, runs: runs), theme, bar, nil, runs).shapes, back = BackdropModel()
        back.apply(BackdropState(theme: theme, shapes: shapes))
        let entries = items.prefix(9).enumerated().map { index, item in
            // Apps have an icon and macOS's own items a symbol.
            [4, 6, 7].contains(index) ? RevealEntry(id: item.id, name: "", width: 34, symbol: symbols[index])
                : RevealEntry(id: item.id, name: "", icon: NSWorkspace.shared.icon(for: [.application, .folder, .png, .mp3, .zip][index % 5]), width: 34)
        }
        let size = RevealView.size(entries, theme, barHeight: 30)
        return ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Color(RGBA(0x4E7AC4)), Color(RGBA(0x24407A))], startPoint: .top, endPoint: .bottom)
            BackdropView(model: back).frame(height: 30)
            ForEach(items.indices.filter { $0 > 8 || $0 == out }, id: \.self) { index in Image(systemName: symbols[index]).foregroundStyle(.white).at(items[index].frame) }
            ForEach(Array(runs.enumerated()), id: \.offset) { _, run in
                let model = HiddenCoverModel()
                let _ = model.apply(HiddenCoverState(theme: theme, open: out == nil, handle: run.handle.offsetBy(dx: -run.rect.minX, dy: 0),
                                                     pieces: shapes.filter { $0.role == BarShape.Role.items && $0.rect.intersects(run.rect) }.map { $0.offsetBy(dx: -run.rect.minX, dy: 0) }))
                HiddenCoverView(model: model).at(run.rect)
            }
            if out == nil {
                RevealView(theme: theme, entries: entries, barHeight: 30, press: { _ in })
                    .at(CGRect(x: min(runs[0].handle.midX - size.width / 2, 434 - size.width).rounded(), y: 36, width: size.width, height: size.height))
            }
        }
        .frame(width: 440, height: 86).clipped()
    }

    /// Solid, and as see-through as the app starts. macOS's glass isn't drawn off screen, only the colours over it.
    private static func inBoth(_ palette: String, _ style: BarStyle, _ draw: (Theme, String) -> Void) {
        draw(Theme(.named(palette), style: style), "")
        draw(Theme(.named(palette), style: style, opacity: UserDefaults.usualOpacity), "-clear")
    }

    /// Pieces as they lie on the bar, over a wallpaper.
    private static func onWall<Content: View>(_ content: Content, _ theme: Theme) -> some View {
        content.padding(8).frame(maxWidth: .infinity, maxHeight: .infinity).background {
            LinearGradient(colors: [Color(RGBA(0x4E7AC4)), Color(RGBA(0x24407A))], startPoint: .top, endPoint: .bottom)
            if let fill = theme.barFill { Color(fill) }
        }
    }

    /// Three desktops with made-up apps, the second one showing.
    static func samples() -> [DesktopTile] {
        let colours: [UInt32] = [0x3E7BFA, 0xE0662F, 0x8A56D6, 0xC2457A, 0x2FA36B]
        AppIcons.pretend(Dictionary(uniqueKeysWithValues: colours.enumerated().map { index, colour in
            (Int32(-1 - index), NSImage(size: NSSize(width: DesktopStrip.icon, height: DesktopStrip.icon), flipped: false) { rect in
                NSColor(Color(RGBA(colour))).setFill()
                NSBezierPath(roundedRect: rect.insetBy(dx: 1.5, dy: 1.5), xRadius: 4, yRadius: 4).fill()
                return true
            })
        }))
        return [[-1, -2, -3], [-4, -5], []].enumerated().map { index, apps in
            DesktopTile(desktop: Desktop(id: index, display: "Main", number: index + 1), apps: apps.map { Int32($0) }, showing: index == 1)
        }
    }

    /// The desktops with all their icons and with none, and the lights.
    private static func widgets(_ theme: Theme, _ folder: URL, _ name: String) {
        let tiles = samples(), seat = alone(theme), room = EdgeInsets(top: -seat.top, leading: -seat.left, bottom: -seat.bottom, trailing: -seat.right)
        let strips = VStack(alignment: .leading, spacing: 6) {
            ForEach([DesktopStrip.limits.first!, 0], id: \.self) { limit in
                let model = WorkspacesModel(), width = DesktopStrip.width(tiles, limit: limit)
                let _ = model.apply(tiles, theme: theme, width: width, seat: seat)
                WorkspacesView(model: model).padding(room).frame(width: width, height: 27)
            }
        }
        draw(onWall(strips, theme), CGSize(width: 190, height: 76), folder, "bar-desktops-\(name)")
        let lights = HStack(spacing: 6) {
            ForEach([(true, false), (false, true), (true, true)].map { LightsState(theme: theme, microphone: $0.0, camera: $0.1, seat: seat) }, id: \.self) { state in
                let model = LightsModel()
                let _ = model.apply(state)
                LightsView(model: model).padding(room).frame(width: LightsView.width(state), height: 27)
            }
        }
        draw(onWall(lights, theme), CGSize(width: 120, height: 43), folder, "bar-lights-\(name)")
    }

    /// The player: its card, the strip while browsing, the sound panel and the song on the bar.
    private static func player(_ theme: Theme, _ folder: URL, _ name: String) {
        func model(playing: Bool = false, browsing: Bool = false, trouble: MusicTrouble? = nil) -> MusicModel {
            let model = MusicModel()
            model.playback = Playback(song: Song(title: "Slow tide", artist: "Paper Harbour", length: 220), playing: playing, position: 83, at: now)
            (model.theme, model.awake, model.browsing, model.trouble, model.volume) = (theme, true, browsing, trouble, 0.6)
            model.equalizer = Equalizer(on: true, gains: [5, 4, 2, 0, -1, -2, 0, 1.5, 3, 4])
            return model
        }
        if !theme.isClear {
            draw(MusicView(model: model()), theme.player.card, folder, "player-card-\(name)")
            draw(MusicView(model: model(playing: true, browsing: true)), CGSize(width: MusicSize.open.width, height: MusicSize.strip), folder, "player-strip-\(name)")
            draw(SoundView(model: model()), CGSize(width: theme.player.sound.width, height: theme.player.sound.height - MusicSize.strip), folder, "player-sound-\(name)")
            panels(theme, folder, name)
        }
        let seat = alone(theme), room = EdgeInsets(top: -seat.top, leading: -seat.left, bottom: -seat.bottom, trailing: -seat.right), place = SeatModel()
        place.apply(seat)
        let songs = [model(), model(playing: true), model(browsing: true), model(trouble: .offline)], pills = VStack(alignment: .leading, spacing: 6) {
            ForEach(songs.indices, id: \.self) { index in
                HStack(spacing: 6) {
                    ForEach(MusicPillView.widths(songs[index].line, theme), id: \.self) { width in MusicPillView(model: songs[index], place: place) {}.padding(room).frame(width: width, height: 27) }
                }
            }
        }
        draw(onWall(pills, theme), CGSize(width: 270, height: 142), folder, "bar-song-\(name)")
    }

    /// The sound as it is shaped, off, and muted; and with each thing that may have to be said under it.
    private static let soundStates: [(Equalizer, Double, SoundShaper.State, Bool)] = [
        (Equalizer(on: true, gains: Equalizer.presets[4].gains), 0.62, .shaping, true),
        (Equalizer(on: false, gains: Equalizer.presets[1].gains), 1, .off, true),
        (Equalizer(on: true, gains: [12, -12, 12, -12, 0, 0.5, -0.5, 1.5, 12, 12]), 0, .shaping, true),
        (Equalizer(on: true, gains: Equalizer.presets[2].gains), 0.3, .unheard, true),
        (Equalizer(on: true, gains: Equalizer.presets[3].gains), 0.05, .failed, true),
        (Equalizer(on: true, gains: Array(repeating: -12, count: 10)), 0.97, .off, false),
    ]

    private static func sound(_ theme: Theme, _ index: Int) -> SoundView {
        let model = MusicModel(), (equalizer, volume, shaping, isPossible) = soundStates[index]
        (model.theme, model.equalizer, model.volume, model.shaping) = (theme, equalizer, volume, shaping)
        return SoundView(model: model, isPossible: isPossible)
    }

    /// Signing in with a made-up browser: from two profiles, from none, while it is copied, and when that went wrong.
    private static let offers: [SignInOffer] = {
        let profiles = [SignInBrowser.Profile(id: "1", name: "Home"), .init(id: "2", name: "A profile with a name that is longer than the line")]
        return [SignInOffer(browser: "Harbour", profiles: profiles), SignInOffer(browser: "Harbour", profiles: []),
                SignInOffer(browser: "Harbour", profiles: profiles, copying: true),
                SignInOffer(browser: "Harbour", profiles: Array(profiles.prefix(1)), trouble: "The sign-in ran out. Choose it again to renew it.")]
    }()

    private static func signIn(_ theme: Theme, _ index: Int) -> SignInView {
        let model = MusicModel()
        (model.theme, model.signIn) = (theme, offers[index])
        return SignInView(model: model)
    }

    /// What opens over the player's site, in all its states.
    private static func panels(_ theme: Theme, _ folder: URL, _ name: String) {
        let size = CGSize(width: theme.player.sound.width, height: theme.player.sound.height - MusicSize.strip)
        // As high as the window has them, which shows less of them where there is no site: what doesn't fit is lost at its foot.
        grid(soundStates.count, columns: 3, size, folder, "player-sounds-\(name)") { sound(theme, $0).frame(height: MusicSize.open.height) }
        grid(offers.count, columns: 2, CGSize(width: MusicSize.open.width, height: 420), folder, "player-signin-\(name)") { signIn(theme, $0).frame(height: MusicSize.open.height) }
        // In Classic the longest remark ends right at the foot, as it always has.
        guard theme.kit == .liquid else { return }
        for index in soundStates.indices {
            let least = NSHostingController(rootView: sound(theme, index)).sizeThatFits(in: CGSize(width: size.width, height: 0)).height
            if least > size.height { print("the sound, \(index + 1), in \(name) needs \(least) of height and gets \(size.height)") }
        }
    }

    /// Several of one size in one picture, with the wallpaper between them.
    private static func grid<Cell: View>(_ count: Int, columns: Int, _ size: CGSize, _ folder: URL, _ name: String, @ViewBuilder cell: @escaping (Int) -> Cell) {
        let gap: CGFloat = 10, rows = (count + columns - 1) / columns
        let all = VStack(alignment: .leading, spacing: gap) {
            ForEach(0 ..< rows, id: \.self) { row in
                HStack(spacing: gap) {
                    ForEach(row * columns ..< min((row + 1) * columns, count), id: \.self) { cell($0).frame(width: size.width, height: size.height, alignment: .top).clipped() }
                }
            }
        }
        draw(all.padding(gap).background(Color(RGBA(0x3A5FA0))), CGSize(width: (size.width + gap) * CGFloat(columns) + gap, height: (size.height + gap) * CGFloat(rows) + gap), folder, name)
    }

    /// A made-up cover.
    static let cover: CGImage? = {
        let size = 184
        guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        for (index, colour) in ([0xFBE3B5, 0xF7C873, 0xF2937B, 0xD9608A, 0x8E4B9E, 0x2E2C66] as [UInt32]).enumerated() {
            context.setFillColor(NSColor(RGBA(colour)).cgColor)
            context.fill(CGRect(x: 0, y: 0, width: size, height: size - index * 30))
        }
        return context.makeImage()
    }()

    /// Made-up loudness, so many tens at the bass and so many more with each band.
    static func sound(_ bass: Double, _ slope: Double) -> [Double] {
        (0 ..< Spectrum.count).map { band in
            let at = Double(band), uneven = 0.35 * (1 + sin(at * 1.7))
            return pow(10, bass + slope * at - uneven)
        }
    }

    private static func light(_ look: VisualizerLook, _ powers: [Double]?, _ wall: [RGBA], _ folder: URL, _ name: String) {
        var moment = VisualizerMoment(look: look, time: 41, glow: Theme.named("synthwave").glow)
        for _ in 0 ..< 60 { moment.spectrum.take(powers, after: 1 / 30) }
        let size = CGSize(width: 1470, height: 956), height = (size.height * look.reach).rounded()
        guard let picture = VisualizerPainter.shared?.picture(moment, CGSize(width: size.width, height: height)) else { return }
        draw(ZStack(alignment: look == .tide ? .bottom : .top) {
            LinearGradient(colors: wall.map { Color($0) }, startPoint: .top, endPoint: .bottom)
            Image(decorative: picture, scale: 1).padding(.top, look == .curtain ? 33 : 0)
        }, size, folder, name)
    }

    /// The dock (docs/DOCK.md) at the foot of a built-in display: twelve tiles in every style, at three sizes, shrunk and
    /// scrolling, and a tile in each state. The icons and names are made up.
    private static func dock(_ folder: URL) {
        let display = DisplayInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 1470, height: 956), barHeight: 33)
        let colours: [UInt32] = [0x3E7BFA, 0xE0662F, 0x8A56D6, 0x2FB67C, 0xF2B43A, 0xE5484D, 0x22B8CF, 0xF06595, 0x7C8CF8, 0x9CCC65, 0xFF8A3D, 0x5C7CFA, 0x12B886, 0xCC5DE8]
        let names = ["Lantern", "Quill", "Harbour", "Tally", "Fern", "Atlas", "Pebble", "Juniper", "Mosaic", "Orbit", "Kettle", "Prism", "Willow", "Cinder"]
        let trash = (empty: NSImage(named: NSImage.trashEmptyName), full: NSImage(named: NSImage.trashFullName))
        /// As macOS's own are drawn: a rounded square with some room around it, lighter on its top half.
        func icon(_ index: Int) -> NSImage {
            NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
                let shape = NSBezierPath(roundedRect: rect.insetBy(dx: 6.5, dy: 6.5), xRadius: 11.5, yRadius: 11.5)
                NSColor(Color(RGBA(colours[index % colours.count]))).setFill()
                shape.fill()
                shape.addClip()
                NSColor.white.withAlphaComponent(0.14).setFill()
                NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2).fill()
                return true
            }
        }
        /// `sample.gone` is an app that isn't there any more, and `sample.long` has a long name.
        func shown(_ tiles: [DockTile], full: Bool = false) -> [DockShown] {
            tiles.enumerated().map { index, tile in
                switch tile.what {
                case .trash: DockShown(tile: tile, icon: full ? trash.full : trash.empty, name: "Trash")
                case .item: DockShown(tile: tile, icon: NSWorkspace.shared.icon(for: .folder), name: "Folder")
                case let .app(app):
                    DockShown(tile: tile, icon: app == "sample.gone" ? nil : icon(index), name: app == "sample.long" ? "Lantern and Quill, the Long Edition" : names[index % names.count])
                }
            }
        }
        /// `count` tiles: pinned apps and the Trash. `running` and `front` count the apps from 0.
        func apps(_ count: Int, running: [Int] = [], front: Int? = nil) -> [DockShown] {
            shown(Dock.tiles(items: (0 ..< count - 1).map { .app("sample.\($0)") }, running: running.map { RunningApp("sample.\($0)", front: $0 == front) }))
        }
        /// The foot of the display, with the dock where it lies and room above it for a lifted tile's name.
        /// With `held`, tile `held.tile` (from 0) is held with its middle at `held.at`, in icons from the capsule's top left.
        func strip(_ theme: Theme, _ shown: [DockShown], size: CGFloat = Dock.startSize, lifted: String? = nil, held: (tile: Int, at: CGPoint)? = nil) -> (view: AnyView, height: CGFloat) {
            let layout = Dock.layout(tiles: shown.count, size: size, on: display), below = display.frame.maxY - layout.capsule.minY
            let drag = held.map { held in
                let at = CGPoint(x: held.at.x * layout.icon, y: held.at.y * layout.icon)
                return DockDrag(id: shown[held.tile].id, at: at, slot: Dock.slot(at: at, in: layout))
            }
            let above = max(theme.dock(icon: layout.icon, height: layout.capsule.height).above, drag.map { layout.icon / 2 - $0.at.y } ?? 0)
            let height = (below + above + 12).rounded(.up)
            let view = ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Color(RGBA(0x4E7AC4)), Color(RGBA(0x24407A))], startPoint: .top, endPoint: .bottom)
                DockView(theme: theme, layout: layout, shown: shown, lifted: lifted, drag: drag).offset(x: layout.capsule.minX - display.frame.minX, y: height - below)
            }
            return (AnyView(view.frame(width: display.frame.width, height: height)), height)
        }
        func save(_ strips: [(view: AnyView, height: CGFloat)], _ name: String) {
            draw(VStack(spacing: 0) { ForEach(strips.indices, id: \.self) { strips[$0].view } }, CGSize(width: display.frame.width, height: strips.map(\.height).reduce(0, +)), folder, name)
        }
        // Tiles 1, 3, 6 and 9 running, 3 in front, and 5 under the pointer.
        let twelve = apps(12, running: [1, 3, 6, 9], front: 3), lifted = twelve[5].id
        for style in BarStyle.allCases {
            for palette in ["meniscus", "classic", "synthwave"] {
                save([strip(Theme(.named(palette), style: style), twelve, lifted: lifted)], "dock-\(style)-\(palette)")
            }
            inBoth("ocean", style) { theme, clear in save([strip(theme, twelve, lifted: lifted)], "dock-\(style)-ocean\(clear)") }
        }
        for theme in [Theme(.named("meniscus"), style: .liquid), Theme.classic] {
            let kit = "\(theme.kit)"
            save([36.0, 48, 64].map { strip(theme, twelve, size: $0, lifted: lifted) }, "dock-sizes-\(kit)")
            for count in [40, 60] { save([strip(theme, apps(count, running: [2, 30], front: 30))], "dock-\(count)-\(kit)") }
            // Tile 2 held half an icon above the capsule, between tiles 7 and 8, the room made there; then off the dock.
            let between = Dock.layout(tiles: twelve.count, size: Dock.startSize, on: display).tiles[6].maxX / Dock.startSize
            save([strip(theme, twelve, held: (1, CGPoint(x: between, y: -0.5)))], "dock-drag-\(kit)")
            save([strip(theme, twelve, held: (1, CGPoint(x: between, y: -1.5)))], "dock-off-\(kit)")
            let states = Dock.tiles(
                items: ["sample.0", "sample.1", "sample.2", "sample.3", "sample.gone", "sample.long"].map { .app($0) } + [DockItem(kind: .folder, place: Data([1]))],
                running: [RunningApp("sample.1"), RunningApp("sample.2", front: true), RunningApp("sample.3", opening: true)]
            )
            save([strip(theme, shown(states), lifted: "app:sample.long"), strip(theme, shown(Dock.tiles(items: [.app("sample.0")], running: []), full: true))], "dock-states-\(kit)")
        }

        // Widgets at the dock (docs/DOCK.md, "Widgets at the dock"): the desktops left and the song right, with today beneath; then
        // with more apps, the song small, then the desktops too, then the icons smaller.
        func row(_ theme: Theme, _ shown: [DockShown], _ shelf: Shelf) -> (view: AnyView, height: CGFloat) {
            let row = Dock.row(tiles: shown.count, size: Dock.startSize, on: display, shelf: shelf), layout = row.dock
            let height = (display.frame.maxY - layout.capsule.minY + theme.dock(icon: layout.icon, height: layout.capsule.height).above + 12).rounded(.up)
            let top = display.frame.maxY - height, look = ShelfLook(), desktops = WorkspacesModel(), music = MusicModel()
            (look.theme, look.icon) = (theme, layout.icon)
            look.smallMusic = row.pieces.contains { $0.widget == .music && $0.small }
            look.smallDesktops = row.pieces.contains { $0.widget.kind == .desktops(0) && $0.small }
            desktops.apply(samples(), theme: theme, width: .infinity)
            music.theme = theme
            music.playback = Playback(song: Song(title: "Slow tide", artist: "Paper Harbour", length: 220), playing: false, position: 83, at: now)
            let clock = ClockModel(access: .allowed, sample: AgendaEvent.samples(now)), day = DayTimelineModel()
            day.theme = theme
            let view = ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Color(RGBA(0x4E7AC4)), Color(RGBA(0x24407A))], startPoint: .top, endPoint: .bottom)
                DockView(theme: theme, layout: layout, shown: shown).offset(x: layout.capsule.minX, y: layout.capsule.minY - top)
                ForEach(row.pieces, id: \.frame.minX) { piece in
                    Group {
                        if piece.widget == .music { ShelfMusicView(model: music, look: look) {} } else { ShelfDesktopsView(model: desktops, look: look) }
                    }
                    .frame(width: piece.frame.width, height: piece.frame.height).offset(x: piece.frame.minX, y: piece.frame.minY - top)
                }
                if let tube = row.tube {
                    ShelfTubeView(model: day, clock: clock, look: look).frame(width: tube.width, height: tube.height).offset(x: tube.minX, y: tube.minY - top)
                }
            }
            .environment(\.moment, now)
            return (AnyView(view.frame(width: display.frame.width, height: height)), height)
        }
        let both = Shelf(left: [.desktops(3)], right: [.music], tube: true)
        for theme in [Theme(.named("meniscus"), style: .liquid), Theme(.named("dracula"), style: .liquid), Theme.classic] {
            let name = theme.kit == .liquid ? "liquid-\(theme == Theme(.named("meniscus"), style: .liquid) ? "meniscus" : "dracula")" : "classic"
            save([16, 18, 22, 28].map { row(theme, apps($0, running: [1, 3], front: 3), both) }, "dock-widgets-\(name)")
            save([row(theme, apps(12), Shelf(left: [.desktops(3), .music], right: [], tube: false)), row(theme, apps(12), Shelf(left: [], right: [], tube: true))],
                 "dock-widgets-sides-\(name)")
        }

        // Badges; an app folder plain, with a colour and with a badge; a Finder folder plain and with a colour; a file. Then an app
        // held over another, and where files would be pinned.
        func furnished() -> [DockShown] {
            var all = apps(6, running: [1, 3], front: 3)
            for (index, badge) in [(0, "3"), (1, "28"), (2, "999+"), (4, "•")] { all[index].badge = badge }
            let trash = all.removeLast()
            func item(_ number: UInt8, _ kind: DockItem.Kind, _ name: String, _ face: DockShown.Face, _ icon: NSImage? = nil, badge: String? = nil) -> DockShown {
                let what = DockItem(kind: kind, place: Data([number]), name: name)
                return DockShown(tile: Dock.tiles(items: [what], running: [])[0], icon: icon, name: name, badge: badge, face: face)
            }
            let icons = (6 ..< 10).map(icon)
            return all + [item(1, .appFolder, "Work", .group(icons, nil)), item(2, .appFolder, "Play", .group(Array(icons.prefix(3)), RGBA(0x3E7BFA)), badge: "7"),
                          item(3, .folder, "Papers", .icon, NSWorkspace.shared.icon(for: .folder)), item(4, .folder, "Pictures", .folder(RGBA(0xF2762E))),
                          item(5, .file, "Plan", .icon, NSWorkspace.shared.icon(for: .plainText)), item(6, .folder, "Away", .icon), trash]
        }
        // An app's windows, with pictures, one of them not there yet; by name only; and more than fit in a row.
        func window(_ id: Int, _ title: String, _ size: CGSize) -> PreviewWindow { PreviewWindow(window: AppWindow(id: id, title: title, frame: CGRect(origin: .zero, size: size), onScreen: true), process: 0) }
        func screen(_ colour: UInt32, _ size: CGSize) -> CGImage? {
            let view = ZStack(alignment: .topLeading) {
                Color(RGBA(0xF4F4F6))
                Rectangle().fill(Color(RGBA(colour))).frame(height: size.height * 0.12)
                VStack(alignment: .leading, spacing: size.height * 0.05) { ForEach(0 ..< 6, id: \.self) { row in Capsule().fill(Color(RGBA(0xC9CBD3))).frame(width: size.width * [0.8, 0.6, 0.72, 0.4, 0.66, 0.5][row], height: size.height * 0.035) } }
                    .padding(.top, size.height * 0.22).padding(.leading, size.width * 0.07)
            }
            return ImageRenderer(content: view.frame(width: size.width, height: size.height)).cgImage
        }
        let sizes = [CGSize(width: 1200, height: 750), CGSize(width: 700, height: 900), CGSize(width: 1440, height: 520), CGSize(width: 900, height: 700)]
        let windows = ["Harbour plan, second draft with everyone’s notes", "Tide tables", "Letters", "Untitled"].enumerated().map { window($0, $1, sizes[$0]) }
        func previews(_ theme: Theme, _ windows: [PreviewWindow], pictured: Bool = true) -> (AnyView, CGSize) {
            let columns = PreviewView.columns(windows.count, pictured: pictured, in: 1446), model = PreviewModel(theme: theme, name: "Harbour", icon: icon(2), windows: windows, pictured: pictured, columns: columns)
            for one in windows.dropLast() { model.pictures[one.id] = screen(colours[one.id % colours.count], CGSize(width: one.window.frame.width / 5, height: one.window.frame.height / 5)) }
            model.over = 1
            let view = PreviewView(model: model)
            return (AnyView(view), DropPanel.size(view, width: PreviewView.width(columns)))
        }
        let day = { (days: Double) in now.addingTimeInterval(-days * 86400) }
        let files = [DockEntry(id: "/1", name: "Drafts", kind: .folder, date: day(1)), DockEntry(id: "/2", name: "Harbour plan, second draft with notes.txt", kind: .document, size: 8000, date: day(3)), DockEntry(id: "/3", name: "Lighthouse.png", kind: .image, size: 900_000, date: day(2)),
                     DockEntry(id: "/4", name: "Tide.m4a", kind: .sound, size: 4_000_000, date: day(9)), DockEntry(id: "/5", name: "Crossing.mov", kind: .video, size: 90_000_000, date: day(5)), DockEntry(id: "/6", name: "Letters", kind: .folder, date: day(8)),
                     DockEntry(id: "/7", name: "Archive.zip", kind: .other, size: 70_000, date: day(30))] + (8 ..< 24).map { DockEntry(id: "/\($0)", name: "Note \($0).txt", kind: .document, size: $0, date: day(Double($0))) }
        func opened(_ theme: Theme, _ entries: [DockEntry], group: Bool = false, _ change: (FolderModel) -> Void = { _ in }) -> (AnyView, CGSize) {
            let model = FolderModel(theme: theme, isGroup: group, name: group ? "Work" : "Papers", url: group ? nil : URL(fileURLWithPath: "/"))
            (model.entries, model.state, model.sort) = (entries, .read, .name)
            model.rows = min(max((entries.count + FolderView.columns - 1) / FolderView.columns, 2), 4)
            model.icon = { entry in
                group ? icon(Int(entry.id.filter(\.isNumber)) ?? 0) : NSWorkspace.shared.icon(for: [.folder: .folder, .document: .plainText, .image: .png, .sound: .mpeg4Audio, .video: .quickTimeMovie][entry.kind] ?? .zip)
            }
            model.over = entries.dropFirst(2).first?.id
            change(model)
            let view = FolderView(model: model)
            return (AnyView(view), DropPanel.size(view, width: FolderView.width(theme)))
        }
        let held = (0 ..< 7).map { DockEntry(id: "sample.\($0)", name: names[$0], kind: .app, date: day(Double($0))) }
        let notices: [DockNotice] = [.volume(0.62, muted: false), .volume(0.62, muted: true), .volume(1, muted: false), .connected("Harbour Headphones"), .output("Speakers"), .capsLock(true), .capsLock(false), .input("Greek"), .battery(20), .trouble("One item couldn’t be moved"), .sample]
        func pieces(_ theme: Theme, _ name: String) {
            func on(_ one: (AnyView, CGSize), _ what: String) {
                draw(onWall(one.0.frame(width: one.1.width, height: one.1.height), theme), CGSize(width: one.1.width + 16, height: one.1.height + 16), folder, "dock-\(what)-\(name)")
            }
            save([strip(theme, furnished(), lifted: nil)], "dock-furnished-\(name)")
            on(previews(theme, Array(windows.prefix(3))), "preview")
            on(Self.dockPair(opened(theme, files), opened(theme, held, group: true)), "folders")
            let all = VStack(spacing: 8) { ForEach(notices, id: \.self) { NoticeView(notice: $0, theme: theme).fixedSize() } }
            on((AnyView(all), CGSize(width: 420, height: 498)), "notices")
        }
        for style in BarStyle.allCases {
            for palette in ["meniscus", "classic", "synthwave"] { pieces(Theme(.named(palette), style: style), "\(style)-\(palette)") }
            inBoth("ocean", style) { theme, clear in pieces(theme, "\(style)-ocean\(clear)") }
        }
        for theme in [Theme(.named("meniscus"), style: .liquid), Theme.classic] {
            let kit = "\(theme.kit)", all = furnished(), layout = Dock.layout(tiles: all.count, size: Dock.startSize, on: display)
            func on(_ one: (AnyView, CGSize), _ what: String) { draw(onWall(one.0.frame(width: one.1.width, height: one.1.height), theme), CGSize(width: one.1.width + 16, height: one.1.height + 16), folder, "dock-\(what)-\(kit)") }
            on(previews(theme, Array(windows.prefix(2)), pictured: false), "preview-names")
            on(previews(theme, (0 ..< 9).map { window($0, "Window \($0 + 1)", sizes[$0 % 4]) }), "preview-nine")
            on(previews(theme, [windows[1]]), "preview-one")
            on(opened(theme, files) { ($0.search, $0.over) = ("plan", nil) }, "folder-search")
            on(opened(theme, files) { $0.steps += [.init(name: "Drafts"), .init(name: "Second half of the year"), .init(name: "December")]; $0.sort = .date; $0.kind = .document }, "folder-deep")
            on(opened(theme, []) { $0.state = .refused }, "folder-refused")
            on(opened(theme, []), "folder-empty")
            var into = strip(theme, all, held: (0, CGPoint(x: layout.tiles[2].midX / layout.icon, y: 0.7)))
            let drag = DockDrag(id: all[0].id, at: CGPoint(x: layout.tiles[2].midX, y: layout.tiles[2].midY), slot: 2, into: all[2].id)
            into.view = AnyView(ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Color(RGBA(0x4E7AC4)), Color(RGBA(0x24407A))], startPoint: .top, endPoint: .bottom)
                DockView(theme: theme, layout: layout, shown: all, drag: drag).offset(x: layout.capsule.minX, y: into.height - (display.frame.maxY - layout.capsule.minY))
            }.frame(width: display.frame.width, height: into.height))
            var mark = into
            mark.view = AnyView(ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Color(RGBA(0x4E7AC4)), Color(RGBA(0x24407A))], startPoint: .top, endPoint: .bottom)
                DockView(theme: theme, layout: layout, shown: all, mark: 7).offset(x: layout.capsule.minX, y: mark.height - (display.frame.maxY - layout.capsule.minY))
            }.frame(width: display.frame.width, height: mark.height))
            save([into, mark], "dock-into-\(kit)")
        }
    }

    /// Two panels side by side.
    private static func dockPair(_ one: (AnyView, CGSize), _ other: (AnyView, CGSize)) -> (AnyView, CGSize) {
        let view = HStack(alignment: .top, spacing: 8) { one.0.frame(width: one.1.width, height: one.1.height); other.0.frame(width: other.1.width, height: other.1.height) }
        return (AnyView(view), CGSize(width: one.1.width + other.1.width + 8, height: max(one.1.height, other.1.height)))
    }

    static func timeline(_ theme: Theme, _ edge: TimelineEdge, _ now: Date, _ folder: URL, _ name: String) {
        let clock = ClockModel(access: .allowed, sample: AgendaEvent.samples(now)), model = DayTimelineModel(), height: CGFloat = 820
        // Glass isn't drawn off screen.
        (model.theme, model.edge) = (theme, edge)
        let (top, ruler, events) = DayRulerView.read(clock, now: now, height: height)
        let call = ruler.blocks(events).first { $0.event.link != nil && $0.event.start > now }!
        model.pointer = (call.top + call.bottom) / 2
        model.hovered = [call.event]
        let card = DayCardView(model: model, clock: clock), rail = DayRulerView(model: model, clock: clock).frame(width: DayRulerView.width, height: height), sizes = theme.card
        var high = top + model.pointer! - 45
        if sizes.reach > 0 {
            let size = NSHostingView(rootView: card.environment(\.moment, now)).fittingSize
            (high, model.neck) = Neck.place(at: top + model.pointer!, height: size.height, rail: 0 ... height, round: sizes.ends)
            model.holds = high + model.neck.at
        }
        let placed = card.padding(.top, high)
        let row = HStack(alignment: .top, spacing: sizes.away - sizes.reach) {
            if edge == .left { rail; placed } else { placed; rail }
        }
        draw(row.padding(8).background(Color(RGBA(0x3A5FA0))).environment(\.moment, now), CGSize(width: 312 + sizes.away, height: height + 16), folder, name)
    }

    private static func pill(_ theme: Theme, _ battery: BatterySample, _ events: [AgendaEvent] = [], seat: Seat? = nil, open: PanelKind? = nil, pours: Bool = false, solid: Bool = false) -> some View {
        let model = PillModel(), seat = seat ?? alone(theme)
        model.apply(PillState(theme: theme, showsBattery: true, showsControlCenter: true, showsClock: true, battery: battery, open: open, seat: seat, pours: pours, solid: solid))
        // As much larger as its window is than the piece.
        return PillView(model: model, clock: ClockModel(access: .allowed, sample: events))
            .padding(EdgeInsets(top: -seat.top, leading: -seat.left, bottom: -seat.bottom, trailing: -seat.right))
    }

    /// What the clock counts down to, so many minutes away. The one in ten has no link to join.
    private static func cue(_ minutes: Double) -> AgendaEvent {
        let start = now.addingTimeInterval(minutes * 60)
        return AgendaEvent(id: "cue", title: "Planning", start: start, end: start.addingTimeInterval(1800), color: RGBA(0xBF5AF2),
                           link: minutes == 10 ? nil : MeetingLink.find(in: ["https://zoom.us/j/0"]))
    }

    /// With nothing beside it.
    private static func alone(_ theme: Theme) -> Seat {
        let piece = CGRect(x: 50, y: theme.inset, width: 100, height: 27), bar = CGRect(x: 0, y: 0, width: 200, height: 33), sides = Sides(left: .flare, right: .flare)
        return theme.kit == .liquid ? Seat(piece, sides, drawn: sides, bar: bar) : Seat(piece, bar: bar)
    }

    /// A whole bar with the built-in display's sizes and a made-up app, laid out as `Surface` does it: menus, three desktops and the
    /// song, then hidden icons with their arrow, icons and the pill. `filled`: macOS has given the bar a background of its own.
    /// `beside`: the song stands right beside the desktops, and is so many seconds in.
    static func bar(_ look: Theme, _ battery: BatterySample, filled: Bool = false, lit: Bool = false, opened: Opened? = nil, beside: Double? = nil, wall: Bool = true) -> some View {
        let theme = filled ? look.withoutBackdrop : look
        let display = DisplayInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 1470, height: 956), barHeight: 33, notch: 645.5 ... 824.5), place = display.barRect
        let names: [(String, CGFloat, CGFloat)] = [("Finder", 43, 62), ("File", 104, 38), ("Edit", 141, 41), ("View", 181, 45), ("Window", 225, 64), ("Help", 288, 46)]
        let symbols = ["leaf.fill", "bolt.fill", "moon.fill", "wifi", "hare.fill", "gauge", "paperplane.fill", "magnifyingglass"]
        let icons = symbols.indices.map { index in
            Item(id: ItemID(owner: "sample.\(index)", key: "#0"), pid: 1, title: "", frame: CGRect(x: 973 + CGFloat(index) * 34, y: 3, width: 34, height: 24), source: .read, kind: .thirdParty)
        }
        let status = [(Kind.battery, 1252, 26), (.controlCenter, 1294, 26), (.clock, 1333, 117)].map { kind, x, width in
            Item(id: ItemID(owner: "\(kind)", key: "#0"), pid: 1, title: "", frame: CGRect(x: CGFloat(x), y: 0, width: CGFloat(width), height: 33), source: .read, kind: kind)
        }
        let snapshot = BarSnapshot(display: display, focused: true, items: icons + status, menus: 10 ... 334, appMenus: 43 ... 334,
                                   titles: names.map { BarTitle(name: $0.0, span: $0.1 ... ($0.1 + $0.2)) }, menusSource: .read)
        let pill = Plan.pillFrame(snapshot, run: Plan.statusRun(snapshot)!, theme: theme), cover = Plan.menusCover(snapshot, theme: theme)!
        let runs = Arrange.hiddenRuns(snapshot, wishes: Wishes(hidden: Set(icons.prefix(3).map(\.id))), theme: theme)
        var shapes = Plan.backdrop(snapshot, theme: theme, pill: pill, cover: cover.rect, runs: runs)
        let tiles = samples(), strip = CGRect(x: 411, y: 3, width: DesktopStrip.width(tiles, limit: 5), height: 27), song = MusicModel()
        song.playback = Playback(song: Song(title: "Slow tide", artist: "Paper Harbour", length: 220), playing: true, position: beside ?? 83, at: now)
        (song.theme, song.awake, song.browsing) = (theme, true, lit)
        let lights = CGRect(x: 384, y: 3, width: LightsView.width(LightsState(microphone: true)), height: 27)
        let tune = CGRect(x: beside == nil ? 882 : strip.maxX + 4, y: 3, width: MusicPillView.widths(nil, theme)[0], height: 27)
        let pieces = BarPieces(snapshot, shapes: shapes, cover: cover, pill: pill, runs: runs, widgets: [.desktops: strip, .song: tune, .lights: lights])
        func seat(_ id: BarPieces.ID) -> Seat { Seat(pieces.rects[id]!, pieces.sides[id]!, drawn: pieces.sides[id]!, bar: place) }
        for index in shapes.indices { shapes[index].sides = pieces.sides[.icons(shapes[index].id)] }
        let back = BackdropModel(), front = CoverModel(), hidden = HiddenCoverModel(), desktops = WorkspacesModel(), lamps = LightsModel(), tuneSeat = SeatModel(), run = runs[0]
        let source = opened.flatMap { $0.kind == .hidden ? pieces.icons(at: run.handle.midX) : .pill }, solid = source.map { pieces.body(of: $0) } ?? []
        for index in shapes.indices { shapes[index].solid = solid.contains(.icons(shapes[index].id)) }
        back.apply(BackdropState(theme: theme, shapes: shapes, holes: theme.isClear ? [cover.rect, run.rect, pill] : [run.rect]))
        front.apply(CoverState(theme: theme, apple: cover.apple, titles: cover.titles, button: cover.button, island: cover.island, sides: pieces.sides[.menus], ruler: BarPlace(cover.rect, on: place, theme),
                               highlight: lit ? cover.titles.last.map { CoverHighlight(title: $0.name, rect: CGRect(x: $0.span.lowerBound, y: cover.apple.minY, width: $0.span.upperBound - $0.span.lowerBound, height: cover.apple.height), bold: false) } : nil))
        hidden.apply(HiddenCoverState(theme: theme, open: opened?.kind == .hidden, handle: run.handle.offsetBy(dx: -run.rect.minX, dy: 0), ruler: BarPlace(run.rect, on: place, theme),
                                      pieces: shapes.filter { $0.rect.insetBy(dx: -10, dy: 0).intersects(run.rect) }.map { $0.offsetBy(dx: -run.rect.minX, dy: 0) }))
        desktops.apply(tiles, theme: theme, width: strip.width, seat: seat(.desktops))
        lamps.apply(LightsState(theme: theme, microphone: true, seat: seat(.lights)))
        tuneSeat.apply(seat(.song))
        return ZStack(alignment: .topLeading) {
            if wall { LinearGradient(colors: [Color(RGBA(0x4E7AC4)), Color(RGBA(0x24407A))], startPoint: .leading, endPoint: .trailing) }
            if filled { Color.black.opacity(0.35).frame(height: 33) }
            BackdropView(model: back).frame(height: 33)
            ForEach(icons.dropFirst(3).indices, id: \.self) { index in Image(systemName: symbols[index]).foregroundStyle(.white).at(icons[index].frame) }
            CoverView(model: front).at(cover.rect)
            HiddenCoverView(model: hidden).at(run.rect)
            WorkspacesView(model: desktops).at(desktops.seat.window(strip))
            LightsView(model: lamps).at(seat(.lights).window(lights))
            MusicPillView(model: song, place: tuneSeat) {}.at(seat(.song).window(tune))
            if let opened {
                let middle = opened.kind == .hidden ? run.handle.midX : pill.maxX - opened.size.width / 2
                let into = CGRect(x: min(max(middle - opened.size.width / 2, 6), 1464 - opened.size.width).rounded(), y: 39, width: opened.size.width, height: opened.size.height)
                let mouth = opened.kind == .hidden ? pieces.mouth(at: run.handle.minX ... run.handle.maxX) : pieces.mouth(of: .pill, start: opened.kind == .battery ? 1265 : 1391)
                let pour = Pour(mouth: mouth, into: into, foot: pill.maxY, top: 0), window = pour.window
                let model = PourModel(pour.offsetBy(dx: -window.minX, dy: 0), opened.content)
                let _ = (model.by, model.loose) = (opened.by, opened.loose)
                PouredPanel(theme: look, model: model).at(window)
            }
            Self.pill(theme, battery, lit ? [cue(10)] : [], seat: seat(.pill), open: lit ? .calendar : opened?.kind, pours: source == .pill, solid: solid.contains(.pill)).at(pill)
        }
        .frame(width: 1470, height: opened.map { $0.size.height + 59 } ?? 45, alignment: .topLeading).clipped()
    }

    /// A panel under that bar, as far out as `by` says.
    struct Opened {
        var kind: PanelKind
        var size: CGSize
        var content: AnyView
        var by: CGFloat = 1, loose: CGFloat = 0

        /// The end of the bar it is at, and no more than its picture needs.
        var part: ClosedRange<CGFloat> { kind == .hidden ? min(780, 1440 - size.width) ... 1470 : 1040 ... 1470 }
    }

    private static func open(_ theme: Theme, _ battery: BatterySample, _ opened: Opened, filled: Bool = false) -> some View {
        bar(theme, battery, filled: filled, opened: opened).offset(x: -opened.part.lowerBound)
            .frame(width: opened.part.upperBound - opened.part.lowerBound, alignment: .leading).clipped()
    }

    /// Moments of a pour, side by side.
    private static func film(_ theme: Theme, _ battery: BatterySample, _ opened: Opened, _ moments: [(by: CGFloat, loose: CGFloat)], _ folder: URL, _ name: String) {
        let each = opened.part.upperBound - opened.part.lowerBound, columns = 4, rows = (moments.count + columns - 1) / columns
        let all = VStack(spacing: 6) {
            ForEach(0 ..< rows, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row * columns ..< min((row + 1) * columns, moments.count), id: \.self) { index in
                        open(theme, battery, { var now = opened; (now.by, now.loose) = moments[index]; return now }())
                    }
                }
            }
        }
        draw(all, CGSize(width: (each + 6) * CGFloat(columns) - 6, height: (opened.size.height + 65) * CGFloat(rows) - 6), folder, name)
    }

    /// - Parameter light: as when macOS is in Light mode, which only what macOS draws itself follows.
    static func draw<Content: View>(_ content: Content, _ size: CGSize, _ folder: URL, _ name: String, light: Bool = false) {
        guard isWanted(name) else { return }
        // Or every window drawn before would still follow what the next ones show.
        autoreleasepool { picture(content, size, folder, name, light) }
    }

    private static func picture<Content: View>(_ content: Content, _ size: CGSize, _ folder: URL, _ name: String, _ light: Bool) {
        try? bitmap(content, size, name, light)?.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
    }

    static func bitmap<Content: View>(_ content: Content, _ size: CGSize, _ name: String, _ light: Bool = false) -> NSBitmapImageRep? {
        let content = content.environment(\.moment, now), view = NSHostingView(rootView: content.environment(\.colorScheme, light ? .light : .dark))
        // What doesn't fit loses its edges.
        let least = NSHostingController(rootView: content).sizeThatFits(in: CGSize(width: size.width, height: 0)).height
        if least > size.height + 0.5 { print("\(name) needs \(least) of height and gets \(size.height)") }
        view.sizingOptions = []
        view.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        if light { window.appearance = NSAppearance(named: .aqua) }
        window.contentView = view
        // A few turns of the run loop, for what is drawn only once it appears.
        for _ in 0 ..< 6 { RunLoop.current.run(until: Date().addingTimeInterval(0.03)); view.layoutSubtreeIfNeeded() }
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = size
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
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
