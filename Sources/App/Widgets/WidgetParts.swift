// What the widgets' tiles and cards are drawn with, so that all of them look like one app's. Every size of a tile is as in one
// of 48 points; `TileLook` makes it fit.

import AppKit
import BarModel
import SwiftUI

extension Theme {
    /// What fills a meter, a chosen thing and a strong button, and the ink on it.
    var filling: LinearGradient {
        switch kit {
        case .liquid, .cut: pour
        case .standard: Neon.sweep(self)
        }
    }

    var onFilling: RGBA {
        switch kit {
        case .liquid, .cut: onLiquid
        case .standard: onGlow
        }
    }

    /// How round what lies on a card is, and how much room it leaves.
    var pool: (radius: CGFloat, padding: CGFloat, gap: CGFloat) {
        switch kit {
        case .liquid: (18, 12, 10)
        case .cut: cut?.hasCards == true ? (corner(20), 12, cut?.meter == .field ? 6 : 10) : (0, 0, 14)
        case .standard: (9, 10, 8)
        }
    }
}

/// Which degrees the person reads: System Settings › General › Language & Region, or else what the region uses.
enum Degrees {
    static let key = "degrees"
    /// Set for pictures, which are the same on every Mac.
    static var fixed: Bool?
    static var chosen: DegreeUnit { DegreeUnit(stored: UserDefaults.standard.string(forKey: key)) }
    static var areFahrenheit: Bool {
        fixed ?? chosen.isFahrenheit(system: UserDefaults.standard.string(forKey: "AppleTemperatureUnit").map { $0 == "Fahrenheit" } ?? (Locale.current.measurementSystem == .us))
    }

    /// "96°", or "96°F" with its letter.
    static func words(_ celsius: Double, letter: Bool) -> String {
        "\(WeatherWords.degrees(celsius, fahrenheit: areFahrenheit))\(letter ? areFahrenheit ? "F" : "C" : "")"
    }
}

// MARK: In a tile

struct TileSymbol: View {
    var name: String
    var look: TileLook

    var body: some View { Image(systemName: name).font(.system(size: look.size(20), weight: .semibold)).accessibilityHidden(true) }
}

/// A number, and what it counts under it: "12", "min".
struct TileWords: View {
    var large: String
    var small: String
    var look: TileLook

    var body: some View {
        VStack(spacing: 0) {
            // Dots don't give way as letters do: the tile is round, and has room for so many.
            Figure(text: large, size: Figure.size(large, look.size(17), in: look.size(36), look.theme), theme: look.theme).padding(.bottom, look.theme.cut?.meter == .dots ? look.size(3) : 0)
            Text(small).font(look.font(11, .medium)).foregroundStyle(Color(look.theme.secondaryText)).named(look.theme)
        }
        .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, look.size(3))
    }
}

/// A name, how much, and how far that goes. In a tile by itself it is larger than beside others.
struct TileFigure: View {
    var figure: WidgetFigure
    var alone = false
    var look: TileLook

    var body: some View {
        switch look.theme.cut?.meter {
        case .scale where figure.level != nil: dial
        case .dots where figure.level != nil: ring
        default: plain
        }
    }

    private var colour: RGBA { look.theme.level(figure.strain) ?? look.theme.liquid[0] }

    private var dial: some View {
        VStack(spacing: look.size(-1.5)) {
            HalfDial(level: figure.level ?? 0, colour: colour, theme: look.theme).frame(width: look.size(30), height: look.size(19))
            Text(figure.value).font(look.font(alone ? 13 : 12, .bold))
            name
        }
        .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, look.size(1))
    }

    private var ring: some View {
        VStack(spacing: look.size(1)) {
            if alone {
                // The tile is round, so its ring goes round all of it.
                ZStack {
                    DotRing(level: figure.level ?? 0, colour: colour, count: 24, theme: look.theme)
                    VStack(spacing: look.size(2)) {
                        Figure(text: figure.value.replacingOccurrences(of: "%", with: ""), size: look.size(12), theme: look.theme)
                        name
                    }
                    .padding(.horizontal, look.size(6))
                }
                .padding(look.size(2.5))
            } else { ZStack {
                DotRing(level: figure.level ?? 0, colour: colour, count: 18, theme: look.theme)
                Figure(text: figure.value.replacingOccurrences(of: "%", with: ""), size: look.size(10), theme: look.theme).lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, look.size(4))
            }
            .frame(width: look.size(30), height: look.size(30))
            name }
        }
        .lineLimit(1).minimumScaleFactor(0.6)
    }

    private var plain: some View {
        VStack(spacing: look.size(alone ? 1 : 1.5)) {
            if !alone { name }
            Figure(text: figure.value, size: look.size(alone ? 16 : 14), theme: look.theme)
            if alone { name }
            if let level = figure.level {
                CardMeter(level: level, strain: figure.strain, height: look.size(3.5), theme: look.theme).frame(width: look.size(30)).padding(.top, look.size(1))
            }
        }
        .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, look.size(alone ? 3 : 1))
    }

    private var name: some View { Text(look.theme.cut?.meter == .scale || look.theme.cut?.meter == .dots ? figure.short ?? figure.name : figure.name).font(look.font(alone && look.theme.cut?.meter != .dots ? 10.5 : 9.5, .semibold)).foregroundStyle(Color(look.theme.secondaryText)).named(look.theme) }
}

/// How far something goes, upright.
struct TileColumn: View {
    var level: Double
    var colour: RGBA
    var width: CGFloat
    var height: CGFloat
    var theme: Theme

    var body: some View {
        if theme.cut != nil { CutMeter(level: level, theme: theme, colour: colour, upright: true).frame(width: width, height: height) } else {
            Capsule().fill(Color(theme.text).opacity(0.14)).frame(width: width, height: height)
                .overlay(alignment: .bottom) { Capsule().fill(Color(colour)).frame(height: max(height * min(level, 1), width)) }
        }
    }
}

/// How much of something is used, 0 to 1, round a symbol.
struct TileRing: View {
    var level: Double
    var symbol: String
    /// Across, in a tile of 48.
    var size: CGFloat = 34
    var look: TileLook

    var body: some View {
        let line = StrokeStyle(lineWidth: look.size(size / 8.5), lineCap: .round)
        ZStack {
            if look.theme.cut?.meter == .dots { DotRing(level: level, colour: look.theme.liquid[0], count: 18, theme: look.theme).padding(-look.size(size / 17)) } else {
                Circle().stroke(Color(look.theme.text).opacity(0.18), style: line)
                Circle().trim(from: 0, to: min(max(level, 0), 1)).stroke(look.theme.filling, style: line).rotationEffect(.degrees(-90))
            }
            Image(systemName: symbol).font(.system(size: look.size(size * 0.38), weight: .semibold))
        }
        .padding(look.size(size / 17)).frame(width: look.size(size), height: look.size(size))
        .accessibilityHidden(true)
    }
}

/// An open tile: a mark, and two lines beside it.
struct TileLine<Mark: View>: View {
    var title: String
    var line: String
    var look: TileLook
    @ViewBuilder var mark: Mark

    var body: some View {
        HStack(spacing: look.size(8)) {
            mark
            VStack(alignment: .leading, spacing: look.size(1)) {
                Text(title).font(look.font(13, .bold))
                Text(line).font(look.font(11, .medium)).foregroundStyle(Color(look.theme.secondaryText))
            }
            .lineLimit(1).minimumScaleFactor(look.theme.cut == nil ? 1 : 0.75).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, look.size(look.theme.cut == nil ? 9 : 7))
    }

    /// How wide the tile has to be for its words, up to 170. For `Widget.live`.
    static func width(_ title: String, _ line: String, mark: CGFloat, _ theme: Theme) -> CGFloat {
        // The first is bold, which is wider than what is measured.
        min((max(theme.width(of: title, 13) * 1.08, theme.width(of: line, 11)) + mark + 28).rounded(.up), 170)
    }
}

// MARK: On a card

/// A card's first line: what it is, and a word on the right.
struct CardTitle<Trailing: View>: View {
    var text: String
    /// The word on the right is somebody's name for something, which keeps its case.
    var isName = false
    var theme: Theme
    @ViewBuilder var trailing: Trailing

    var body: some View {
        if theme.cut != nil { CutHeading(text: text, isName: isName, theme: theme) { trailing }.padding(.bottom, theme.cut?.heading == .band ? 4 : 0) } else { drawn }
    }

    private var drawn: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(text).font(theme.font(17, .bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing.font(theme.font(12.5, .medium, digits: true)).foregroundStyle(Color(theme.secondaryText)).lineLimit(1)
        }
        .frame(minHeight: 24)
    }
}

extension CardTitle where Trailing == Text {
    init(_ text: String, note: String = "", isName: Bool = false, theme: Theme) { self.init(text: text, isName: isName, theme: theme) { Text(note) } }
}

/// What belongs together on a card lies on one of these.
struct CardPool<Content: View>: View {
    var theme: Theme
    var spacing: CGFloat = 8
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(theme.pool.padding).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, theme.cut.map { $0.meter == .scale || $0.meter == .rule } == true ? 10 : 0)
            .background(CardGround(theme: theme, radius: theme.pool.radius))
    }
}

/// How full something is, 0 to 1.
struct CardMeter: View {
    var level: Double
    /// How far that is from good, 0 to 1; nil for what is neither good nor bad.
    var strain: Double?
    var height: CGFloat = 6
    var theme: Theme

    var body: some View {
        if theme.cut != nil { CutMeter(level: level, theme: theme, colour: theme.level(strain)).frame(height: max(height, theme.cut?.meter == .cells ? 8 : height)) } else { drawn }
    }

    private var drawn: some View {
        GeometryReader { proxy in
            Capsule().fill(Color(theme.text).opacity(0.18)).overlay(alignment: .leading) {
                if level > 0 { (theme.pour(strain) ?? theme.filling).mask(alignment: .leading) { Capsule().frame(width: max(proxy.size.width * min(level, 1), height)) } }
            }
        }
        .frame(height: height).accessibilityHidden(true)
    }
}

/// A figure with its name over it, and how far it goes under it.
struct CardFigure: View {
    var symbol: String
    var title: String
    var value: String
    var note = ""
    var level: Double?
    var strain: Double?
    var theme: Theme

    var body: some View {
        CardPool(theme: theme, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).frame(width: 15)
                Text(title).font(theme.font(12, .semibold)).named(theme)
            }
            .foregroundStyle(Color(theme.secondaryText))
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Figure(text: value, size: 18, theme: theme).fixedSize()
                Spacer(minLength: 0)
                Text(note).font(theme.font(11.5, .medium, digits: true)).foregroundStyle(Color(theme.secondaryText))
            }
            if let level { CardMeter(level: level, strain: strain, theme: theme) }
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
    }
}

/// A button on a card. `strong`: what the card is there for; one of them at most.
struct CardButton: View {
    var title: String
    var symbol: String?
    var strong = false
    var wide = false
    var theme: Theme
    var action: () -> Void

    var body: some View {
        switch theme.kit {
        case .liquid, .cut: LiquidButton(title: title, symbol: symbol, height: 34, full: strong, wide: wide, theme: theme, action: action)
        case .standard:
            Button(action: action) {
                HStack(spacing: 5) {
                    if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)) }
                    Text(title).font(theme.font(12, .semibold)).lineLimit(1)
                }
                .foregroundStyle(Color(strong ? theme.onGlow : theme.text))
                .padding(.horizontal, 11).frame(maxWidth: wide ? .infinity : nil).frame(height: 27)
                .background { if strong { RoundedRectangle(cornerRadius: 7).fill(Neon.sweep(theme)) } else { RoundedRectangle(cornerRadius: 7).fill(Color(theme.text).opacity(0.08)) } }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// A round button with only a symbol. `name` is for VoiceOver and the pointer.
struct CardIcon: View {
    var symbol: String
    var name: String
    var size: CGFloat = 28
    var filled = false
    var theme: Theme
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.43, weight: .semibold)).foregroundStyle(Color(filled ? theme.onFilling : theme.text))
                .frame(width: size, height: size)
                .background {
                    if theme.cut != nil { if theme.cut?.hasCards == true || filled { Ground(theme: theme, shape: theme.disc, fill: filled ? theme.liquid[0] : theme.soft) } else { theme.disc.fill(Color(theme.panelFill)) } }
                    else if filled { Circle().fill(theme.filling) } else { Circle().fill(Color(theme.text).opacity(0.1)) }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain).help(name).accessibilityLabel(name)
    }
}

/// Why there is nothing, or what is missing.
struct CardNote: View {
    var symbol: String
    var text: String
    var theme: Theme

    var body: some View { PanelNote(symbol: symbol, text: text, theme: theme) }
}

/// Something is missing that the person can give: a permission, an app that isn't open. Only its button asks for it.
struct CardAsk: View {
    var symbol: String
    var title: String
    var text: String
    var button: String
    var theme: Theme
    var action: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 26, weight: .semibold)).foregroundStyle(theme.filling).frame(height: 34)
            Text(title).font(theme.font(15, .bold))
            Text(text).font(theme.font(12.5, .medium)).foregroundStyle(Color(theme.secondaryText)).fixedSize(horizontal: false, vertical: true)
            CardButton(title: button, strong: true, theme: theme, action: action).padding(.top, 2)
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 12)
    }
}

/// A line to type in. The card must say `cardTakesKeys`.
struct CardField: View {
    var prompt: String
    @Binding var text: String
    var symbol: String?
    var theme: Theme
    var done: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(theme.secondaryText)) }
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Color(theme.secondaryText))).textFieldStyle(.plain).font(theme.font(13, .medium)).onSubmit(done)
        }
        .padding(.horizontal, 12).frame(height: 34)
        .background { if let cut = theme.cut { if cut.hasCards { Ground(theme: theme, shape: theme.tablet, fill: theme.soft) } else { theme.block(8).strokeBorder(Color(theme.hair), lineWidth: 1) } } else { theme.block(theme.kit == .liquid ? 17 : 8).fill(theme.tray) } }
        .accessibilityLabel(prompt)
    }
}

/// How something went over the last while, filled down to its foot. As high as its frame.
struct CardGraph: View {
    var points: [(time: Date, value: Double)]
    /// The top of the scale; nil fits it to the values.
    var top: Double?
    var span: TimeInterval
    /// Which of its values are good and which are bad, if they are.
    var scale: LevelScale?
    var theme: Theme
    @Environment(\.moment) private var moment

    var body: some View {
        switch theme.kit {
        case .liquid, .cut:
            // It holds its first value back to the left edge, which would be a past nobody read.
            let read = points.first.map { min(max((moment ?? Date()).timeIntervalSince($0.time) / span, 0), 1) } ?? 0
            LiquidPast(points: points, top: top, span: span, columns: 60, scale: scale, theme: theme)
                .mask { Rectangle().scaleEffect(x: read, anchor: .trailing) }
        case .standard: HistoryCurve(points: points, top: top, span: span, color: theme.glow[0], scale: scale, theme: theme)
        }
    }
}
