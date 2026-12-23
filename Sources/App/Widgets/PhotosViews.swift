// The Photos widget's tile, card and lines in Settings, and the made-up pictures its samples show.

import AppKit
import BarModel
import Engine
import SwiftUI

/// A picture cut to fill its frame.
private struct PhotoFill: View {
    var image: NSImage

    var body: some View {
        Color.clear.overlay { Image(nsImage: image).resizable().scaledToFill() }.clipped().accessibilityHidden(true)
    }
}

struct PhotosTile: View {
    @ObservedObject var widget: PhotosWidget
    var look: TileLook

    var body: some View {
        if widget.face != "icon", let image = widget.small { PhotoFill(image: image) } else { TileSymbol(name: "photo", look: look) }
    }
}

struct PhotosCard: View {
    @ObservedObject var widget: PhotosWidget
    var theme: Theme

    private var quiet: Color { Color(theme.secondaryText) }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.pool.gap) {
            CardTitle(text: "Photos", isName: true, theme: theme) {
                if widget.access.reads { albumMenu }
            }
            switch widget.access {
            case .ask:
                CardAsk(symbol: "photo", title: "Show your photos here", text: "Meniscus shows one album. It changes nothing, and nothing leaves this Mac.",
                        button: "Allow…", theme: theme) { widget.allow() }
            case .denied:
                CardAsk(symbol: "lock", title: "Photos isn’t allowed", text: "Turn on Meniscus in System Settings › Privacy & Security › Photos.",
                        button: "Open System Settings", theme: theme) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") { NSWorkspace.shared.open(url) }
                }
            case .limited, .full:
                if widget.count == nil {
                    CardNote(symbol: "photo", text: "Looking…", theme: theme)
                } else if widget.count == 0 {
                    CardNote(symbol: "photo", text: "No photos in \(widget.album.name).", theme: theme)
                } else {
                    photo
                }
                if widget.access == .limited {
                    Text("Only the photos you let Meniscus see are here.").font(theme.font(11.5, .medium)).foregroundStyle(quiet).fixedSize(horizontal: false, vertical: true)
                }
                CardButton(title: "Open Photos", wide: true, theme: theme) { widget.openPhotos() }
            }
        }
    }

    private var albumMenu: some View {
        Menu {
            ForEach(widget.albums) { album in
                Toggle(album.name, isOn: Binding(get: { album.id == widget.album.id }, set: { _ in widget.choose(album: album.id) }))
            }
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: widget.album.name).font(theme.font(12.5, .medium)).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(Color(theme.beside(heading: "Photos").secondaryText)).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel("Album")
    }

    @ViewBuilder private var photo: some View {
        let shape = RoundedRectangle(cornerRadius: theme.pool.radius, style: .continuous)
        ZStack {
            shape.fill(theme.tray)
            if let image = widget.large { PhotoFill(image: image) } else { Image(systemName: "photo").font(.system(size: 26)).foregroundStyle(quiet) }
        }
        .frame(height: 180).clipShape(shape)
        .accessibilityElement().accessibilityLabel("Photo")
        HStack {
            CardIcon(symbol: "chevron.left", name: "Previous photo", size: 32, theme: theme) { widget.go(-1) }
            VStack(spacing: 1) {
                if let date = widget.date { Text(date.formatted(.dateTime.day().month(.wide).year())).font(theme.font(13.5, .bold, digits: true)) }
                Text("\(widget.index + 1) of \(widget.count ?? 0)").font(theme.font(11.5, .medium, digits: true)).foregroundStyle(quiet)
            }
            .lineLimit(1).frame(maxWidth: .infinity)
            CardIcon(symbol: "chevron.right", name: "Next photo", size: 32, theme: theme) { widget.go(1) }
        }
        if !widget.thumbnails.isEmpty {
            HStack(spacing: 8) {
                ForEach(widget.thumbnails, id: \.index) { one in
                    let small = RoundedRectangle(cornerRadius: min(theme.pool.radius, 14), style: .continuous)
                    Button { widget.show(one.index) } label: {
                        ZStack {
                            small.fill(theme.tray)
                            if let image = one.image { PhotoFill(image: image) }
                        }
                        .frame(height: 48).clipShape(small).contentShape(small)
                    }
                    .buttonStyle(.plain).accessibilityLabel("Photo \(one.index + 1)")
                }
                // So that two are no wider than four would be.
                ForEach(widget.thumbnails.count ..< 4, id: \.self) { _ in Color.clear.frame(height: 48) }
            }
        }
    }
}

struct PhotosSettings: View {
    @ObservedObject var widget: PhotosWidget
    var theme: Theme

    var body: some View {
        SettingsGroup(title: "Photos", theme: theme) {
            if widget.access.reads && !widget.albums.isEmpty {
                SettingsChoice(label: "Album", selection: Binding(get: { widget.album.id }, set: { widget.choose(album: $0) }),
                               options: widget.albums.map { ($0.id, $0.name) }, theme: theme)
            } else {
                SettingsRemark(text: widget.access == .denied ? "Photos isn’t allowed. The card has the way there." : "Turn it on and allow Photos on its card, to choose an album.", theme: theme)
            }
            SettingsChoice(label: "Next photo", selection: Binding(get: { widget.minutes }, set: { widget.set(minutes: $0) }),
                           options: PhotoTurns.choices.map { ($0, PhotoTurns.name($0)) }, kind: .few, theme: theme)
        }
    }
}

/// Hills and a sun, drawn here: the samples read no one's photos.
enum MadeUpPhoto {
    static func image(_ number: Int) -> NSImage {
        let colours: [(sky: UInt32, hill: UInt32)] = [(0xF4B17A, 0x7C4B80), (0x8CC7D9, 0x2F6B7A), (0xEBC36B, 0x8A5A2B), (0xB7C9F2, 0x4A5FA8), (0xCBE3B4, 0x4F7A4A)]
        let one = colours[number % colours.count]
        return NSImage(size: NSSize(width: 290, height: 180), flipped: false) { rect in
            func colour(_ hex: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1) }
            colour(one.sky).setFill()
            rect.fill()
            colour(0xFFF1D6).setFill()
            NSBezierPath(ovalIn: NSRect(x: 190, y: 100, width: 44, height: 44)).fill()
            colour(one.hill).setFill()
            let hills = NSBezierPath()
            hills.move(to: .zero)
            for point in [NSPoint(x: 0, y: 55), NSPoint(x: 70, y: 108), NSPoint(x: 128, y: 63), NSPoint(x: 176, y: 94), NSPoint(x: 290, y: 30), NSPoint(x: 290, y: 0)] { hills.line(to: point) }
            hills.close()
            hills.fill()
            return true
        }
    }
}
