// The clocks of the panel under the time: an analog and a digital one that belong together, in a few
// looks. Both are drawn in the theme's colours, once a second.

import AppKit
import BarModel
import SwiftUI

enum ClockFace: String, CaseIterable, Identifiable {
    case liquid, neon, classic, minimal, orbit, flip, retro

    var id: String { rawValue }
    var name: String { rawValue.capitalized }
    /// The first is the style's own, and called as it is.
    func name(in theme: Theme) -> String { self == .liquid ? theme.cut == nil ? name : theme.style.name : name }
    var next: ClockFace { Self.allCases[(Self.allCases.firstIndex(of: self)! + 1) % Self.allCases.count] }
}

struct ClockRow: View {
    var theme: Theme
    var face: ClockFace
    @Environment(\.moment) private var moment

    var body: some View {
        // Once a second: a hand that glides took a fifth of a processor core. Liquid lies still for a minute.
        TimelineView(.periodic(from: Date(timeIntervalSince1970: 0), by: face == .liquid ? 60 : 1)) { context in
            let now = moment ?? context.date
            if theme.cut != nil, face == .liquid { CutClock(theme: theme, date: now) } else {
                HStack(spacing: 16) {
                    AnalogClock(theme: theme, face: face, date: now).frame(width: 108, height: 108).accessibilityHidden(true)
                    DigitalClock(theme: theme, face: face, date: now)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: Digital

struct DigitalClock: View {
    var theme: Theme
    var face: ClockFace
    var date: Date

    var body: some View {
        let seconds = Calendar.current.component(.second, from: date), words = ClockWords.now
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .lastTextBaseline, spacing: 5) {
                figures(words.figures.string(from: date).trimmingCharacters(in: .whitespaces))
                VStack(alignment: .leading, spacing: 0) {
                    if words.halves { Text(words.half.string(from: date)).font(.system(size: size(10), weight: theme.stepped(.bold))) }
                    if face != .minimal, face != .liquid {
                        Text(String(format: "%02d", seconds)).font(.system(size: size(14), weight: theme.stepped(.medium), design: face == .retro ? .monospaced : .rounded).monospacedDigit())
                            .contentTransition(.numericText(value: Double(seconds)))
                    }
                }
                .foregroundStyle(Color(theme.secondaryText))
            }
            .lineLimit(1)
            Text(date.formatted(.dateTime.weekday(.wide)))
                .font(.system(size: size(face == .liquid ? 17 : 13), weight: face == .liquid ? heavy : theme.stepped(.semibold), design: design))
            Text(date.formatted(.dateTime.day().month(.wide)))
                .font(.system(size: size(face == .liquid ? 13.5 : 12), weight: face == .liquid ? even : theme.stepped(.regular), design: design))
                .foregroundStyle(Color(theme.secondaryText))
        }
        .animation(Motion.isReduced ? nil : .easeOut(duration: 0.2), value: seconds)
        .fixedSize()
    }

    private func size(_ drawn: CGFloat) -> CGFloat { theme.textLook.size(drawn) }
    /// For figures that are drawn rather than written.
    private var scale: CGFloat { size(38) / 38 }
    /// The liquid face's own. Only Liquid makes them lighter than they were drawn.
    private var heavy: Font.Weight { theme.kit == .liquid ? theme.textLook.isBold ? .heavy : .semibold : theme.stepped(.heavy) }
    private var even: Font.Weight { theme.kit == .liquid ? theme.textLook.isBold ? .semibold : .regular : theme.stepped(.semibold) }

    private var design: Font.Design {
        switch face {
        case .classic: .serif
        case .retro: .monospaced
        case .liquid: .rounded
        default: .default
        }
    }

    @ViewBuilder private func figures(_ text: String) -> some View {
        switch face {
        case .liquid:
            Text(text).font(.system(size: size(ClockWords.now.halves ? 46 : 54), weight: heavy, design: .rounded).monospacedDigit()).tracking(-1.5)
        case .neon, .orbit:
            Text(text).font(.system(size: size(38), weight: theme.stepped(.semibold), design: .rounded).monospacedDigit())
                .foregroundStyle(Neon.sweep(theme))
                .shadow(color: Color(theme.glow[1]).opacity(face == .neon ? 0.75 : 0), radius: 8)
        case .classic:
            Text(text).font(.system(size: size(38), weight: theme.stepped(.regular), design: .serif).monospacedDigit())
        case .minimal:
            Text(text).font(.system(size: size(42), weight: theme.stepped(.thin)).monospacedDigit())
        case .flip:
            HStack(spacing: 3) { ForEach(Array(text.enumerated()), id: \.offset) { _, figure in card(figure) } }
                .padding(.bottom, 4)
        case .retro:
            Segments(text: text, color: Color(theme.glow[1]), unlit: Color(theme.text).opacity(0.07), scale: scale).padding(.bottom, 5)
        }
    }

    @ViewBuilder private func card(_ figure: Character) -> some View {
        if figure.isNumber {
            Text(String(figure)).font(.system(size: 30 * scale, weight: theme.stepped(.bold), design: .rounded).monospacedDigit())
                .frame(width: 25 * scale, height: 38 * scale)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color(theme.panelFill.mixed(with: theme.text, 0.14))))
                .overlay(Rectangle().fill(Color(theme.panelFill)).frame(height: 1.5))
                .contentTransition(.numericText())
        } else {
            VStack(spacing: 8) { ForEach(0 ..< 2, id: \.self) { _ in Circle().fill(Color(theme.accent)).frame(width: 4, height: 4) } }.padding(.horizontal, 2)
        }
    }
}

/// Figures of seven bars, like a bedside clock's.
struct Segments: View {
    static let digit = CGSize(width: 21, height: 36), colon: CGFloat = 8, gap: CGFloat = 5

    var text: String
    var color: Color
    var unlit: Color
    var scale: CGFloat = 1

    /// The bars of each figure: top, upper left, upper right, middle, lower left, lower right, bottom.
    private static let bars: [Character: [Int]] = [
        "0": [0, 1, 2, 4, 5, 6], "1": [2, 5], "2": [0, 2, 3, 4, 6], "3": [0, 2, 3, 5, 6], "4": [1, 2, 3, 5],
        "5": [0, 1, 3, 5, 6], "6": [0, 1, 3, 4, 5, 6], "7": [0, 2, 5], "8": [0, 1, 2, 3, 4, 5, 6], "9": [0, 1, 2, 3, 5, 6],
    ]

    var body: some View {
        let widths: [CGFloat] = text.map { $0.isNumber ? Self.digit.width : Self.colon }
        Canvas { context, _ in
            context.scaleBy(x: scale, y: scale)
            var lit = context
            lit.addFilter(.shadow(color: color.opacity(0.8), radius: 4))
            var x: CGFloat = 2
            for (figure, width) in zip(text, widths) {
                if let on = Self.bars[figure] {
                    for bar in 0 ..< 7 {
                        (on.contains(bar) ? lit : context).stroke(Self.path(bar, at: x), with: .color(on.contains(bar) ? color : unlit), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    }
                } else {
                    for part: CGFloat in [0.33, 0.67] {
                        let left: CGFloat = x + width / 2 - 2, top: CGFloat = 2 + Self.digit.height * part - 2
                        lit.fill(Path(ellipseIn: CGRect(x: left, y: top, width: 4, height: 4)), with: .color(color))
                    }
                }
                x += width + Self.gap
            }
        }
        .frame(width: (widths.reduce(0, +) + Self.gap * CGFloat(max(text.count - 1, 0)) + 4) * scale, height: (Self.digit.height + 4) * scale)
        .alignmentGuide(.lastTextBaseline) { $0[.bottom] - 2 }
        .accessibilityElement()
        .accessibilityLabel(text)
    }

    private static func path(_ bar: Int, at left: CGFloat) -> Path {
        let right = left + digit.width - 2, x = left + 2, top: CGFloat = 4, middle = 2 + digit.height / 2, bottom = digit.height, cut: CGFloat = 2.8
        func line(_ a: CGPoint, _ b: CGPoint) -> Path { Path { $0.move(to: a); $0.addLine(to: b) } }
        switch bar {
        case 0, 3, 6:
            let y = bar == 0 ? top : bar == 3 ? middle : bottom
            return line(CGPoint(x: x + cut, y: y), CGPoint(x: right - cut, y: y))
        default:
            let side = bar == 1 || bar == 4 ? x : right, upper = bar < 3
            return line(CGPoint(x: side, y: (upper ? top : middle) + cut), CGPoint(x: side, y: (upper ? middle : bottom) - cut))
        }
    }
}

// MARK: Analog

struct AnalogClock: View {
    var theme: Theme
    var face: ClockFace
    var date: Date

    var body: some View {
        let parts = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
        let second = Double(parts.second ?? 0) / 60
        let minute = (Double(parts.minute ?? 0) + second) / 60
        let hour = (Double((parts.hour ?? 0) % 12) + minute) / 12, day = (Double(parts.hour ?? 0) + minute) / 24
        Canvas { context, size in
            var dial = Dial(context: context, theme: theme, middle: CGPoint(x: size.width / 2, y: size.height / 2),
                            radius: min(size.width, size.height) / 2 * 0.87, hour: hour, minute: minute, second: second, day: day)
            switch face {
            case .liquid: if theme.cut == nil { dial.liquid() } else { dial.gauge() }
            case .neon: dial.neon()
            case .classic: dial.classic()
            case .minimal: dial.minimal()
            case .orbit: dial.orbit()
            case .flip: dial.disc()
            case .retro: dial.retro()
            }
        }
    }
}

/// Draws a dial of any size. Turns go from 0 at twelve o'clock to 1 all the way round.
private struct Dial {
    var context: GraphicsContext
    var theme: Theme
    var middle: CGPoint
    var radius: CGFloat
    var hour: Double, minute: Double, second: Double
    /// How much of the day is gone.
    var day: Double

    /// Sizes below are for a dial 94 points wide.
    private var unit: CGFloat { radius / 47 }
    private var glow: [Color] { theme.glow.map { Color($0) } }
    private var text: Color { Color(theme.text) }
    private var faint: Color { Color(theme.text).opacity(0.12) }

    private func point(_ turn: Double, _ length: CGFloat) -> CGPoint {
        CGPoint(x: middle.x + CGFloat(sin(turn * 2 * .pi)) * length, y: middle.y - CGFloat(cos(turn * 2 * .pi)) * length)
    }

    private func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
    }

    private func dot(_ center: CGPoint, _ size: CGFloat, _ color: Color) { context.fill(circle(center, size * unit), with: .color(color)) }

    private func lit(_ color: Color, _ size: CGFloat) -> GraphicsContext {
        var copy = context
        copy.addFilter(.shadow(color: color, radius: size * unit))
        return copy
    }

    private func ring(_ length: CGFloat, _ width: CGFloat, _ color: Color) {
        context.stroke(circle(middle, length), with: .color(color), lineWidth: width * unit)
    }

    private func arc(_ turn: Double, _ length: CGFloat, _ width: CGFloat, _ shading: GraphicsContext.Shading, halo: Color? = nil) {
        guard turn > 0 else { return }
        var path = Path()
        path.addArc(center: middle, radius: length, startAngle: .degrees(-90), endAngle: .degrees(-90 + turn * 360), clockwise: false)
        (halo.map { lit($0, 5) } ?? context).stroke(path, with: shading, style: StrokeStyle(lineWidth: width * unit, lineCap: .round))
    }

    private func ticks(_ count: Int, from: CGFloat, to: CGFloat, _ width: CGFloat, _ color: Color, skipping every: Int? = nil) {
        for tick in 0 ..< count where every.map({ tick % $0 != 0 }) ?? true {
            let turn = Double(tick) / Double(count)
            context.stroke(Path { $0.move(to: point(turn, radius - from * unit)); $0.addLine(to: point(turn, radius - to * unit)) },
                           with: .color(color), style: StrokeStyle(lineWidth: width * unit, lineCap: .round))
        }
    }

    private func hand(_ turn: Double, _ length: CGFloat, _ width: CGFloat, _ color: Color, halo: Color? = nil, back: CGFloat = 0) {
        let path = Path { $0.move(to: point(turn + 0.5, back * unit)); $0.addLine(to: point(turn, radius * length)) }
        (halo.map { lit($0, 4) } ?? context).stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width * unit, lineCap: .round))
    }

    private var sweep: GraphicsContext.Shading { .conicGradient(Gradient(colors: glow + [glow[0]]), center: middle, angle: .degrees(-90)) }

    // MARK: The faces

    /// A vessel that is as full as the day is gone. No second hand: it lies still.
    mutating func liquid() {
        radius /= 0.87
        let rim = circle(middle, radius), box = CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius)
        let surface = Level(level: day, climb: 6 * unit).path(in: box), all = context
        func marks(_ color: Color) {
            ticks(12, from: 6, to: 9, 1.8, color.opacity(0.5), skipping: 3)
            ticks(4, from: 6, to: 11, 1.8, color.opacity(0.9))
            hand(hour, 0.45, 5.2, color)
            hand(minute, 0.67, 4, color)
            dot(middle, 4, color)
        }
        context.fill(rim, with: .color(faint))
        marks(text)
        context.clip(to: rim)
        context.clip(to: surface)
        context.fill(rim, with: .linearGradient(Gradient(colors: theme.liquid.map { Color($0) }), startPoint: CGPoint(x: box.minX, y: 0), endPoint: CGPoint(x: box.maxX, y: 0)))
        marks(Color(theme.onLiquid))
        context = all
        context.stroke(circle(middle, radius - 0.5), with: .color(text.opacity(0.2)), lineWidth: 1)
    }

    /// A cut style's own: marks and two hands. It lies still for a minute, as Liquid's does.
    mutating func gauge() {
        radius /= 0.87
        ticks(60, from: 1, to: 5, 1, Color(theme.hair), skipping: 5)
        ticks(12, from: 1, to: 9, 2, text)
        if radius > 40 {
            for number in [3, 6, 9, 12] { context.draw(Text("\(number)").font(theme.font(11 * unit, .semibold)).foregroundColor(text), at: point(Double(number) / 12, radius - 17 * unit)) }
        }
        hand(hour, 0.44, 4, text)
        hand(minute, 0.72, 2.6, text)
        dot(middle, 4, Color(theme.link))
    }

    /// A ring that fills as the minute passes.
    mutating func neon() {
        context.fill(circle(middle, radius), with: .radialGradient(Gradient(colors: [glow[1].opacity(0.22), glow[1].opacity(0.02)]), center: middle, startRadius: 0, endRadius: radius))
        ring(radius, 3, faint)
        arc(second, radius, 3, sweep, halo: glow[1].opacity(0.9))
        ticks(12, from: 6, to: 9, 1.2, Color(theme.secondaryText), skipping: 3)
        ticks(4, from: 6, to: 12, 2, text)
        hand(hour, 0.48, 4, text, halo: glow[0].opacity(0.8))
        hand(minute, 0.7, 3, text, halo: glow[1].opacity(0.8))
        hand(second, 0.78, 1.5, glow[2], halo: glow[2], back: 9)
        dot(middle, 3, glow[2])
    }

    /// All twelve numbers, and a hand for the seconds.
    mutating func classic() {
        ring(radius, 1.5, text.opacity(0.5))
        ticks(60, from: 3, to: 5, 0.7, Color(theme.secondaryText), skipping: 5)
        ticks(12, from: 3, to: 7, 1.4, text)
        for number in 1 ... 12 {
            context.draw(Text("\(number)").font(.system(size: 9.5 * unit, weight: theme.stepped(.medium), design: .serif)).foregroundColor(text), at: point(Double(number) / 12, radius - 13.5 * unit))
        }
        hand(hour, 0.46, 3.4, text)
        hand(minute, 0.72, 2.2, text)
        hand(second, 0.8, 1, Color(theme.accent), back: 10)
        dot(middle, 2.6, Color(theme.accent))
    }

    /// Two hands, and the second going round as a dot.
    mutating func minimal() {
        ring(radius, 1, faint)
        hand(hour, 0.5, 3, text)
        hand(minute, 0.82, 1.6, text)
        dot(middle, 2.4, text)
        dot(point(second, radius), 3, Color(theme.accent))
    }

    /// No hands: three rings for the hours, the minutes and the seconds.
    mutating func orbit() {
        for (index, turn) in [second, minute, hour].enumerated() {
            let length = radius - CGFloat(index) * 12 * unit, color = glow[2 - index]
            ring(length, 7, color.opacity(0.16))
            arc(turn, length, 7, .color(color))
            dot(point(turn, length), 2, Color(theme.panelFill))
        }
    }

    /// A full disc with the hands cut in its own colour.
    mutating func disc() {
        context.fill(circle(middle, radius), with: .color(Color(theme.panelFill.mixed(with: theme.text, 0.14))))
        for quarter in 0 ..< 4 { dot(point(Double(quarter) / 4, radius - 8 * unit), 1.8, Color(theme.secondaryText)) }
        hand(hour, 0.46, 6, text)
        hand(minute, 0.7, 6, Color(theme.accent))
        hand(second, 0.76, 1.2, Color(theme.secondaryText), back: 8)
        dot(middle, 5, text)
        dot(middle, 2, Color(theme.panelFill))
    }

    /// Sixty lamps that light up one a second, with the hours marked inside them.
    mutating func retro() {
        let now = Int((second * 60).rounded())
        for lamp in 0 ..< 60 { dot(point(Double(lamp) / 60, radius), 1.7, lamp <= now ? glow[1] : faint) }
        for number in 0 ..< 12 { dot(point(Double(number) / 12, radius - 8 * unit), 1.7, glow[0].opacity(0.7)) }
        hand(hour, 0.42, 3.6, glow[1], halo: glow[1].opacity(0.7))
        hand(minute, 0.66, 2.4, glow[1], halo: glow[1].opacity(0.7))
    }
}
