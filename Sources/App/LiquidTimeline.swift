// How Liquid draws the Timeline (docs/THEMES.md): a tube that drains as the day goes by, and the card on its neck.

import BarModel
import SwiftUI

/// What is left of the day is liquid, and its surface is the line for now.
struct LiquidRuler: View {
    var theme: Theme
    /// Where the surface is, from the top.
    var now: CGFloat
    /// Where a card hangs on it. Around there it isn't see-through, as the card isn't, or there would be a line between them.
    var holds: CGFloat?

    var body: some View {
        let shape = Capsule(), left = Left(now: now)
        ZStack {
            if theme.isClear { Glass(radius: DayRulerView.width / 2) }
            shape.fill(Color(theme.pillFill.faded(theme.opacity)))
            if theme.isClear, let holds {
                GeometryReader { proxy in
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.35), .init(color: .black, location: 0.65), .init(color: .clear, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(width: proxy.size.width, height: 240).position(x: proxy.size.width / 2, y: holds)
                }
                .foregroundStyle(Color(theme.panelFill)).compositingGroup()
                .transition(.opacity)
            }
            GeometryReader { proxy in
                LinearGradient(colors: theme.wash(theme.liquid, under: 0, most: 0.42).map { Color($0) }, startPoint: UnitPoint(x: 0.5, y: now / max(proxy.size.height, 1)), endPoint: .bottom)
                    .mask(left)
            }
            Left(now: now, line: true).stroke(Color(theme.liquid[0]), lineWidth: 3)
            if let line = theme.edge.first { shape.strokeBorder(Color(line), lineWidth: 1) }
        }
        .clipShape(shape)
    }

    /// The surface climbs the glass at both sides.
    private struct Left: Shape {
        var now: CGFloat
        var line = false

        func path(in rect: CGRect) -> Path {
            let high = rect.minY + now - 6, low = rect.minY + now + 2.5, width = rect.width
            return Path { path in
                path.move(to: CGPoint(x: rect.minX - 4, y: high - 2))
                path.addCurve(to: CGPoint(x: rect.midX, y: low), control1: CGPoint(x: rect.minX + width * 0.12, y: low - 1), control2: CGPoint(x: rect.minX + width * 0.3, y: low))
                path.addCurve(to: CGPoint(x: rect.maxX + 4, y: high - 2), control1: CGPoint(x: rect.maxX - width * 0.3, y: low), control2: CGPoint(x: rect.maxX - width * 0.12, y: low - 1))
                guard !line else { return }
                path.addLine(to: CGPoint(x: rect.maxX + 4, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX - 4, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}

/// A drop of colour that swims in the tube, with a rim, as it may have the liquid's own colour.
struct LiquidEvent: View {
    var color: RGBA
    var on: Bool, over: Bool, pointed: Bool, alone: Bool
    var theme: Theme

    var body: some View {
        theme.tablet.fill(Color(color))
            .background { theme.tablet.fill(Color(on || pointed ? theme.text : theme.panelFill)).padding(-1).opacity(over && !pointed ? 0 : 1) }
            .scaleEffect(x: pointed && alone ? 1.25 : 1)
            .opacity(over && !pointed ? 0.4 : 1)
    }
}

/// The card and the neck it hangs on, which reaches out of it to the ruler.
struct LiquidCard: View {
    var theme: Theme
    var leading: Bool
    var neck: Neck

    var body: some View {
        let shape = Hung(neck: neck, leading: leading)
        ZStack {
            shape.fill(Color(theme.panelFill))
            if let line = theme.edge.first { Hung(neck: neck, leading: leading, line: true).stroke(Color(line), lineWidth: 2).clipShape(shape) }
        }
    }

    private struct Hung: Shape {
        var neck: Neck
        var leading: Bool
        var line = false

        func path(in rect: CGRect) -> Path {
            Path(line ? neck.line(rect.size, leading: leading) : neck.path(rect.size, leading: leading)).offsetBy(dx: rect.minX, dy: rect.minY)
        }
    }
}
