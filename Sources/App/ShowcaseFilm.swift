// The film at the top of the README: `--panels DIR --named film`, which scripts/readme-pictures.sh turns into docs/images. An
// ordinary Mac, with a full menu bar and a plain dock; then Meniscus comes to each part of it in turn. All of it is made up, as in
// Showcase, and every part but the ordinary Mac is drawn by the app.

import AppKit
import BarModel
import SwiftUI

@MainActor
final class ShowcaseFilm {
    /// Where the camera is, what it says there, and for how long.
    private struct Stop {
        var title: String, line: String
        /// The middle of the words, in parts of the picture.
        var words: UnitPoint
        /// In the screen's points.
        var shows: CGRect
        var stays: Double
    }

    static let rate = 20.0
    private static let output = CGSize(width: 1440, height: 842), flight = 0.85, each = 0.6
    private static let screen = PanelPictures.screen, whole = CGRect(origin: .zero, size: screen)
    private static let styles: [BarStyle] = [.console, .instrument, .matrix, .blocks, .sticker, .broadsheet, .classic]
    private static let stops = [
        Stop(title: "An ordinary Mac", line: "A full menu bar, and a dock that opens apps", words: UnitPoint(x: 0.5, y: 0.46), shows: whole, stays: 1.6),
        Stop(title: "A menu bar you can read", line: "Icons you rarely use wait behind one arrow", words: UnitPoint(x: 0.5, y: 0.5), shows: CGRect(x: 820, y: 0, width: 650, height: 380.3), stays: 2.7),
        Stop(title: "It pours", line: "Click the clock for the month and what comes next", words: UnitPoint(x: 0.4, y: 0.46), shows: whole, stays: 2.7),
        Stop(title: "A dock that does more", line: "Widgets sit beside your apps, each with a card", words: UnitPoint(x: 0.36, y: 0.42), shows: CGRect(x: 244, y: 236.4, width: 1066, height: 623.6), stays: 3.4),
        Stop(title: "Your day, down the edge", line: "Point at an event for its card", words: UnitPoint(x: 0.62, y: 0.72), shows: CGRect(x: 0, y: 130, width: 735, height: 430), stays: 2.6),
        Stop(title: "Eight styles", line: "And fifteen colour sets", words: UnitPoint(x: 0.493, y: 0.465), shows: whole, stays: 1.3 + each * Double(styles.count)),
    ]
    /// When each stop is reached.
    private static let at: [Double] = stops.indices.map { index in stops[..<index].reduce(0) { $0 + $1.stays + flight } }
    private static let length = at.last! + stops.last!.stays
    /// When the bar and the dock are swept over, and how long that takes.
    private static let sweeps = (bar: at[1] + 0.3, dock: at[3] + 0.2, takes: 1.1)
    /// The first frame of each part that begins with much of the picture new, and of each of the camera's moves, marked so. The
    /// script starts afresh at each, so that nothing of what was before is left behind.
    private static let parts: [(starts: Int, moves: Bool)] = {
        let rests = at.dropFirst() + [sweeps.bar, sweeps.dock].map { $0 + sweeps.takes } + [at[2] + 1.5, at[3] + 2.3, at[4] + 0.7] + styles.indices.map { at[5] + 1.3 + each * Double($0) }
        let all = rests.map { ($0, false) } + at.dropFirst().map { ($0 - flight, true) }
        return all.map { (starts: Int(($0.0 * rate).rounded(.up)), moves: $0.1) }.sorted { $0.starts < $1.starts }
    }()

    private let theme = PanelPictures.look(.liquid), defaults: UserDefaults, host: WidgetHost, clock: ClockModel
    private let display = DisplayInfo(id: 1, frame: CGRect(origin: .zero, size: screen), barHeight: 33)
    private let battery = BatterySample(time: PanelPictures.now, percent: 80, watts: 9.4, charging: false, pluggedIn: false, minutesLeft: 214)
    private var drawn: [String: CGImage] = [:]

    init() {
        let suite = "com.marcuslai.Meniscus.pictures.\(ProcessInfo.processInfo.processIdentifier)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        clock = ClockModel(access: .allowed, sample: AgendaEvent.samples(PanelPictures.now), face: .liquid)
        host = WidgetHost(defaults: defaults, clock: clock)
    }

    /// `share`: which part of the frames, as several runs draw side by side.
    func draw(_ folder: URL, _ share: (part: Int, of: Int)) {
        Degrees.fixed = false
        defer {
            defaults.removePersistentDomain(forName: "com.marcuslai.Meniscus.pictures.\(ProcessInfo.processInfo.processIdentifier)")
            Degrees.fixed = nil
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if share.part == 0 { try? Self.parts.map { $0.moves ? "\($0.starts) moves\n" : "\($0.starts)\n" }.joined().write(to: folder.appendingPathComponent("film-parts.txt"), atomically: true, encoding: .utf8) }
        let frames = Int((Self.length * Self.rate).rounded())
        for frame in frames * share.part / share.of ..< frames * (share.part + 1) / share.of {
            autoreleasepool {
                guard let image = picture(Double(frame) / Self.rate) else { return }
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(String(format: "film-%03d.png", frame)))
            }
        }
    }

    // MARK: A frame

    private func picture(_ time: Double) -> CGImage? {
        let index = Self.at.lastIndex { $0 <= time } ?? 0, stop = Self.stops[index], next = Self.stops[min(index + 1, Self.stops.count - 1)]
        let leaving = max(0, time - Self.at[index] - stop.stays) / Self.flight
        guard let scene = scene(time), let view = Self.context(Self.output, deep: true), let context = Self.context(Self.output) else { return nil }
        // A moving camera blurs, as a real one does while its shutter is open.
        let pictures = leaving > 0 ? 24 : 1
        view.interpolationQuality = leaving > 0 ? .medium : .high
        for one in 0 ..< pictures {
            let shows = Self.between(stop.shows, next.shows, max(0, leaving - 0.4 / Self.rate / Self.flight * Double(one) / Double(pictures))), zoom = Self.output.width / shows.width
            view.setAlpha(1 / CGFloat(one + 1))
            view.draw(scene, in: CGRect(x: -shows.minX * zoom, y: Self.output.height - (Self.screen.height - shows.minY) * zoom, width: Self.screen.width * zoom, height: Self.screen.height * zoom))
        }
        guard let seen = view.makeImage() else { return nil }
        context.draw(seen, in: CGRect(origin: .zero, size: Self.output))
        // The last stop's words make way for the styles' own names.
        let named = index == Self.stops.count - 1 && time >= Self.at[index] + 1.3
        if !named { words(stop, 1 - leaving / 0.3, context) }
        if leaving > 0 { words(next, (leaving - 0.7) / 0.3, context) }
        return context.makeImage()
    }

    private func words(_ stop: Stop, _ shown: Double, _ context: CGContext) {
        guard shown > 0 else { return }
        let size = CGSize(width: 1000, height: 190)
        let image = layer("words \(stop.title)", size) {
            VStack(spacing: 6) {
                Text(stop.title).font(self.theme.font(68, .heavy)).foregroundStyle(.white)
                Text(stop.line).font(self.theme.font(28, .semibold)).foregroundStyle(.white.opacity(0.92))
            }
            .shadow(color: .black.opacity(0.55), radius: 16).shadow(color: .black.opacity(0.35), radius: 4).frame(width: size.width, height: size.height)
        }
        guard let image else { return }
        context.saveGState()
        context.setAlpha(min(1, shown))
        context.draw(image, in: CGRect(x: Self.output.width * stop.words.x - size.width / 2, y: Self.output.height * (1 - stop.words.y) - size.height / 2, width: size.width, height: size.height))
        context.restoreGState()
    }

    // MARK: The desktop

    /// All of the desktop at that moment, at twice its size in points.
    private func scene(_ time: Double) -> CGImage? {
        let (at, stops) = (Self.at, Self.stops), size = Self.screen
        let style = Int((time - at[5] - 1.3) / Self.each + 1e-6)
        if time >= at[5] + 1.3 - 1e-6 {
            let style = Self.styles[min(style, Self.styles.count - 1)]
            return layer("style \(style)", size) { PanelPictures.desktop(PanelPictures.look(style), self.host, title: style.name) }
        }
        guard let context = Self.context(CGSize(width: size.width * 2, height: size.height * 2)) else { return nil }
        context.scaleBy(x: 2, y: 2)
        func put(_ image: CGImage?, _ alpha: Double = 1, x: CGFloat = 0) {
            guard let image, alpha > 0 else { return }
            context.saveGState()
            context.setAlpha(min(1, alpha))
            let (width, height) = (CGFloat(image.width) / 2, CGFloat(image.height) / 2)
            context.draw(image, in: CGRect(x: x, y: size.height - height, width: width, height: height))
            context.restoreGState()
        }
        put(layer("wall", size) { PanelPictures.wall(self.theme, .aurora, size) })

        // The day comes in from the edge.
        let came = Self.springs(time - at[4] - 0.1, 0.7), card = (time - at[4] - 1.35) / 0.18
        if came > 0 {
            put(layer("day", size) { PanelPictures.today(self.theme, self.clock, pointed: false).frame(width: size.width, height: size.height, alignment: .topLeading).environment(\.isShowcase, true) }, 1 - card, x: -70 * (1 - came))
            put(card > 0 ? layer("day pointed", size) { PanelPictures.today(self.theme, self.clock).frame(width: size.width, height: size.height, alignment: .topLeading).environment(\.isShowcase, true) } : nil, card)
        }

        let (_, _, row) = PanelPictures.laid(host, display), tray = row.pieces[0].frame, plain = Dock.row(tiles: PanelPictures.made.count + 1, size: 46, on: display, shelf: Shelf(left: [], right: [], tube: false)).dock.capsule
        let foot = row.dock.capsule.union(tray), up = { (rect: CGRect) in CGRect(x: rect.minX, y: size.height - rect.maxY, width: rect.width, height: rect.height) }
        // The dock, from its middle to both ends.
        let dock = (time - Self.sweeps.dock) / Self.sweeps.takes
        let last = time >= at[5] - 0.2
        sweep(context, dock, band: CGRect(x: foot.minX - 60, y: 0, width: foot.width + 120, height: size.height), glows: [up(row.dock.capsule), up(tray)], from: [735, 735]) {
            put(self.layer("plain dock", size) { PlainDock(place: plain) })
        } new: {
            put(self.layer("dock", size) { PanelPictures.dock(self.theme, self.host, self.display, lifted: false).environment(\.isShowcase, true) })
        }
        if last { put(layer("dock lifted", size) { PanelPictures.dock(self.theme, self.host, self.display).environment(\.isShowcase, true) }) }

        // A widget's card, over its tile.
        let opened = min((time - at[3] - 2.0) / 0.18, 1 - (time - at[3] - stops[3].stays + 0.05) / 0.2), tile = CGPoint(x: tray.minX + tray.width * 0.7, y: tray.midY)
        if opened > 0 {
            let widget = WidgetKind.weather.type.samples(host).first!.widget, view = WidgetCard(widget: widget, theme: theme).environment(\.moment, PanelPictures.now)
            let anchor = DockAnchor(display: display, layout: row.dock, x: tile.x, gap: 12), frame = anchor.frame(DockPanel.size(view, width: widget.cardWidth, in: anchor.room))
            put(layer("card", size) { view.frame(width: frame.width, height: frame.height).position(x: frame.midX, y: frame.midY).frame(width: size.width, height: size.height) }, opened)
        }

        // The bar, from its right end, and the clock's panel out of it.
        let bar = (time - Self.sweeps.bar) / Self.sweeps.takes, by = poured(time)
        sweep(context, bar, band: CGRect(x: -60, y: size.height - 45, width: size.width + 120, height: 45), glows: [CGRect(x: -60, y: size.height - 33, width: size.width + 120, height: 33)], from: [size.width + 40]) {
            put(self.layer("plain bar", size) { PlainBar() })
        } new: {
            let most = PanelPictures.screen.height - 39 - 100, panel = CGSize(width: self.theme.panel.clock.width, height: min(self.theme.panel.clock.height, most))
            put(self.layer("bar \(by)", CGSize(width: size.width, height: by > 0 ? panel.height + 59 : 45)) {
                let content = AnyView(ClockPanel(theme: self.theme, model: self.clock, openCalendar: { _ in }).frame(width: panel.width, height: panel.height))
                return PanelPictures.bar(self.theme, self.battery, opened: by > 0 ? PanelPictures.Opened(kind: .calendar, size: panel, content: content, by: by) : nil, wall: false).environment(\.isShowcase, true)
            })
        }
        pointer(context, time, clock: CGPoint(x: 1391, y: 17), tile: tile)
        return context.makeImage()
    }

    /// How far the clock's panel is out: it goes a little past its place, comes back, and runs in again before the camera has left.
    private func poured(_ time: Double) -> Double {
        func out(_ since: Double) -> Double { let part = min(max(since / 0.75, 0), 1); return 1 - pow(1 - part, 4) * cos(part * 5) }
        if time >= Self.at[5] - 0.5 { return out(time - Self.at[5] + 0.5) }
        let since = time - Self.at[2] - 0.75, back = (time - Self.at[2] - Self.stops[2].stays) / 0.3
        guard since > 0, back < 1 else { return 0 }
        return back > 0 ? pow(1 - back, 1.5) : out(since)
    }

    /// Swept over by liquid: the old on one side of its surface and the new on the other. In the context's own coordinates, from the
    /// bottom left.
    /// - Parameter from: where it starts. One goes to the left; two part, one to each side.
    private func sweep(_ context: CGContext, _ done: Double, band: CGRect, glows: [CGRect], from: [CGFloat], old: () -> Void, new: () -> Void) {
        if done <= 0 { return old() }
        if done >= 1 { return new() }
        let part = done * done * (3 - 2 * done), left = from[0] + (band.minX - 200 - from[0]) * part, right = from.count > 1 ? from[1] + (band.maxX + 200 - from[1]) * part : band.maxX
        // The surface stands out in its middle, as a meniscus does.
        let bulge = min(band.height, 90) * 0.34, inside = CGMutablePath(), low = max(glows[0].minY - 14, band.minY), high = min(glows[0].maxY + 14, band.maxY)
        inside.move(to: CGPoint(x: left, y: band.maxY))
        inside.addLine(to: CGPoint(x: left, y: high))
        inside.addQuadCurve(to: CGPoint(x: left, y: low), control: CGPoint(x: left - bulge * 2, y: (low + high) / 2))
        inside.addLine(to: CGPoint(x: left, y: band.minY))
        inside.addLine(to: CGPoint(x: right, y: band.minY))
        inside.addLine(to: CGPoint(x: right, y: low))
        inside.addQuadCurve(to: CGPoint(x: right, y: high), control: CGPoint(x: right + (from.count > 1 ? bulge * 2 : 0), y: (low + high) / 2))
        inside.addLine(to: CGPoint(x: right, y: band.maxY))
        inside.closeSubpath()
        let outside = CGMutablePath()
        outside.addRect(CGRect(x: -500, y: -500, width: 3000, height: 3000))
        outside.addPath(inside)
        context.saveGState()
        context.addPath(outside)
        context.clip(using: .evenOdd)
        old()
        context.restoreGState()
        context.saveGState()
        context.addPath(inside)
        context.clip()
        new()
        context.restoreGState()
        // The liquid itself, thinning out behind its surface.
        let colours = theme.liquid.map { NSColor(Color($0)) }, tail: CGFloat = 230
        context.saveGState()
        context.addPath(inside)
        context.clip()
        let shapes = CGMutablePath()
        for glow in glows { shapes.addRoundedRect(in: glow, cornerWidth: min(glow.height / 2, 22), cornerHeight: min(glow.height / 2, 22)) }
        context.addPath(shapes)
        context.clip()
        for (edge, way) in from.count > 1 ? [(left, 1.0), (right, -1.0)] : [(left, 1.0)] {
            let start = edge - bulge * way, stops: [(CGFloat, NSColor, CGFloat)] = [(0, colours[0], 1), (0.3, colours[1 % colours.count], 0.95), (0.62, colours[2 % colours.count], 0.75), (1, colours[2 % colours.count], 0)]
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map { $0.1.withAlphaComponent($0.2).cgColor } as CFArray, locations: stops.map(\.0)) else { continue }
            context.drawLinearGradient(gradient, start: CGPoint(x: start, y: 0), end: CGPoint(x: start + tail * way, y: 0), options: [])
        }
        context.restoreGState()
    }

    /// The pointer goes to what it clicks, as a person's would.
    private func pointer(_ context: CGContext, _ time: Double, clock: CGPoint, tile: CGPoint) {
        let at = Self.at, event = CGPoint(x: 52, y: 292)
        let trips: [(from: CGPoint, to: CGPoint, starts: Double, takes: Double, clicks: Bool, until: Double)] = [
            (CGPoint(x: 1180, y: 330), clock, at[2] + 0.05, 0.55, true, at[2] + Self.stops[2].stays), (CGPoint(x: 900, y: 560), tile, at[3] + 1.25, 0.55, true, at[3] + Self.stops[3].stays), (CGPoint(x: 330, y: 480), event, at[4] + 0.7, 0.55, false, at[4] + Self.stops[4].stays)]
        guard let trip = trips.first(where: { time >= $0.starts && time < $0.until }) else { return }
        let part = min((time - trip.starts) / trip.takes, 1), eased = part * part * (3 - 2 * part), since = time - trip.starts - trip.takes
        let place = CGPoint(x: trip.from.x + (trip.to.x - trip.from.x) * eased, y: Self.screen.height - (trip.from.y + (trip.to.y - trip.from.y) * eased))
        context.saveGState()
        context.setAlpha(min(1, (time - trip.starts) / 0.15 + 0.2, max(0, (trip.until - time) / 0.15)))
        if trip.clicks, since >= 0, since < 0.45 {
            let wide = 8 + 26 * since / 0.45
            context.setStrokeColor(NSColor.white.withAlphaComponent(1 - since / 0.45).cgColor)
            context.setLineWidth(2.5)
            context.strokeEllipse(in: CGRect(x: place.x - wide, y: place.y - wide, width: wide * 2, height: wide * 2))
        }
        let arrow = NSCursor.arrow, scale: CGFloat = trip.clicks && since >= 0 && since < 0.12 ? 1.25 : 1.5
        if let image = arrow.image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let size = CGSize(width: arrow.image.size.width * scale, height: arrow.image.size.height * scale)
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: place.x - arrow.hotSpot.x * scale, y: place.y - size.height + arrow.hotSpot.y * scale, width: size.width, height: size.height))
        }
        context.restoreGState()
    }

    // MARK: Helpers

    /// Drawn once in a run.
    private func layer<Content: View>(_ name: String, _ size: CGSize, _ content: () -> Content) -> CGImage? {
        if let image = drawn[name] { return image }
        let image = PanelPictures.bitmap(content(), size, name)?.cgImage
        // The panel's moments are each seen once.
        if !name.hasPrefix("bar 0.") && !name.hasPrefix("bar 1.0") || name == "bar 1.0" || name == "bar 0.0" { drawn[name] = image }
        return image
    }

    private static func context(_ size: CGSize, deep: Bool = false) -> CGContext? {
        // With 16 bits a colour, so that averaging many pictures doesn't darken it.
        CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: deep ? 16 : 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: deep ? CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue : CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }

    private static func between(_ a: CGRect, _ b: CGRect, _ part: Double) -> CGRect {
        let eased = part * part * part * (part * (part * 6 - 15) + 10)
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * eased }
        return CGRect(x: mix(a.minX, b.minX), y: mix(a.minY, b.minY), width: mix(a.width, b.width), height: mix(a.height, b.height))
    }

    /// 0 to 1, and a little past it on the way.
    private static func springs(_ since: Double, _ takes: Double) -> Double {
        let part = min(max(since / takes, 0), 1)
        return part == 0 ? 0 : 1 - pow(1 - part, 3) * cos(part * 4)
    }
}

/// A menu bar as many have it: every icon there is, side by side.
private struct PlainBar: View {
    private let names: [(String, CGFloat)] = [("Finder", 43), ("File", 104), ("Edit", 141), ("View", 181), ("Window", 225), ("Help", 288)]
    private let symbols = ["cloud.fill", "music.note", "lock.fill", "display", "leaf.fill", "bolt.fill", "moon.fill", "wifi", "hare.fill", "gauge", "paperplane.fill", "magnifyingglass"]

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.3).frame(width: 1470, height: 33)
            Group {
                Image(systemName: "apple.logo").font(.system(size: 15)).at(CGRect(x: 10, y: 0, width: 28, height: 33))
                ForEach(names, id: \.1) { name, x in Text(name).font(.system(size: 13.5, weight: name == "Finder" ? .bold : .medium)).fixedSize().offset(x: x + 9, y: 8) }
                ForEach(symbols.indices, id: \.self) { index in Image(systemName: symbols[index]).font(.system(size: 14)).at(CGRect(x: 837 + CGFloat(index) * 34, y: 0, width: 34, height: 33)) }
                Image(systemName: "battery.75percent").font(.system(size: 16)).at(CGRect(x: 1250, y: 0, width: 34, height: 33))
                Image(systemName: "switch.2").font(.system(size: 14)).at(CGRect(x: 1290, y: 0, width: 30, height: 33))
                Text("Thu Dec 17  10:09").font(.system(size: 13.5, weight: .medium)).fixedSize().at(CGRect(x: 1333, y: 0, width: 127, height: 33))
            }
            .foregroundStyle(.white)
        }
        .frame(width: PanelPictures.screen.width, height: PanelPictures.screen.height, alignment: .topLeading)
    }
}

/// A dock that has apps on it, and no more.
private struct PlainDock: View {
    var place: CGRect

    var body: some View {
        let shown = PanelPictures.apps(running: [0, 2, 3, 6], front: 3), step = (place.width - 16) / CGFloat(shown.count)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.white.opacity(0.2)).overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.28)) }.at(place)
            ForEach(shown.indices, id: \.self) { index in
                let x = place.minX + 8 + step * (CGFloat(index) + 0.5)
                if let icon = shown[index].icon { Image(nsImage: icon).resizable().frame(width: 50, height: 50).position(x: x, y: place.midY - 1) }
                if shown[index].tile.running { Circle().fill(.white.opacity(0.85)).frame(width: 4, height: 4).position(x: x, y: place.maxY - 4) }
            }
        }
        .frame(width: PanelPictures.screen.width, height: PanelPictures.screen.height, alignment: .topLeading)
    }
}
