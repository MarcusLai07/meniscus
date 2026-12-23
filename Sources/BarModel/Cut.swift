// The six styles that share one kit (docs/THEMES.md): each is described here by its typeface, its corners, its lines and what it
// measures with, and `App/CutParts.swift` draws what this says.

import Foundation
import CoreGraphics

public struct Cut: Hashable, Sendable {
    /// How high Instrument's ruler of the day is, at the bar's foot.
    public static let ruler: CGFloat = 4

    /// How much of the day is gone by its clock, 0 to 1: noon is always the middle, also on a day of 23 or 25 hours.
    public static func gone(_ date: Date, _ calendar: Calendar = .current) -> Double {
        let time = calendar.dateComponents([.hour, .minute], from: date)
        return (Double(time.hour ?? 0) + Double(time.minute ?? 0) / 60) / 24
    }

    /// Values from left to right, read in `count` columns of the same width.
    public static func columns(_ values: [Double], _ count: Int) -> [Double] {
        guard let last = values.last, count > 0 else { return [] }
        return (0 ..< count).map { column in
            let x = (Double(column) + 0.5) / Double(count) * Double(values.count - 1), one = Int(x)
            return one + 1 < values.count ? values[one] + (values[one + 1] - values[one]) * (x - Double(one)) : last
        }
    }

    /// Temperatures as heights, from a third to nearly all of the way up. Four degrees fill that at least, or an even day would look wild.
    public static func hills(_ degrees: [Double]) -> [Double] {
        let low = degrees.min() ?? 0, span = max((degrees.max() ?? 0) - low, 4)
        return degrees.map { 0.35 + 0.6 * ($0 - low) / span }
    }

    /// Apple's own, all of them.
    public enum Face: Sendable { case mono, condensed, compressed, expanded, serif }

    /// What shows how much there is of something.
    public enum Meter: Sendable {
        /// A row of small blocks.
        case cells
        /// A scale with a needle.
        case scale
        case dots
        /// A field of colour.
        case field
        /// Thick, with an outline.
        case bar
        /// A thin line and a thick one on it.
        case rule
    }

    /// How a panel is named.
    public enum Heading: Sendable {
        /// Set into the line round the panel.
        case inLine
        /// Small capitals.
        case engraved
        /// On a field of colour across the panel.
        case band
        /// On a tab that sticks out of the panel's top.
        case tab
        /// Under a double rule.
        case ruled
    }

    /// Which of the palette's colours fills a meter, a chosen thing and a strong button.
    public enum Paint: Hashable, Sendable {
        case accent, text
        case glow(Int)
    }

    public var face: Face
    /// How much larger or smaller its words are drawn than SF's, so that they take as much room.
    public var scale: CGFloat
    /// The bar is one strip, and no pieces with the desktop between them.
    public var isStrip: Bool
    /// The corners of a button, of what lies on a panel, and of a panel. Nil: as round as it gets.
    public var control: CGFloat?, card: CGFloat, panel: CGFloat
    /// How thick the line round a piece, a card and a button is, and how far their shadow falls.
    public var line: CGFloat, shadow: CGFloat
    public var meter: Meter
    public var heading: Heading
    public var paint: Paint
    /// What lies on a panel has a ground of its own.
    public var hasCards: Bool
}

extension BarStyle {
    /// Nil for Liquid and Classic, which have kits of their own.
    public var cut: Cut? {
        switch self {
        case .liquid, .classic: nil
        case .console: Cut(face: .mono, scale: 0.92, isStrip: true, control: 0, card: 0, panel: 0, line: 0, shadow: 0, meter: .cells, heading: .inLine, paint: .accent, hasCards: false)
        case .instrument: Cut(face: .condensed, scale: 1.1, isStrip: true, control: 6, card: 6, panel: 12, line: 0, shadow: 0, meter: .scale, heading: .engraved, paint: .accent, hasCards: false)
        case .matrix: Cut(face: .mono, scale: 0.92, isStrip: false, control: nil, card: 20, panel: 30, line: 0, shadow: 0, meter: .dots, heading: .engraved, paint: .text, hasCards: true)
        case .blocks: Cut(face: .compressed, scale: 1.34, isStrip: true, control: 0, card: 0, panel: 0, line: 0, shadow: 0, meter: .field, heading: .band, paint: .glow(1), hasCards: true)
        case .sticker: Cut(face: .expanded, scale: 0.88, isStrip: false, control: 8, card: 10, panel: 14, line: 1.5, shadow: 2, meter: .bar, heading: .tab, paint: .glow(2), hasCards: true)
        case .broadsheet: Cut(face: .serif, scale: 1.04, isStrip: true, control: 0, card: 0, panel: 0, line: 0, shadow: 0, meter: .rule, heading: .ruled, paint: .text, hasCards: false)
        }
    }
}

extension Theme {
    public var cut: Cut? { style.cut }

    /// What a cut style fills with: its paint, lightened until the ink on it reads.
    func paint(_ cut: Cut) -> RGBA {
        let colour = switch cut.paint {
        case .accent: accent
        case .text: text
        case let .glow(index): glow[index % glow.count]
        }
        return Self.readable(colour)
    }

    /// As near to `colour` as black or white reads on it.
    static func readable(_ colour: RGBA) -> RGBA {
        stride(from: 0, through: 1, by: 0.05).lazy.map { colour.mixed(with: RGBA(0xFFFFFF), $0) }.first { RGBA.ink(on: [$0]).contrast(with: $0) >= 4.51 } ?? colour
    }

    /// The palette's three glows as grounds for words, each with the ink that reads on it.
    public var fields: [(fill: RGBA, ink: RGBA)] { glow.map { Self.readable($0) }.map { ($0, .ink(on: [$0])) } }

    /// The theme for what lies on one of them.
    public func onField(_ index: Int) -> Theme {
        let field = fields[index % fields.count]
        var theme = self
        (theme.panelFill, theme.pillFill, theme.text) = (field.fill, field.fill, field.ink)
        // As faint as it can be and still read.
        theme.secondaryText = stride(from: 0.4, through: 0, by: -0.05).lazy.map { field.ink.mixed(with: field.fill, $0) }.first { $0.contrast(with: field.fill) >= 4.5 } ?? field.ink
        (theme.accent, theme.glow) = (field.ink, Array(repeating: field.ink, count: 3))
        return theme
    }

    /// Which of them a panel with this name has: always the same one.
    public static func field(of name: String) -> Int { name.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 3 }

    /// `colour` for words on the panel: as near to it as reads there.
    public func legible(_ colour: RGBA) -> RGBA {
        stride(from: 0, through: 1, by: 0.05).lazy.map { colour.mixed(with: self.text, $0) }.first { $0.contrast(with: self.panelFill) >= 4.5 } ?? text
    }

    /// The line round a cut style's pieces, where it has one: darker than anything on them, or light on a palette that is black itself.
    public var outline: RGBA { panelFill.contrast(with: RGBA(0x000000)) < 1.25 ? text : panelFill.mixed(with: RGBA(0x000000), 0.75) }

    /// A thin line on the panel.
    public var hair: RGBA { panelFill.mixed(with: text, 0.3) }
}

/// Figures of five by seven dots.
public enum DotFigures {
    /// Seven rows from the top, five bits each, the leftmost the highest.
    static let rows: [Character: [UInt8]] = [
        "0": [0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E], "1": [0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E], "2": [0x0E, 0x11, 0x01, 0x02, 0x04, 0x08, 0x1F],
        "3": [0x1F, 0x02, 0x04, 0x02, 0x01, 0x11, 0x0E], "4": [0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02], "5": [0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E],
        "6": [0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E], "7": [0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08], "8": [0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E],
        "9": [0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C], ":": [0x00, 0x04, 0x00, 0x00, 0x00, 0x04, 0x00], "%": [0x18, 0x19, 0x02, 0x04, 0x08, 0x13, 0x03],
        ".": [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x04], "°": [0x0C, 0x12, 0x12, 0x0C, 0x00, 0x00, 0x00], "-": [0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00],
        "–": [0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00], "/": [0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x00],
    ]

    /// What is lit, in steps from the top left; the columns that belong to a figure, and not to the room between two; and how wide it is.
    public struct Drawn: Sendable {
        public var lit: [(x: Int, y: Int)] = [], columns: [Int] = []
        public var width: Int { (columns.last ?? -1) + 1 }
    }

    /// As much of `text` as there are figures for, and the rest, as in 58° and C. The first is empty where it doesn't begin with one.
    public static func split(_ text: String) -> (figures: String, rest: String) {
        let figures = text.prefix { rows[$0] != nil }
        return figures.contains(where: \.isNumber) || figures == text ? (String(figures), text.dropFirst(figures.count).trimmingCharacters(in: .whitespaces)) : ("", text)
    }

    /// Nil for a text with something in it that has no figure.
    public static func dots(_ text: String) -> Drawn? {
        var drawn = Drawn(), x = 0
        for figure in text {
            guard let rows = rows[figure] else { return nil }
            // What is narrower takes only the columns it has.
            let all = rows.reduce(0, |), columns = figure.isNumber ? Array(0 ..< 5) : (0 ..< 5).filter { all >> (4 - $0) & 1 == 1 }
            for (place, column) in columns.enumerated() {
                drawn.columns.append(x + place)
                for (y, row) in rows.enumerated() where row >> (4 - column) & 1 == 1 { drawn.lit.append((x + place, y)) }
            }
            x += columns.count + 1
        }
        return drawn.columns.isEmpty ? nil : drawn
    }
}

extension Past {
    /// How high it stood in each of `count` columns of the same width, and whether anybody measured that. Empty when nothing is known.
    public func columns(_ count: Int) -> [(height: Double, known: Bool)] {
        guard !stretches.isEmpty, count > 0 else { return [] }
        return (0 ..< count).map { column in
            let x = (Double(column) + 0.5) / Double(count)
            guard let stretch = stretches.first(where: { ($0.points.last?.x ?? 0) >= x }) ?? stretches.last, let first = stretch.points.first else { return (0, false) }
            guard let next = stretch.points.firstIndex(where: { $0.x >= x }), next > 0 else { return (x <= first.x ? first.y : stretch.points[stretch.points.count - 1].y, stretch.known) }
            let one = stretch.points[next - 1], two = stretch.points[next], part = two.x > one.x ? (x - one.x) / (two.x - one.x) : 1
            return (one.y + (two.y - one.y) * part, stretch.known)
        }
    }
}
