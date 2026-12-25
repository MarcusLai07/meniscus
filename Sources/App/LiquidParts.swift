// What Liquid is drawn with (docs/THEMES.md). Which way a piece's sides go is worked out for the whole bar (`BarPieces`).

import BarModel
import SwiftUI

/// How a piece lies in its window: what its sides do, and the room its window has for them. The window is as high as the bar: over
/// and under a piece are macOS's own items, and a click there opened them (seen live 2026-12-25).
struct Seat: Hashable {
    /// Nil for a plain box.
    var sides: Sides?
    var top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0

    /// A box that fills its window.
    init() {}

    /// A box on a bar.
    init(_ piece: CGRect, bar: CGRect) { (top, bottom) = (piece.minY - bar.minY, bar.maxY - piece.maxY) }

    /// `sides` are where it ends up, which its window has room for at once; `drawn` is how it looks on the way there.
    init(_ piece: CGRect, _ sides: Sides, drawn: Sides, bar: CGRect) {
        let room = Outline.room(piece, sides, bar: bar)
        (self.sides, top, left, bottom, right) = (drawn, piece.minY - room.minY, piece.minX - room.minX, bar.maxY - piece.maxY, room.maxX - piece.maxX)
    }

    /// The window of a piece that is there.
    func window(_ piece: CGRect) -> CGRect { CGRect(x: piece.minX - left, y: piece.minY - top, width: left + piece.width + right, height: top + piece.height + bottom) }
    /// And the piece in a window.
    func piece(in window: CGRect) -> CGRect { CGRect(x: window.minX + left, y: window.minY + top, width: window.width - left - right, height: window.height - top - bottom) }

    func hasSameRoom(as other: Seat) -> Bool { (top, left, bottom, right) == (other.top, other.left, other.bottom, other.right) }
}

extension View {
    /// Outside of every animation: a window has its new size at once, and what is in it must not lag behind.
    /// `reaching`: what is in it goes from the bar's top to its foot by itself.
    func seated(_ seat: Seat, reaching: Bool = false) -> some View {
        padding(EdgeInsets(top: reaching ? 0 : seat.top, leading: seat.left, bottom: reaching ? 0 : seat.bottom, trailing: seat.right))
    }

    /// What is drawn, in something that is as high as the bar.
    func inPiece(_ seat: Seat) -> some View { padding(EdgeInsets(top: seat.top, leading: 0, bottom: seat.bottom, trailing: 0)) }

    /// For what a button shows: a click at the very edge of the screen, above the piece, or just under it, is for it too.
    func reaching(_ seat: Seat) -> some View { inPiece(seat).contentShape(Rectangle()) }
}

/// A piece's outline, in the frame of the piece itself: it reaches out of it, up to the bar's top and to the sides.
struct Hanging: Shape {
    var sides: Sides
    /// From the bar's top down to the piece.
    var top: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(Outline.path(rect, sides, bar: CGRect(x: rect.minX, y: rect.minY - top, width: rect.width, height: top + rect.height)))
    }
}

/// A piece of the bar that hangs from the screen's edge.
struct HangingPiece: View {
    var theme: Theme
    var fill: RGBA
    var sides: Sides
    /// A panel pours out of it, and its line goes round that instead of along its foot.
    var pours = false

    var body: some View {
        let shape = Hanging(sides: sides, top: theme.inset)
        ZStack {
            shape.fill(Color(theme.tint(fill)))
            if let line = theme.edge.first {
                // Inside its edge, but not along the screen's nor down where it goes on in another window.
                Hanging(sides: Sides(left: Self.on(sides.left), right: Self.on(sides.right)), top: theme.inset).stroke(Color(line), lineWidth: 2).clipShape(shape).mask {
                    Rectangle().padding(EdgeInsets(top: 1 - theme.inset, leading: -24, bottom: pours ? Pour.corner : 0, trailing: -24))
                }
            }
        }
    }

    /// With its end out of sight, where it goes on.
    private static func on(_ side: Side) -> Side {
        switch side {
        case .flare, .straight: side
        case let .joined(out): .joined(out + 2)
        case let .wall(out): .wall(out + 2)
        }
    }
}

// MARK: A panel that pours

struct Poured: Shape {
    var pour: Pour
    var by: CGFloat, loose: CGFloat
    /// Only its edge.
    var line = false
    var animatableData: AnimatablePair<CGFloat, CGFloat> { get { .init(by, loose) } set { (by, loose) = (newValue.first, newValue.second) } }

    func path(in rect: CGRect) -> Path { Path(line ? pour.line(by, loose: loose) : pour.path(by, loose: loose)) }
}

final class PourModel: ObservableObject {
    /// In the window's own coordinates.
    @Published var pour: Pour
    @Published var content: AnyView
    /// How far it has come, and how far it has let go of the bar.
    @Published var by: CGFloat = 0
    @Published var loose: CGFloat = 0
    /// From as see-through as the piece it comes out of, 0, to not at all, 1. Both go there together, so there is no line between them.
    @Published var solid: Double

    init(_ pour: Pour, _ content: AnyView, solid: Double = 1) { (self.pour, self.content, self.solid) = (pour, content, solid) }
}

/// A panel and the neck it hangs on.
struct PouredPanel: View {
    var theme: Theme
    @ObservedObject var model: PourModel

    var body: some View {
        let shape = Poured(pour: model.pour, by: model.by, loose: model.loose), into = model.pour.into
        ZStack(alignment: .topLeading) {
            shape.fill(Color(theme.panelFill)).opacity(theme.opacity + (1 - theme.opacity) * model.solid)
            if let line = theme.edge.first { Poured(pour: model.pour, by: model.by, loose: model.loose, line: true).stroke(Color(line), lineWidth: 2).clipShape(shape) }
            model.content.environment(\.isPoured, true).frame(width: into.width, height: into.height).offset(x: into.minX, y: into.minY)
                .modifier(Arriving(by: model.by)).clipShape(shape)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// What is in a panel comes when most of the liquid is there.
private struct Arriving: ViewModifier, Animatable {
    var by: CGFloat
    var animatableData: CGFloat { get { by } set { by = newValue } }

    func body(content: Content) -> some View { content.opacity(min(max((by - 0.45) / 0.5, 0), 1)) }
}

extension EnvironmentValues {
    /// The liquid is the panel's back already.
    @Entry var isPoured = false
}

// MARK: Liquid in things

extension Theme {
    /// The colours liquid is made of, from its left end to its right.
    var pour: LinearGradient { LinearGradient(colors: liquid.map { Color($0) }, startPoint: .leading, endPoint: .trailing) }
}

/// Liquid that fills something from its left end, 0 to 1. Its surface bulges a little.
struct Filling: Shape {
    var level: Double
    var animatableData: Double { get { level } set { level = newValue } }

    func path(in rect: CGRect) -> Path {
        guard level > 0 else { return Path() }
        // Never less than can be seen in the round end.
        let x = rect.minX + (level >= 1 ? rect.width + 2 : max(rect.width * level, 4))
        return Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: x - 0.8, y: rect.minY))
            path.addQuadCurve(to: CGPoint(x: x - 0.8, y: rect.maxY), control: CGPoint(x: x + 1.2, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

/// Liquid that stands up to a level, 0 to 1. Its surface climbs the walls a little.
struct Level: Shape {
    var level: Double
    /// How far, for something about 16 points high as 1.
    var climb: CGFloat
    var animatableData: Double { get { level } set { level = newValue } }

    func path(in rect: CGRect) -> Path {
        guard level > 0 else { return Path() }
        let y = rect.maxY - rect.height * level
        return Path { path in
            path.move(to: CGPoint(x: rect.minX - 2, y: y - 0.8 * climb))
            path.addQuadCurve(to: CGPoint(x: rect.maxX + 2, y: y - 0.8 * climb), control: CGPoint(x: rect.midX, y: y + 1.8 * climb))
            path.addLine(to: CGPoint(x: rect.maxX + 2, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX - 2, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

/// A drop, hanging from its tip.
struct Drop: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.width / 2, middle = rect.maxY - radius
        return Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addCurve(to: CGPoint(x: rect.maxX, y: middle), control1: CGPoint(x: rect.midX + radius * 0.42, y: rect.minY + (middle - rect.minY) * 0.39),
                          control2: CGPoint(x: rect.maxX, y: rect.minY + (middle - rect.minY) * 0.66))
            path.addArc(center: CGPoint(x: rect.midX, y: middle), radius: radius, startAngle: .zero, endAngle: .degrees(180), clockwise: false)
            path.addCurve(to: CGPoint(x: rect.midX, y: rect.minY), control1: CGPoint(x: rect.minX, y: rect.minY + (middle - rect.minY) * 0.66),
                          control2: CGPoint(x: rect.midX - radius * 0.42, y: rect.minY + (middle - rect.minY) * 0.39))
        }
    }
}

/// The charge as liquid that fills a capsule from the left. Its number is dark in the liquid and light beside it, so it reads at
/// every level.
struct LiquidBattery: View {
    static let size = CGSize(width: 28, height: 16)

    var sample: BatterySample?
    var theme: Theme
    /// For a picture: how long the bubbles have been rising.
    var still: Double?
    @State private var rising: Date?
    @Environment(\.isStandIn) private var isStandIn

    var body: some View {
        let level = Double(sample?.percent ?? 0) / 100, colours = colours
        HStack(spacing: -2) {
            ZStack {
                Capsule().fill(Color(theme.text).opacity(0.14))
                number.foregroundStyle(Color(theme.text))
                ZStack {
                    LinearGradient(colors: colours.liquid, startPoint: .leading, endPoint: .trailing)
                    number.foregroundStyle(colours.ink)
                    if let still { Bubbles(time: still, level: level) } else if let rising, !isStandIn {
                        TimelineView(.animation(minimumInterval: 1 / 30)) { context in Bubbles(time: context.date.timeIntervalSince(rising), level: level) }
                    }
                }
                .mask(Filling(level: level))
                Capsule().strokeBorder(Color(theme.text).opacity(0.25), lineWidth: 1)
            }
            .frame(width: Self.size.width, height: Self.size.height)
            .clipShape(Capsule())
            // Against its end: a bolt while it charges, a plug while the adapter runs the Mac.
            if let sample, sample.pluggedIn {
                Image(systemName: sample.charging ? "bolt.fill" : "powerplug.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(colours.liquid[1])
                    .frame(width: 8)
            }
        }
        .fixedSize()
        .onChange(of: sample) { old, new in
            guard let new, new.charging, old?.charging != true || old?.percent != new.percent, !Motion.isReduced else { return }
            rising = Date()
        }
        .task(id: rising) {
            guard rising != nil, (try? await Task.sleep(for: .seconds(Bubbles.lasting))) != nil else { return }
            rising = nil
        }
    }

    private var number: some View {
        let percent = sample?.percent ?? 0
        return Text(sample == nil ? "" : "\(percent)").font(theme.font(percent > 99 ? 10 : 11, .heavy, digits: true)).frame(width: Self.size.width, height: Self.size.height)
    }

    /// Green while it charges; else as good as the charge is, or the theme's own until it is nearly empty.
    private var colours: (liquid: [Color], ink: Color) {
        if sample?.charging == true { return ([0x30D158, 0x5BE37F, 0x9BF2B0].map { Color(RGBA($0)) }, .black) }
        if theme.levels, let sample { return (LevelColour.along(LevelScale.charge.strain(Double(sample.percent) / 100), fallsShort: true).map { Color($0) }, Color(LevelColour.ink)) }
        if let sample, sample.percent <= 20 { return ([0xFF453A, 0xFF6B5E, 0xFF8A5E].map { Color(RGBA($0)) }, .black) }
        return (theme.liquid.map { Color($0) }, Color(theme.onLiquid))
    }
}

/// A few bubbles that rise for a moment and are gone, in as much of the capsule as is full.
struct Bubbles: View {
    static let lasting = 4.0
    private static let all: [(x: CGFloat, size: CGFloat, late: Double)] = [(6, 2.5, 0), (22, 2.5, 0.5), (18, 2, 1.1), (10, 2, 1.6)]

    var time: Double
    var level: Double

    var body: some View {
        let _ = Draws.count("bubbles")
        Canvas { context, size in
            for bubble in Self.all where time > bubble.late {
                let turn = ((time - bubble.late) / 1.8).truncatingRemainder(dividingBy: 1), y = size.height - 2 - turn * (size.height - 3)
                context.opacity = 0.8 * (1 - turn) * min(max((Self.lasting - time) / 0.6, 0), 1)
                context.fill(Path(ellipseIn: CGRect(x: bubble.x * level - bubble.size / 2, y: y - bubble.size / 2, width: bubble.size, height: bubble.size)), with: .color(.white))
            }
        }
    }
}

/// Lights up the desktop that shows, around its icons, inside the piece all desktops lie on.
struct LiquidLight: View {
    var theme: Theme

    var body: some View {
        GeometryReader { proxy in
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            // On a low bar the icons need all of the piece's height.
            shape.fill(theme.pour).opacity(0.4).overlay(shape.strokeBorder(theme.pour, lineWidth: 1.5)).padding(.vertical, proxy.size.height < 22 ? 0 : 2)
        }
    }
}

/// Liquid at a piece's foot, as far along as the song is.
struct SongFoot: Shape {
    static let height: CGFloat = 5.5
    var fraction: Double
    /// Beside a neighbour the piece has no round corner for it to start in, so it starts round itself.
    var startsRound = false
    var animatableData: Double { get { fraction } set { fraction = newValue } }

    func path(in rect: CGRect) -> Path {
        let end = rect.minX + rect.width * fraction, reach = startsRound ? min(11, (end + 3 - rect.minX) / 2) : 11
        // At first a low mound, or it would be a thorn.
        let top = rect.maxY - min(Self.height, reach)
        return Path { path in
            guard end > rect.minX else { return }
            if startsRound {
                path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
                path.addQuadCurve(to: CGPoint(x: rect.minX + reach, y: top), control: CGPoint(x: rect.minX + reach * 3 / 11, y: top))
                path.addLine(to: CGPoint(x: end + 3 - reach, y: top))
            } else {
                path.move(to: CGPoint(x: rect.minX, y: top))
                path.addLine(to: CGPoint(x: max(end - 8, rect.minX), y: top))
            }
            path.addQuadCurve(to: CGPoint(x: end + 3, y: rect.maxY), control: CGPoint(x: end, y: top))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}
