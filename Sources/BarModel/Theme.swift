// Drawn themes (SPEC §2b): shapes and colours behind the real items, and the status
// pill's look. Pure data.

import CoreGraphics

public struct RGBA: Hashable, Sendable {
    public var red, green, blue, alpha: Double

    public init(_ hex: UInt32, alpha: Double = 1) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
        self.alpha = alpha
    }

    /// Relative brightness, 0 for black to 1 for white (Rec. 709 weights, no gamma).
    public var luminance: Double { 0.2126 * red + 0.7152 * green + 0.0722 * blue }
}

public struct Theme: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// Fills the whole bar behind everything; nil lets the real bar show.
    public var barFill: RGBA?
    /// A shape behind the front app's menus; nil draws none.
    public var menusFill: RGBA?
    /// Shapes behind each group of real items; nil draws none.
    public var itemsFill: RGBA?
    /// The status pill. Always opaque: it hides Battery, Control Center and Clock.
    public var pillFill: RGBA
    public var pillStroke: RGBA?
    public var text: RGBA
    public var secondaryText: RGBA
    public var accent: RGBA
    /// The panels that open under the pill (calendar, battery).
    public var panelFill: RGBA
    /// Corner radius; half the shape's height or more draws a capsule.
    public var radius: CGFloat = 8
    /// How far shapes stay from the bar's top and bottom edges.
    public var inset: CGFloat = 3
    /// Room left and right of the items a shape surrounds.
    public var padding: CGFloat = 6
    /// The smallest gap between two shapes.
    public var gap: CGFloat = 4

    public static let classic = Theme(
        id: "classic", name: "Classic",
        barFill: nil, menusFill: nil, itemsFill: RGBA(0xFFFFFF, alpha: 0.14),
        pillFill: RGBA(0x1C1C1E), pillStroke: RGBA(0xFFFFFF, alpha: 0.12),
        text: RGBA(0xF5F5F7), secondaryText: RGBA(0xA1A1A6), accent: RGBA(0x0A84FF),
        panelFill: RGBA(0x1C1C1E), radius: 12
    )
    public static let nord = Theme(
        id: "nord", name: "Nord",
        barFill: RGBA(0x2E3440), menusFill: RGBA(0x3B4252), itemsFill: RGBA(0x3B4252),
        pillFill: RGBA(0x434C5E), pillStroke: nil,
        text: RGBA(0xECEFF4), secondaryText: RGBA(0xD8DEE9, alpha: 0.7), accent: RGBA(0x88C0D0),
        panelFill: RGBA(0x2E3440), radius: 7
    )
    public static let catppuccin = Theme(
        id: "catppuccin", name: "Catppuccin",
        barFill: RGBA(0x1E1E2E), menusFill: RGBA(0x313244), itemsFill: RGBA(0x313244),
        pillFill: RGBA(0x45475A), pillStroke: nil,
        text: RGBA(0xCDD6F4), secondaryText: RGBA(0xA6ADC8), accent: RGBA(0xCBA6F7),
        panelFill: RGBA(0x1E1E2E), radius: 12
    )
    public static let gruvbox = Theme(
        id: "gruvbox", name: "Gruvbox",
        barFill: RGBA(0x282828), menusFill: RGBA(0x3C3836), itemsFill: RGBA(0x3C3836),
        pillFill: RGBA(0x504945), pillStroke: nil,
        text: RGBA(0xEBDBB2), secondaryText: RGBA(0xA89984), accent: RGBA(0xFABD2F),
        panelFill: RGBA(0x282828), radius: 4
    )
    public static let phosphor = Theme(
        id: "phosphor", name: "Phosphor",
        barFill: RGBA(0x050805), menusFill: nil, itemsFill: RGBA(0x33FF66, alpha: 0.10),
        pillFill: RGBA(0x0B1A0E), pillStroke: RGBA(0x33FF66, alpha: 0.55),
        text: RGBA(0x33FF66), secondaryText: RGBA(0x33FF66, alpha: 0.6), accent: RGBA(0x33FF66),
        panelFill: RGBA(0x050805), radius: 2
    )
    /// The bar turns black, the colour of the notch.
    public static let notch = Theme(
        id: "notch", name: "Notch",
        barFill: RGBA(0x000000), menusFill: nil, itemsFill: nil,
        pillFill: RGBA(0x000000), pillStroke: nil,
        text: RGBA(0xFFFFFF), secondaryText: RGBA(0x98989D), accent: RGBA(0x30D158),
        panelFill: RGBA(0x000000), radius: 12
    )

    public static let all: [Theme] = [.classic, .nord, .catppuccin, .gruvbox, .phosphor, .notch]

    public static func named(_ id: String?) -> Theme {
        all.first { $0.id == id } ?? .classic
    }

    /// True when the theme fills the bar with an opaque colour. The cover over the app menus
    /// is then plain bar; otherwise it is a pill like the status pill.
    public var opaqueBar: Bool { (barFill?.alpha ?? 0) >= 1 }

    /// Text on the accent colour: black or white, whichever reads better.
    public var onAccent: RGBA { accent.luminance > 0.55 ? RGBA(0x000000) : RGBA(0xFFFFFF) }
}
