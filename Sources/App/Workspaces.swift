// The Workspaces widget (docs/WORKSPACES.md): each desktop is a tile with the icons of its apps, and the
// one that shows is lit. A click on a tile goes there.

import AppKit
import BarModel
import Engine
import SwiftUI

/// Where the desktops show: on the bar, or in a capsule beside the dock (docs/DOCK.md, "Widgets at the dock").
enum WorkspacesPlace: String, CaseIterable {
    case off, bar, dock

    /// `workspacesPlace`, or before there was one the switch `workspaces`, on unless it was turned off.
    static func read(_ defaults: UserDefaults) -> WorkspacesPlace {
        if let stored = defaults.string(forKey: "workspacesPlace").flatMap(WorkspacesPlace.init) { return stored }
        return defaults.object(forKey: "workspaces") as? Bool ?? true ? .bar : .off
    }

    /// The switch too, for a copy from before the dock had widgets.
    func write(_ defaults: UserDefaults) {
        defaults.set(rawValue, forKey: "workspacesPlace")
        defaults.set(self != .off, forKey: "workspaces")
    }
}

enum WorkspacesAction {
    case go(Int)
    /// The tile of the desktop that shows already.
    case stay
    case missionControl, hide, settings, quit
}

/// One bar's tiles.
final class WorkspacesModel: ObservableObject {
    @Published var tiles: [DesktopTile] = []
    @Published var theme = Theme.classic
    /// How many icons a tile shows, from the room the strip got.
    @Published var limit = DesktopStrip.limits[0]
    @Published var seat = Seat()
    /// The tile just clicked: lit at once, without waiting for the switch.
    @Published private(set) var aim: Int?
    var act: (WorkspacesAction) -> Void = { _ in }
    /// Off when the widget runs alone, with no settings window.
    var hasSettings = true

    private var forget: DispatchWorkItem?

    var lit: Int? { aim ?? tiles.first(where: \.showing)?.id }

    func go(to id: Int) {
        guard tiles.first(where: { $0.id == id })?.showing == false else { return act(.stay) }
        aim = id
        keepAim()
        act(.go(id))
    }

    /// A desktop further takes about a second.
    private func keepAim() {
        let work = DispatchWorkItem { [weak self] in self?.aim = nil }
        forget?.cancel()
        forget = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }

    func apply(_ next: [DesktopTile], theme: Theme, width: CGFloat, seat: Seat = Seat()) {
        if seat != self.seat { self.seat = seat }
        let moved = next.first(where: \.showing)?.id != tiles.first(where: \.showing)?.id
        if next != tiles { tiles = next }
        if theme != self.theme { self.theme = theme }
        let limit = DesktopStrip.limit(next, in: width)
        if limit != self.limit { self.limit = limit }
        guard aim != nil else { return }
        if next.first(where: \.showing)?.id == aim { aim = nil } else if moved { keepAim() }
    }
}

/// What the desktops lie on, with the light on the one that shows: a tile for each, or one piece for all where it hangs.
private struct DesktopPieces: View {
    @ObservedObject var model: WorkspacesModel

    var body: some View {
        let theme = model.theme, tiles = model.tiles, limit = model.limit
        GeometryReader { proxy in
            let radius = min(theme.radius, proxy.size.height / 2, DesktopStrip.dot / 2 - 1)
            ZStack(alignment: .leading) {
                if let sides = model.seat.sides {
                    Island(theme: theme, sides: sides).frame(width: DesktopStrip.width(tiles, limit: limit))
                } else {
                    DesktopRow(tiles: tiles, limit: limit) { _ in Island(theme: theme, radius: radius) }
                }
                // One light that slides from tile to tile.
                if let index = tiles.firstIndex(where: { $0.id == model.lit }) {
                    DesktopLight(theme: theme, radius: radius).frame(width: DesktopStrip.width(tiles[index], limit: limit))
                        .offset(x: tiles[..<index].reduce(0) { $0 + DesktopStrip.width($1, limit: limit) + DesktopStrip.gap })
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
        }
        // A button in front of them goes up to the bar's top by itself.
        .padding(.top, model.seat.top)
    }
}

private struct DesktopRow<Content: View>: View {
    var tiles: [DesktopTile]
    var limit: Int
    @ViewBuilder var content: (DesktopTile) -> Content

    var body: some View {
        HStack(spacing: DesktopStrip.gap) {
            ForEach(tiles) { tile in
                content(tile).frame(width: DesktopStrip.width(tile, limit: limit)).frame(maxHeight: .infinity)
            }
        }
    }
}

struct WorkspacesView: View {
    @ObservedObject var model: WorkspacesModel

    var body: some View {
        let tiles = model.tiles, limit = model.limit
        let _ = Draws.count("desktops")
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                DesktopPieces(model: model)
                DesktopRow(tiles: tiles, limit: limit) { tile in
                    Button { model.go(to: tile.id) } label: { icons(tile, limit) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Self.spoken(tile, among: tiles))
                        .accessibilityAddTraits(tile.id == model.lit ? .isSelected : [])
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
            .contextMenu {
                Button("Mission Control") { model.act(.missionControl) }
                Divider()
                if model.hasSettings {
                    Button("Hide Workspaces") { model.act(.hide) }
                    Button("Settings…") { model.act(.settings) }
                }
                Button("Quit Meniscus") { model.act(.quit) }
            }
        }
        .animation(Motion.spring, value: tiles)
        .animation(Motion.spring, value: model.lit)
        .animation(Motion.spring, value: limit)
        .seated(model.seat, reaching: true)
    }

    private func icons(_ tile: DesktopTile, _ limit: Int) -> some View {
        HStack(spacing: DesktopStrip.between) {
            if tile.apps.isEmpty || limit == 0 {
                model.theme.disc.fill(Color(tile.id != model.lit ? model.theme.secondaryText : [.field, .bar].contains(model.theme.cut?.meter) ? model.theme.fields[0].ink : model.theme.text)).frame(width: 5, height: 5)
            } else {
                ForEach(tile.apps.prefix(limit), id: \.self) { app in
                    Image(nsImage: AppIcons.icon(app)).resizable().frame(width: DesktopStrip.icon, height: DesktopStrip.icon)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .reaching(up: model.seat.top)
    }

    private static func spoken(_ tile: DesktopTile, among tiles: [DesktopTile]) -> String {
        let name = tile.desktop.number.map { "Desktop \($0)" } ?? "Full-screen app"
        let apps = tile.apps.compactMap { NSRunningApplication(processIdentifier: $0)?.localizedName }
        return apps.isEmpty ? name : name + ", " + apps.formatted(.list(type: .and))
    }
}

/// App icons drawn once at the size they are shown, for the sharpest display.
@MainActor
enum AppIcons {
    private static var icons: [pid_t: NSImage] = [:]

    /// Made-up apps, for pictures.
    static func pretend(_ samples: [pid_t: NSImage]) { icons.merge(samples) { $1 } }

    static func icon(_ pid: pid_t) -> NSImage {
        if let icon = icons[pid] { return icon }
        // Another app may get the number of one that quit, so old ones go.
        if icons.count > 100 { icons = [:] }
        let size = NSSize(width: DesktopStrip.icon, height: DesktopStrip.icon)
        guard let app = NSRunningApplication(processIdentifier: pid), let icon = app.icon else { return NSImage(size: size) }
        let small = NSImage(size: size)
        for scale in [1.0, 2.0] {
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
                                             samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
            else { continue }
            rep.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSGraphicsContext.current?.imageInterpolation = .high
            icon.draw(in: NSRect(origin: .zero, size: size))
            NSGraphicsContext.restoreGraphicsState()
            small.addRepresentation(rep)
        }
        icons[pid] = small
        return small
    }
}
