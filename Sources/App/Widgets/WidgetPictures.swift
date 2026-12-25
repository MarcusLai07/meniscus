// Pictures of the tray's widgets for `--panels`: a sheet for each, with its tile, its part of the bar and its card in every
// made-up state. `--panels DIR --only system,calls` draws just those.

import AppKit
import BarModel
import SwiftUI

extension PanelPictures {
    @MainActor static func saveWidgets(to path: String, _ kinds: [WidgetKind] = WidgetKind.allCases) {
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Settings of its own, so that what the person chose doesn't show, and nothing is written over it.
        let suite = "com.marcuslai.Meniscus.pictures.\(ProcessInfo.processInfo.processIdentifier)", defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        Degrees.fixed = false
        defer { Degrees.fixed = nil }
        let host = WidgetHost(defaults: defaults, clock: ClockModel(access: .allowed, sample: AgendaEvent.samples(now)))
        let themes = [("liquid", Theme(.named("meniscus"), style: .liquid)), ("pale", Look(palette: "custom", style: .liquid, base: RGBA(0xFAF4E8), accent: RGBA(0x2A6FDB)).theme), ("classic", Theme.classic)].map { name, theme in
            var theme = theme
            // As it is until the person turns it off.
            theme.levels = true
            return (name, theme)
        } + PanelPictures.cuts
        for kind in kinds {
            let samples = kind.type.samples(host)
            if samples.isEmpty { print("widget \(kind.rawValue) has no samples") }
            for (name, theme) in themes where !samples.isEmpty { sheet(samples, theme, folder, "widget-\(kind.rawValue)-\(name)") }
        }
        for (name, theme) in themes { faces(kinds, host, theme, folder, "widgets-faces-\(name)") }
        tray(host, defaults, folder)
    }

    /// Everything each quiet tile can show, with what the bar shows for it.
    @MainActor private static func faces(_ kinds: [WidgetKind], _ host: WidgetHost, _ theme: Theme, _ folder: URL, _ name: String) {
        let look = TileLook(theme: theme, side: 48), kinds = kinds.filter { !$0.faces.isEmpty }
        guard !kinds.isEmpty else { return }
        let rows = VStack(alignment: .leading, spacing: 14) {
            ForEach(kinds) { kind in
                HStack(alignment: .top, spacing: 12) {
                    Text(kind.title).font(.system(size: 12, weight: .bold)).foregroundStyle(.white).frame(width: 110, alignment: .leading)
                    ForEach(kind.faces) { face in
                        if let widget = kind.type.samples(host).first?.widget {
                            let _ = widget.show(face: face.id)
                            let part = WidgetStrip.Part(kind, widget.glance, theme)
                            VStack(spacing: 6) {
                                TrayTileView(widget: widget, live: nil, wide: widget.wide, look: look).foregroundStyle(Color(theme.text)).padding(8).background(Island(theme: theme, radius: 18, glass: theme.cut != nil))
                                GlanceWords(glance: widget.glance, theme: theme)
                                .foregroundStyle(Color(theme.text)).frame(width: part.width, height: 27).background(Island(theme: theme))
                                Text(face.name).font(.system(size: 10)).foregroundStyle(.white.opacity(0.8))
                            }
                            .frame(width: max(106, (widget.wide ?? 0) + 24))
                        }
                    }
                }
            }
        }
        draw(rows.padding(18).background(Color(RGBA(0x2A3A5F))), CGSize(width: 1320, height: CGFloat(kinds.count) * 142 + 30), folder, name)
    }

    /// Each state in a column: the tile with a capsule round it, what the bar shows, and the card.
    @MainActor private static func sheet(_ samples: [(name: String, widget: Widget)], _ theme: Theme, _ folder: URL, _ name: String) {
        let look = TileLook(theme: theme, side: 48)
        let cards = samples.map { sample -> (AnyView, CGSize) in
            let card = WidgetCard(widget: sample.widget, theme: theme)
            // As high as an 956-point display has room for over the dock.
            let size = DockPanel.size(card.environment(\.moment, now), width: sample.widget.cardWidth, in: CGSize(width: 1446, height: 2000))
            if size.height > 800 { print("\(name) \(sample.name): the card is \(Int(size.height)) high, and a laptop has room for 800") }
            return (AnyView(card.frame(width: size.width, height: size.height)), size)
        }
        // As wide as the wider of the card and what stands over it.
        let widths = samples.indices.map { index -> CGFloat in
            let widget = samples[index].widget, live = widget.live.map { $0 + 8 } ?? 0
            return max(cards[index].1.width, 48 + live + 20 + 12 + WidgetStrip.Part(widget.kind, widget.glance, theme).width + 4)
        }
        let columns = HStack(alignment: .top, spacing: 18) {
            ForEach(samples.indices, id: \.self) { index in
                let widget = samples[index].widget, live = widget.live, part = WidgetStrip.Part(widget.kind, widget.glance, theme)
                VStack(alignment: .leading, spacing: 12) {
                    Text(samples[index].name).font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                    HStack(spacing: 12) {
                        HStack(spacing: 8) {
                            TrayTileView(widget: widget, live: nil, look: look)
                            if let live { TrayTileView(widget: widget, live: live, waits: !widget.waits.isEmpty, look: look) }
                        }
                        .foregroundStyle(Color(theme.text)).padding(10).background(Island(theme: theme, radius: theme.dock(icon: 48, height: 68).radius, glass: theme.cut != nil))
                        GlanceWords(glance: widget.glance, theme: theme)
                        .foregroundStyle(Color(theme.text)).frame(width: part.width, height: 27).padding(.horizontal, 2).background(Island(theme: theme))
                    }
                    cards[index].0
                }
                .frame(width: widths[index], alignment: .leading)
            }
        }
        let width = widths.reduce(0, +) + CGFloat(samples.count + 1) * 18, height = (cards.map(\.1.height).max() ?? 0) + 144
        draw(columns.padding(18).frame(width: width, height: height, alignment: .topLeading).background(Color(RGBA(0x2A3A5F))), CGSize(width: width, height: height), folder, name)
    }

    /// The first sample of each widget in one tray beside each other, open and not, at two sizes; and in Settings.
    @MainActor private static func tray(_ host: WidgetHost, _ defaults: UserDefaults, _ folder: URL) {
        let center = WidgetCenter(defaults: defaults, clock: host.clock)
        for kind in WidgetKind.allCases { center.use(kind.type.samples(host).first?.widget ?? kind.make(host), at: .dock) }
        for (name, theme) in [("liquid", Theme(.named("meniscus"), style: .liquid)), ("classic", Theme.classic)] {
            let rows = VStack(spacing: 14) {
                ForEach([48.0, 36], id: \.self) { side in
                    TrayTiles(tiles: center.tray, center: center, look: TileLook(theme: theme, side: side), display: 0)
                        .padding(side * 5 / 24).background(Island(theme: theme, radius: theme.dock(icon: side, height: side * 17 / 12).radius))
                }
            }
            draw(rows.padding(18).background(Color(RGBA(0x2A3A5F))), CGSize(width: 760, height: 180), folder, "widgets-tray-\(name)")
            let model = SettingsModel()
            (model.widgets, model.page) = (center, .widgets)
            model.state.look = theme.kit == .liquid ? Look(palette: "meniscus", style: .liquid) : Look(palette: "classic")
            model.opened = model.state.look
            for (page, entry) in [("all", nil)] + WidgetEntry.groups.flatMap(\.entries).map({ ($0.id, Optional($0)) }) {
                model.widget = entry
                let size = CGSize(width: theme.kit.settings.window.width, height: entry == nil ? 1180 : 620)
                draw(SettingsView(model: model, clock: host.clock, updates: Updates(sample: .latest(now), version: Version("0.2.0")), height: size.height).background(Color(NSColor.windowBackgroundColor)),
                     size, folder, "settings-widgets-\(name)-\(page)")
            }
        }
        // Some on and some off, in every style and with small words and large.
        for (index, kind) in WidgetKind.allCases.enumerated() where index % 3 > 0 { center.use(center.widget(kind), at: index % 3 == 1 ? .off : .bar) }
        for style in BarStyle.allCases {
            for size in TextLook.Size.allCases where size != .medium {
                let model = SettingsModel(), height = CGFloat(style == .classic ? 1180 : 1240)
                (model.widgets, model.page) = (center, .widgets)
                model.state.look = Look(palette: PanelPictures.colours[style] ?? (style == .classic ? "classic" : "meniscus"), style: style, text: TextLook(size: size))
                (model.opened, model.state.music) = (model.state.look, .pill)
                draw(SettingsView(model: model, clock: host.clock, updates: Updates(sample: .latest(now), version: Version("0.2.0")), height: height).background(Color(NSColor.windowBackgroundColor)),
                     CGSize(width: model.theme.kit.settings.window.width, height: height), folder, "settings-widgets-list-\(style)-\(size)")
                guard size == .large, style.cut == nil else { continue }
                // In a window as high as it really is, come back from a page far down; and with macOS in Light mode.
                let window = model.theme.kit.settings.window
                model.left = .tray(.tools)
                draw(SettingsView(model: model, clock: host.clock, updates: Updates(sample: .latest(now), version: Version("0.2.0"))).background(Color(NSColor.windowBackgroundColor)), window, folder, "settings-widgets-list-\(style)-back")
                model.left = nil
                draw(SettingsView(model: model, clock: host.clock, updates: Updates(sample: .latest(now), version: Version("0.2.0"))).background(Color(NSColor.windowBackgroundColor)), window, folder, "settings-widgets-list-\(style)-light", light: true)
            }
        }
    }
}
