// The tray beside the dock and the strip on the bar (docs/WIDGETS.md): what every widget's tile lies on.

import BarModel
import SwiftUI

/// One display's tray: which tiles have room there.
final class TrayModel: ObservableObject {
    @Published var tiles: [TrayTile] = []
}

/// The tiles, in a frame as high as the dock's.
struct TrayTiles: View {
    var tiles: [TrayTile]
    @ObservedObject var center: WidgetCenter
    var look: TileLook
    /// The display it is on.
    var display: UInt32

    var body: some View {
        HStack(spacing: look.side / 6) {
            ForEach(tiles) { tile in
                TrayTileView(widget: center.widget(tile.kind), live: tile.live, wide: tile.wide, isOpen: center.open?.kind == tile.kind && center.open?.display == display, waits: center.waiting.contains(tile.kind), look: look) {
                    center.toggle(tile.kind, on: display)
                }
                .contextMenu { WidgetMenu(center: center, kind: tile.kind) }
            }
        }
        .foregroundStyle(Color(look.theme.text))
    }
}

struct TrayTileView: View {
    @ObservedObject var widget: Widget
    var live: CGFloat?
    var wide: CGFloat?
    var isOpen = false
    /// Something in it waits on the person.
    var waits = false
    var look: TileLook
    var press: () -> Void = {}

    var body: some View {
        let s = look.side, radius = look.theme.cut?.control == nil && look.theme.cut != nil ? s / 2 : s / 4, shape = RoundedRectangle(cornerRadius: look.theme.cut?.control == 0 ? 0 : radius, style: .continuous), look = isOpen ? look : onField
        Button(action: press) {
            Group { if live != nil { widget.liveTile(look) } else if wide != nil { widget.wideTile(look) } else { widget.tile(look) } }
                .frame(width: (live ?? wide).map { look.size($0) } ?? s, height: s)
                .background { if isOpen { shape.fill(look.theme.filling).opacity(0.3) } else if let cut = look.theme.cut { tileGround(cut, shape) } else { shape.fill(Color(look.theme.text).opacity(0.07)) } }
                .foregroundStyle(Color(look.theme.text))
                .clipShape(shape)
                .overlay {
                    if !isOpen, waits, look.theme.cut?.meter == .bar {
                        // In Sticker every tile has a line round it, and any colour: a ring outside that, on the dock.
                        shape.inset(by: -3.5).strokeBorder(self.look.theme.filling, lineWidth: 2)
                    } else if isOpen || waits {
                        shape.strokeBorder(look.theme.filling, lineWidth: 2)
                    }
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if let badge = widget.badge, live == nil {
                Text(badge).font(look.font(11, .heavy)).foregroundStyle(Color(look.theme.onFilling)).padding(.horizontal, look.size(5))
                    .frame(minWidth: look.size(18), minHeight: look.size(18)).background(look.theme.tablet.fill(look.theme.filling))
                    .fixedSize().offset(x: look.size(5), y: -look.size(5)).allowsHitTesting(false)
            }
        }
        .help(widget.kind.title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(widget.kind.title).accessibilityValue([widget.badge, widget.glance.text].compactMap { $0 }.first ?? "")
        .accessibilityAddTraits(.isButton).accessibilityAction(.default, press)
    }
}

extension TrayTileView {
    /// Where the style has fields of colour, a tile is one of them. One with levels of its own isn't: they are colours already.
    fileprivate var onField: TileLook {
        guard let cut = look.theme.cut, cut.meter == .field || cut.meter == .bar, wide == nil, widget.kind != .system else { return look }
        var look = look
        look.theme = look.theme.onField(WidgetKind.allCases.firstIndex(of: widget.kind) ?? 0)
        return look
    }

    @ViewBuilder fileprivate func tileGround(_ cut: Cut, _ shape: RoundedRectangle) -> some View {
        let theme = onField.theme, isField = theme.panelFill != look.theme.panelFill
        switch cut.meter {
        case .cells: shape.strokeBorder(Color(theme.panelFill.mixed(with: theme.text, 0.4)), lineWidth: 1)
        case .rule: EmptyView()
        default:
            ZStack {
                shape.fill(Color(isField ? theme.panelFill : theme.soft))
                if cut.line > 0 { shape.strokeBorder(Color(look.theme.outline), lineWidth: 2) }
            }
            .foregroundStyle(Color(theme.text))
        }
    }
}

/// A right click on a tile, or on its part of the strip.
struct WidgetMenu: View {
    var center: WidgetCenter
    var kind: WidgetKind

    var body: some View {
        let place = center.place(of: kind)
        Button("Move Left") { center.move(kind, by: -1) }
        Button("Move Right") { center.move(kind, by: 1) }
        Divider()
        Button(place == .dock ? "Show on the Menu Bar" : "Show at the Dock") { center.put(kind, place == .dock ? .bar : .dock) }
        Button("Turn Off \(kind.title)") { center.put(kind, .off) }
        Divider()
        Button("Settings…") { center.settings(kind) }
    }
}

/// The capsule beside the dock.
struct ShelfTrayView: View {
    @ObservedObject var model: TrayModel
    @ObservedObject var center: WidgetCenter
    @ObservedObject var look: ShelfLook
    var display: UInt32

    var body: some View {
        ShelfCapsule(look: look) {
            TrayTiles(tiles: model.tiles, center: center, look: TileLook(theme: look.theme, side: look.icon), display: display)
        }
    }
}

// MARK: On the bar

/// The widgets that are on the bar: one piece, a part for each.
struct WidgetStrip: View {
    struct Part: Equatable, Identifiable {
        var kind: WidgetKind
        var width: CGFloat
        var id: WidgetKind { kind }

        /// Digits all count as the widest, so that a number that changes moves nothing.
        init(_ kind: WidgetKind, _ glance: WidgetGlance, _ theme: Theme) {
            self.kind = kind
            if !glance.figures.isEmpty {
                let each = glance.figures.map { BarFigures.width($0, theme) }
                width = (each.reduce(0, +) + CGFloat(each.count - 1) * BarFigures.gap).rounded(.up) + 14
                return
            }
            let text = glance.text.map { String($0.map { $0.isNumber ? "0" : $0 }) }
            width = (text.map { theme.width(of: $0, WidgetStrip.size) + 5 } ?? 0).rounded(.up) + WidgetStrip.symbol + 14
        }
    }

    static let size: CGFloat = 12, symbol: CGFloat = 17

    /// All of them, or fewer from the right end.
    static func widths(_ parts: [Part]) -> [CGFloat] { parts.indices.reversed().map { parts[...$0].reduce(4) { $0 + $1.width } } }
    static func shown(_ parts: [Part], in width: CGFloat) -> [Part] {
        var room = width - 4
        return Array(parts.prefix { part in
            room -= part.width
            return room > -0.5
        })
    }
    /// Where one is, from the strip's left.
    static func span(of kind: WidgetKind, _ parts: [Part], in width: CGFloat) -> ClosedRange<CGFloat>? {
        var x: CGFloat = 2
        for part in shown(parts, in: width) {
            if part.kind == kind { return x ... x + part.width }
            x += part.width
        }
        return nil
    }

    @ObservedObject var center: WidgetCenter
    @ObservedObject var model: StripModel
    @ObservedObject var place: SeatModel
    var display: UInt32

    var body: some View {
        let theme = model.theme
        HStack(spacing: 0) {
            ForEach(model.parts) { part in
                WidgetGlanceView(widget: center.widget(part.kind), isOpen: center.open?.kind == part.kind && center.open?.display == display, theme: theme, seat: place.seat) {
                    center.toggle(part.kind, on: display)
                }
                .frame(width: part.width)
                .contextMenu { WidgetMenu(center: center, kind: part.kind) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Color(theme.text)).legible(theme)
        .background { Island(theme: theme, sides: place.seat.sides).inPiece(place.seat) }
        .seated(place.seat, reaching: true)
    }
}

final class StripModel: ObservableObject {
    @Published var theme = Theme.classic
    @Published var parts: [WidgetStrip.Part] = []
}

private struct WidgetGlanceView: View {
    @ObservedObject var widget: Widget
    var isOpen: Bool
    var theme: Theme
    var seat: Seat
    var press: () -> Void

    var body: some View {
        Button(action: press) {
            GlanceWords(glance: widget.glance, theme: theme)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { if isOpen { theme.block(8).fill(theme.filling).opacity(0.35).padding(.vertical, 2) } }
            .reaching(seat)
        }
        .buttonStyle(.plain)
        .help(widget.kind.title).accessibilityLabel(widget.kind.title).accessibilityValue(widget.glance.text ?? "")
    }
}

/// What a widget says on the bar.
struct GlanceWords: View {
    var glance: WidgetGlance
    var theme: Theme

    var body: some View {
        if glance.figures.isEmpty {
            HStack(spacing: 5) {
                Image(systemName: glance.symbol).font(.system(size: 12, weight: .semibold)).frame(width: WidgetStrip.symbol)
                if let text = glance.text { Text(text).font(theme.font(WidgetStrip.size, digits: true)).lineLimit(1).fixedSize() }
            }
        } else {
            BarFigures(figures: glance.figures, theme: theme)
        }
    }
}

/// Several figures on the bar: each a small column, and beside it the name over the value.
struct BarFigures: View {
    static let gap: CGFloat = 9, column: CGFloat = 4, small: CGFloat = 7.5, large: CGFloat = 11

    var figures: [WidgetFigure]
    var theme: Theme

    var body: some View {
        HStack(spacing: Self.gap) {
            ForEach(figures) { figure in
                HStack(spacing: 4) {
                    TileColumn(level: figure.level ?? 0, colour: theme.level(figure.strain) ?? theme.liquid[0], width: Self.column, height: 17, theme: theme)
                    VStack(alignment: .leading, spacing: -1) {
                        Text(figure.name).font(theme.font(Self.small, .semibold)).foregroundStyle(Color(theme.secondaryText))
                        Text(figure.value).font(theme.font(Self.large, .bold, digits: true))
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(width: Self.width(figure, theme), alignment: .leading)
            }
        }
    }

    /// Percents count as two digits, so that a 9 that becomes a 10 moves nothing.
    static func width(_ figure: WidgetFigure, _ theme: Theme) -> CGFloat {
        let digits = figure.value.map { $0.isNumber ? "0" : String($0) }.joined()
        let value = digits == "0%" ? "00%" : digits
        // The value is bold, which is wider than what is measured.
        return (max(theme.width(of: figure.name, small), theme.width(of: value, large) * 1.08) + column + 4).rounded(.up)
    }
}
