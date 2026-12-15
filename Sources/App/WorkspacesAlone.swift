// `--workspaces`: only the Workspaces widget, with nothing drawn on the menu bar, to try it beside
// another menu bar manager. Each display's tiles then sit just below the middle of its bar. `--workspaces arrows`
// goes one desktop at a time, as it would without the direct shortcuts.
//
// `--workspaces check DIR`: reads the desktops once, prints how many apps are on each (no names), saves
// pictures of the tiles in every theme and at every width, and quits. Switches nothing.

import AppKit
import BarModel
import Engine
import SwiftUI

@MainActor
enum WorkspacesAlone {
    private static let watch = DesktopsWatch()
    private static var strips: [UInt32: (tile: Tile, model: WorkspacesModel)] = [:]
    private static var preferences: UserDefaults = .standard
    private static var readings = 0

    static func start(_ arguments: [String], defaults: UserDefaults) {
        preferences = defaults
        let checking = arguments.first == "check"
        let begin = Date()
        watch.usesNumbers = arguments.first != "arrows"
        watch.onStuck = { NSSound.beep() }
        watch.onChange = { tiles in
            MainActor.assumeIsolated {
                print(String(format: "%7.2f  ", Date().timeIntervalSince(begin)) + describe(tiles))
                if checking {
                    if readings == 0 { pictures(tiles, folder: URL(fileURLWithPath: arguments.dropFirst().first ?? ".")) }
                    readings += 1
                    // Turned off and on again, as in Settings, it must tell the same once more.
                    if readings == 2 { return NSApp.terminate(nil) }
                    watch.stop()
                    watch.start()
                } else {
                    place(tiles)
                }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { place(watch.tiles) }
        }
        watch.start()
        if !checking { print("Workspaces alone. Click a tile to go there; right-click to quit, or press Ctrl-C.") }
    }

    /// "1:2* 2:0 | full:1" – each desktop's number and how many apps it has, * for the one that shows.
    private static func describe(_ tiles: [DesktopTile]) -> String {
        var text = "", display: String?
        for tile in tiles {
            if let display { text += display == tile.desktop.display ? " " : " | " }
            display = tile.desktop.display
            text += "\(tile.desktop.number.map(String.init) ?? "full"):\(tile.apps.count)\(tile.showing ? "*" : "")"
        }
        return text
    }

    private static func place(_ tiles: [DesktopTile]) {
        let displays = Geometry.displays(barWindows: WindowWatch.read().bars, previous: [])
        for (id, strip) in strips where !displays.contains(where: { $0.id == id }) { strip.tile.hide() }
        let theme = Theme.named(preferences.string(forKey: "theme"))
        for display in displays {
            let here = DesktopsWatch.tiles(tiles, on: display.id)
            let strip = strips[display.id] ?? make(display.id)
            guard let width = DesktopStrip.widths(here).first else { strip.tile.hide(); continue }
            strip.model.apply(here, theme: theme, width: width)
            strip.tile.move(to: CGRect(x: (display.frame.midX - width / 2).rounded(), y: display.barRect.maxY + 6, width: width, height: display.barHeight - 2 * theme.inset),
                            animated: strip.tile.isVisible)
            strip.tile.show()
        }
    }

    private static func make(_ id: UInt32) -> (tile: Tile, model: WorkspacesModel) {
        let model = WorkspacesModel(), tile = Tile(level: 26, clickThrough: false)
        model.hasSettings = false
        model.act = { action in
            switch action {
            case let .go(id): watch.go(to: id)
            case .missionControl: DesktopsWatch.openMissionControl()
            case .quit: NSApp.terminate(nil)
            case .hide, .settings: break
            }
        }
        tile.contentView = HostingView(rootView: WorkspacesView(model: model))
        strips[id] = (tile, model)
        return (tile, model)
    }

    private static func pictures(_ tiles: [DesktopTile], folder: URL) {
        for theme in Theme.all {
            for width in DesktopStrip.widths(tiles) {
                let model = WorkspacesModel()
                model.apply(tiles, theme: theme, width: width)
                let view = NSHostingView(rootView: WorkspacesView(model: model).padding(6).background(Color(theme.barFill ?? RGBA(0x3A3A3C))))
                view.frame = CGRect(x: 0, y: 0, width: width + 12, height: 36)
                view.layoutSubtreeIfNeeded()
                guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * 2, pixelsHigh: 72, bitsPerSample: 8, samplesPerPixel: 4,
                                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
                rep.size = view.bounds.size
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(theme.id)-\(model.limit).png"))
            }
        }
    }
}
