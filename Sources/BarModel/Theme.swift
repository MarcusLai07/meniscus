// The bar's look (SPEC §2b): colours times a style. A palette says which colours, a style says how
// every part of the bar is drawn with them, and a `Theme` is the two put together, for the views.
// Pure data.

import CoreGraphics
import Foundation

public struct RGBA: Hashable, Sendable {
    public var red, green, blue, alpha: Double

    public init(_ hex: UInt32, alpha: Double = 1) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
        self.alpha = alpha
    }

    /// "1C1C1E", as it is saved.
    public init?(hex: String) {
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        self.init(value)
    }

    public var hex: String {
        String(format: "%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
    }

    /// Black or white, whichever reads better on this colour.
    public var ink: RGBA {
        let white = RGBA(0xFFFFFF), black = RGBA(0x000000)
        return contrast(with: white) > contrast(with: black) ? white : black
    }

    /// How well one reads on the other, from 1 for not at all to 21: WCAG's contrast, which asks for 4.5 for text
    /// and 3 for large text.
    public func contrast(with other: RGBA) -> Double {
        let (one, two) = (light, other.light)
        return (max(one, two) + 0.05) / (min(one, two) + 0.05)
    }

    /// How much light it gives, 0 for black to 1 for white.
    private var light: Double {
        func part(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * part(red) + 0.7152 * part(green) + 0.0722 * part(blue)
    }

    /// Text on a button of these colours: white as on macOS's own, or black where white wouldn't read on one of them.
    public static func ink(on colours: [RGBA]) -> RGBA {
        let white = RGBA(0xFFFFFF)
        return colours.allSatisfy { $0.contrast(with: white) >= 3.5 } ? white : RGBA(0x000000)
    }

    public func faded(_ alpha: Double) -> RGBA {
        var copy = self
        copy.alpha = alpha
        return copy
    }

    /// This colour with some of another in it, 0 for none to 1 for all.
    public func mixed(with other: RGBA, _ part: Double) -> RGBA {
        var copy = self
        copy.red += (other.red - red) * part
        copy.green += (other.green - green) * part
        copy.blue += (other.blue - blue) * part
        return copy
    }

    /// Another hue, as bright and as strong. A grey stays as it is.
    public func turned(_ degrees: Double) -> RGBA {
        let high = max(red, green, blue), low = min(red, green, blue), span = high - low
        guard span > 0 else { return self }
        var hue = high == red ? (green - blue) / span : high == green ? 2 + (blue - red) / span : 4 + (red - green) / span
        hue = (hue + degrees / 60).truncatingRemainder(dividingBy: 6)
        if hue < 0 { hue += 6 }
        func part(_ offset: Double) -> Double {
            let at = (offset + hue).truncatingRemainder(dividingBy: 6)
            return high - span * max(0, min(at, 4 - at, 1))
        }
        var copy = self
        (copy.red, copy.green, copy.blue) = (part(5), part(3), part(1))
        return copy
    }
}

/// The colours, whatever they are drawn on.
public struct Palette: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// The bar, its pieces and the panels.
    public var base: RGBA
    /// A part that stands out on the base.
    public var text: RGBA
    public var second: RGBA
    public var accent: RGBA
    /// The neon colours of edges and the clock, from first to last.
    public var glow: [RGBA]
    /// How it is drawn until the person picks a style.
    public var style: BarStyle

    init(_ id: String, _ name: String, _ base: UInt32, _ text: UInt32, _ second: UInt32, _ accent: UInt32, glow: [UInt32], _ style: BarStyle = .classic) {
        self.id = id
        self.name = name
        self.base = RGBA(base)
        self.text = RGBA(text)
        self.second = RGBA(second)
        self.accent = RGBA(accent)
        self.glow = glow.map { RGBA($0) }
        self.style = style
    }

    /// Everything from two colours: the text is whichever of light and dark reads on the background.
    public init(base: RGBA, accent: RGBA) {
        self.init("custom", "Custom", 0, 0, 0, 0, glow: [])
        let ink = base.ink
        self.base = base
        text = ink.mixed(with: base, 0.06)
        second = ink.mixed(with: base, 0.38)
        self.accent = accent
        glow = [accent.turned(-50), accent, accent.turned(50)]
    }

    public static let all: [Palette] = [
        Palette("classic", "Classic", 0x1C1C1E, 0xF5F5F7, 0xA1A1A6, 0x0A84FF, glow: [0x22D3EE, 0x8B5CF6, 0xFF3EA5]),
        Palette("meniscus", "Meniscus", 0x120E26, 0xF3F0FF, 0xB4ABD9, 0x7A5CFF, glow: [0x39D5FF, 0x8E74FF, 0xFF4FA3], .liquid),
        Palette("notch", "Black", 0x000000, 0xFFFFFF, 0x98989D, 0x30D158, glow: [0x30D158, 0x64D2FF, 0xBF5AF2]),
        Palette("mono", "Mono", 0x161616, 0xF5F5F7, 0xA1A1A6, 0xD1D1D6, glow: [0xFFFFFF, 0xB0B0B5, 0x77777C]),
        Palette("nord", "Nord", 0x2E3440, 0xECEFF4, 0xB5BDCB, 0x88C0D0, glow: [0x88C0D0, 0x5E81F4, 0xB48EAD]),
        Palette("ocean", "Ocean", 0x0B1B2B, 0xE3F1FF, 0x8FB0CC, 0x3FA9F5, glow: [0x5EEAD4, 0x3FA9F5, 0x6366F1]),
        Palette("tokyo", "Tokyo Night", 0x1A1B26, 0xC0CAF5, 0x949DC5, 0x7AA2F7, glow: [0x7DCFFF, 0x7AA2F7, 0xBB9AF7]),
        Palette("catppuccin", "Catppuccin", 0x1E1E2E, 0xCDD6F4, 0xAFB7D3, 0xCBA6F7, glow: [0x89DCEB, 0xCBA6F7, 0xF38BA8]),
        Palette("dracula", "Dracula", 0x282A36, 0xF8F8F2, 0xB4B7CF, 0xBD93F9, glow: [0x8BE9FD, 0xBD93F9, 0xFF79C6]),
        Palette("synthwave", "Synthwave", 0x241B2F, 0xFFFFFF, 0xB6A9D6, 0xFF7EDB, glow: [0x36F9F6, 0xB967FF, 0xFF7EDB]),
        Palette("rose", "Rosé Pine", 0x191724, 0xE0DEF4, 0x9D98BA, 0xEB6F92, glow: [0x9CCFD8, 0xC4A7E7, 0xEB6F92]),
        Palette("ember", "Ember", 0x1C1412, 0xF6E9E2, 0xC7A99C, 0xFF7A3D, glow: [0xFFD166, 0xFF7A3D, 0xEF2D56]),
        Palette("gruvbox", "Gruvbox", 0x282828, 0xEBDBB2, 0xBDAE93, 0xFABD2F, glow: [0xFABD2F, 0xFE8019, 0xFB4934]),
        Palette("everforest", "Everforest", 0x2D353B, 0xD3C6AA, 0xADB7AC, 0xA7C080, glow: [0xDBBC7F, 0xA7C080, 0x7FBBB3]),
        Palette("phosphor", "Phosphor", 0x050805, 0x33FF66, 0x1F9E42, 0x33FF66, glow: [0xB6FF3C, 0x33FF66, 0x00E5B0]),
    ]

    public static func named(_ id: String?) -> Palette { all.first { $0.id == id } ?? all[0] }
}

/// How every part of the bar is drawn: the menus, the icons, the status pill and the widgets alike.
public enum BarStyle: String, CaseIterable, Sendable {
    /// Pieces that hang from the screen's edge and run together, as if they were wet (docs/THEMES.md).
    case liquid
    /// Pieces of one colour, with the desktop between them. It was called Islands while Neon, Solid, Outline and Flat were beside it.
    case classic
    /// Text and boxes of it, as in a terminal.
    case console
    /// Scales and needles, as on a dashboard.
    case instrument
    /// Dots.
    case matrix
    /// Fields of colour that touch.
    case blocks
    /// Thick outlines and hard shadows.
    case sticker
    /// Set as a newspaper is.
    case broadsheet

    /// As it is saved. A name of the older five is Classic now.
    public init?(stored: String) {
        if ["islands", "neon", "solid", "outline", "flat"].contains(stored) { self = .classic } else { self.init(rawValue: stored) }
    }

    public var name: String { rawValue.capitalized }

    public var kit: Kit {
        switch self {
        case .liquid: .liquid
        case .classic: .standard
        case .console, .instrument, .matrix, .blocks, .sticker, .broadsheet: .cut
        }
    }
}

/// Which set of parts draws a style (docs/THEMES.md): the bar's pieces, the panels, their buttons and gauges. Each part
/// in `App` switches over this without a `default`, so one that lacks a drawing doesn't compile.
public enum Kit: Sendable {
    /// Classic's.
    case standard
    case liquid
    /// That of the six styles which a `Cut` describes.
    case cut
}

/// What the person chose.
public struct Look: Hashable, Sendable {
    /// A palette's `id`, or "custom" for the two colours below.
    public var palette: String
    /// None for the palette's own.
    public var style: BarStyle?
    public var base: RGBA
    public var accent: RGBA
    /// How solid the bar's pieces and the Timeline are: 0 lets all of what is behind them through, 1 nothing.
    public var opacity: Double { didSet { opacity = Self.step(opacity) } }
    public var text: TextLook
    /// What has a good end and a bad one is red, yellow and green, and not in the palette's colours.
    public var levels = false

    public init(palette: String = "classic", style: BarStyle? = nil, base: RGBA = RGBA(0x17132A), accent: RGBA = RGBA(0xFF5CAA),
                opacity: Double = 1, text: TextLook = TextLook()) {
        self.palette = palette
        self.style = style
        self.base = base
        self.accent = accent
        self.opacity = Self.step(opacity)
        self.text = text
    }

    /// Another look for one run, as "STYLE", "STYLE/PALETTE" or "STYLE/PALETTE/OPACITY"; what it leaves out stays as in `mine`.
    public static func trial(_ text: String, over mine: Look) -> Look? {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard let style = BarStyle(stored: parts[0]), parts.count <= 3 else { return nil }
        var look = mine
        look.style = style
        if parts.count > 1 {
            guard parts[1] == "custom" || Palette.all.contains(where: { $0.id == parts[1] }) else { return nil }
            look.palette = parts[1]
        }
        if parts.count > 2 {
            guard let opacity = Double(parts[2]) else { return nil }
            look.opacity = opacity
        }
        return look
    }

    /// What the switch to Liquid saves.
    public struct Met: Equatable, Sendable {
        public var palette: String
        public var style: BarStyle

        public init(palette: String, style: BarStyle) { (self.palette, self.style) = (palette, style) }
    }

    /// The first time a version with Liquid runs: the main design, in the colours that were saved, or the app's own at a first
    /// start. Nil once that has happened, so a style chosen since then stays.
    public static func meeting(palette: String?, style: String?, met: Bool) -> Met? {
        met ? nil : Met(palette: palette ?? (style == nil ? "meniscus" : "classic"), style: .liquid)
    }

    /// In steps of a twentieth, for a slider that stops at round numbers.
    private static func step(_ opacity: Double) -> Double { (min(max(opacity, 0), 1) * 20).rounded() / 20 }

    public var colours: Palette { palette == "custom" ? Palette(base: base, accent: accent) : .named(palette) }
    public var theme: Theme {
        var theme = Theme(colours, style: style, opacity: opacity)
        theme.textLook = text
        theme.levels = levels
        return theme
    }
}

extension Theme {
    /// What Settings is drawn in, whatever is chosen for the bar and the dock (docs/THEMES.md): nothing in it moves or changes as
    /// looks are tried.
    public static let settings = Look(palette: "meniscus", style: .liquid).theme
}

public struct Theme: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var style: BarStyle
    /// Fills the whole bar behind everything; nil lets the real bar show.
    public var barFill: RGBA?
    /// A shape behind the front app's menus; nil draws none.
    public var menusFill: RGBA?
    /// Shapes behind each group of real items; nil draws none.
    public var itemsFill: RGBA?
    /// The status pill and the widgets.
    public var pillFill: RGBA
    /// How solid the pieces and the bar's fill are. Pieces that hide something, as the pill hides Battery,
    /// Control Center and Clock, get glass behind them that does it when this is less than one.
    public var opacity: Double
    /// The line around every piece: none, one colour, or several for a glow that runs through them.
    public var edge: [RGBA]
    public var text: RGBA
    public var secondaryText: RGBA
    /// How large and heavy the words are.
    public var textLook = TextLook()
    public var accent: RGBA
    /// The panels that open under the pill (clock, battery).
    public var panelFill: RGBA
    /// The neon colours of the panels' edges and the clock, from first to last.
    public var glow: [RGBA]
    /// Corner radius; half the shape's height or more draws a capsule.
    public var radius: CGFloat
    /// How far shapes stay from the bar's top and bottom edges.
    public var inset: CGFloat = 3
    /// Room left and right of the items a shape surrounds.
    public var padding: CGFloat = 6
    /// The smallest gap between two shapes.
    public var gap: CGFloat = 4
    /// `Look.levels`.
    public var levels = false

    public init(_ palette: Palette, style chosen: BarStyle? = nil, opacity: Double = 1) {
        let style = chosen ?? palette.style
        id = palette.id
        name = palette.name
        self.style = style
        self.opacity = opacity
        let isStrip = style.cut?.isStrip == true
        barFill = isStrip ? palette.base.faded(opacity) : nil
        menusFill = isStrip ? nil : palette.base
        itemsFill = menusFill
        pillFill = palette.base
        edge = switch style {
        case .liquid: [palette.text.faded(0.13)]
        case .classic: [palette.base.ink.faded(0.12)]
        case .matrix: [palette.text.faded(0.13)]
        case .console, .instrument, .blocks, .sticker, .broadsheet: []
        }
        text = palette.text
        secondaryText = palette.second
        accent = palette.accent
        panelFill = palette.base
        glow = palette.glow
        radius = switch style {
        case .liquid: 13
        case .classic, .instrument, .matrix: 12
        case .sticker: 7
        case .console, .blocks, .broadsheet: 0
        }
        // Its fields are as high as the bar.
        if style == .blocks { inset = 0 }
        // Its ruler is under the pieces.
        if style == .instrument { inset = Cut.ruler }
    }

    public static let all: [Theme] = Palette.all.map { Theme($0) }
    public static let classic = named("classic")
    public static let nord = named("nord")
    public static let phosphor = named("phosphor")
    public static let notch = named("notch")

    public static func named(_ id: String?) -> Theme { Theme(.named(id)) }

    public var kit: Kit { style.kit }

    /// One colour for a thin line, where a glow would be too much.
    public var pillStroke: RGBA? { edge.first }

    /// True when the theme fills the bar with an opaque colour. The cover over the app menus
    /// is then plain bar; otherwise it is a pill like the status pill.
    public var opaqueBar: Bool { (barFill?.alpha ?? 0) >= 1 }

    /// On a bar that macOS has filled itself: nothing behind the real items would show.
    public var withoutBackdrop: Theme {
        var theme = self
        (theme.barFill, theme.itemsFill) = (nil, nil)
        return theme
    }

    /// Without the desktop showing through, as the panels are.
    public var solid: Theme {
        var theme = self
        theme.opacity = 1
        return theme
    }

    /// The desktop shows through the pieces.
    public var isClear: Bool { opacity < 1 }

    /// What a piece on the bar is filled with. On a see-through bar of the same colour that is nothing: the
    /// bar is already there.
    public func tint(_ fill: RGBA) -> RGBA { fill.faded(isClear && barFill?.faded(1) == fill ? 0 : opacity) }

    /// Behind text and marks on a see-through piece, so that they read on any desktop: the clearer, the stronger.
    public var shade: RGBA { panelFill.faded(isClear ? 0.9 - 0.6 * opacity : 0) }

    /// Text on the accent colour, and on the glow that runs across a button.
    public var onAccent: RGBA { .ink(on: [accent]) }
    public var onGlow: RGBA { .ink(on: glow) }

    /// Text on liquid: white where it reads on all of the glow, else black.
    public var onLiquid: RGBA {
        if let cut { return .ink(on: [paint(cut)]) }
        let white = RGBA(0xFFFFFF)
        return glow.allSatisfy { $0.contrast(with: white) >= 4.5 } ? white : RGBA(0x000000)
    }

    /// How much text colour lies on a panel under a row or a card, and in glass that holds liquid.
    public static let trayTint = 0.07, vesselTint = 0.12

    /// A card in Settings, and on it what a choice or a button lies in.
    public var cardFill: RGBA { panelFill.mixed(with: text, Self.trayTint) }
    public var wellFill: RGBA { cardFill.mixed(with: text, 0.08) }

    /// The second text, a link, what marks the chosen one, and what marks where the keyboard is: each as near to `text` as it has
    /// to be to read there, or to be seen.
    public var quiet: RGBA { clear(secondaryText, 4.5) }
    public var link: RGBA { clear(accent, 4.5) }
    public var mark: RGBA { clear(liquid[0], 3) }
    /// All of the liquid's colours, as marks.
    public var marks: [RGBA] { liquid.map { clear($0, 3) } }
    public var focus: RGBA { clear(accent, 3) }

    private func clear(_ colour: RGBA, _ least: Double) -> RGBA {
        let grounds = [panelFill, cardFill, wellFill]
        return stride(from: 0, through: 1, by: 0.05).lazy.map { colour.mixed(with: text, $0) }
            .first { colour in grounds.allSatisfy { colour.contrast(with: $0) >= least } } ?? text
    }

    /// These colours as faint as they have to be for `text` to read on them there, `most` at most. On a background of one's own
    /// that text only just reads on, they would be too faint to see: there they first get darker under light text, or lighter.
    public func wash(_ colours: [RGBA], under: Double, most: Double) -> [RGBA] {
        let below = panelFill.mixed(with: text, under), least = min(4.5, text.contrast(with: below))
        for shift in stride(from: 0, through: 1, by: 0.1) {
            let colours = colours.map { $0.mixed(with: text.ink, shift) }, all = Self.along(colours)
            if let part = stride(from: most, through: 0.08, by: -0.01).first(where: { part in all.allSatisfy { text.contrast(with: below.mixed(with: $0, part)) >= least } }) {
                return colours.map { $0.faded(part) }
            }
        }
        return colours.map { $0.faded(0) }
    }

    /// A gradient of these, which may be darker between two of them than at either.
    private static func along(_ colours: [RGBA]) -> [RGBA] {
        colours + zip(colours, colours.dropFirst()).flatMap { one, next in stride(from: 0.05, to: 1, by: 0.05).map { one.mixed(with: next, $0) } }
    }

    /// What liquid is made of, from first to last: the glow, lightened where `onLiquid` wouldn't read on it, or between it and the next.
    public var liquid: [RGBA] {
        if let cut { return Array(repeating: paint(cut), count: 3) }
        let ink = onLiquid
        func lighter(_ colours: [RGBA], _ part: Double) -> [RGBA] { colours.map { $0.mixed(with: RGBA(0xFFFFFF), part) } }
        // A hair more than 4.5, as the darkest spot may lie between two steps.
        func reads(_ colours: [RGBA]) -> Bool { Self.along(colours).allSatisfy { $0.contrast(with: ink) >= 4.51 } }
        let each = glow.map { colour in stride(from: 0, through: 1, by: 0.05).lazy.map { lighter([colour], $0) }.first(where: reads)?[0] ?? colour }
        return stride(from: 0, through: 1, by: 0.05).lazy.map { lighter(each, $0) }.first(where: reads) ?? each
    }
}
