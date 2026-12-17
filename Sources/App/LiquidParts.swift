// What Liquid is drawn with (docs/THEMES.md). Which way a piece's sides go is worked out for the whole bar (`BarPieces`).

import BarModel
import SwiftUI

/// How a piece lies in its window: what its sides do, and the room its window has for them. A plain box fills its window.
struct Seat: Hashable {
    var sides: Sides?
    var top: CGFloat = 0, left: CGFloat = 0, right: CGFloat = 0

    init() {}

    /// `sides` are where it ends up, which its window has room for at once; `drawn` is how it looks on the way there.
    init(_ piece: CGRect, _ sides: Sides, drawn: Sides, bar: CGRect) {
        let room = Outline.room(piece, sides, bar: bar)
        (self.sides, top, left, right) = (drawn, piece.minY - room.minY, piece.minX - room.minX, room.maxX - piece.maxX)
    }

    /// The window of a piece that is there.
    func window(_ piece: CGRect) -> CGRect { CGRect(x: piece.minX - left, y: piece.minY - top, width: left + piece.width + right, height: top + piece.height) }
    /// And the piece in a window.
    func piece(in window: CGRect) -> CGRect { CGRect(x: window.minX + left, y: window.minY + top, width: window.width - left - right, height: window.height - top) }

    func hasSameRoom(as other: Seat) -> Bool { (top, left, right) == (other.top, other.left, other.right) }
}

extension View {
    /// Outside of every animation: a window has its new size at once, and what is in it must not lag behind.
    /// `reaching`: what is in it goes up to the bar's top by itself.
    func seated(_ seat: Seat, reaching: Bool = false) -> some View {
        padding(EdgeInsets(top: reaching ? 0 : seat.top, leading: seat.left, bottom: 0, trailing: seat.right))
    }

    /// For what a button shows: a click at the very edge of the screen, above the piece, is for it too.
    func reaching(up top: CGFloat) -> some View { padding(.top, top).contentShape(Rectangle()) }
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
                // Inside its edge, but not along the screen's nor where it goes on in another window.
                shape.stroke(Color(line), lineWidth: 2).clipShape(shape).mask {
                    Rectangle().padding(EdgeInsets(top: 1 - theme.inset, leading: Self.start(sides.left), bottom: pours ? Pour.corner : 0, trailing: Self.start(sides.right)))
                }
            }
        }
    }

    private static func start(_ side: Side) -> CGFloat {
        switch side {
        case .flare: -12
        case .straight: 0
        case let .joined(out), let .wall(out): 1 - out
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

/// Liquid that stands up to a level, 0 to 1. Its surface climbs the walls a little.
struct Level: Shape {
    var level: Double
    /// How far: 1 in the battery's capsule, more in something larger.
    var climb: CGFloat = 1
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

/// The charge as liquid in a capsule. Its number is light above the surface and dark in the liquid, so it reads at every level.
struct LiquidBattery: View {
    static let size = CGSize(width: 28, height: 16)

    var sample: BatterySample?
    var theme: Theme
    /// For a picture: how long the bubbles have been rising.
    var still: Double?
    @State private var rising: Date?
    @Environment(\.isStandIn) private var isStandIn

    var body: some View {
        let level = Level(level: Double(sample?.percent ?? 0) / 100), colours = colours
        HStack(spacing: -2) {
            ZStack {
                Capsule().fill(Color(theme.text).opacity(0.14))
                number.foregroundStyle(Color(theme.text))
                ZStack {
                    LinearGradient(colors: colours.liquid, startPoint: .leading, endPoint: .trailing)
                    number.foregroundStyle(colours.ink)
                    if let still { Bubbles(time: still) } else if let rising, !isStandIn {
                        TimelineView(.animation(minimumInterval: 1 / 30)) { context in Bubbles(time: context.date.timeIntervalSince(rising)) }
                    }
                }
                .mask(level)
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

    /// Green while it charges, red when it is nearly empty, else the theme's own.
    private var colours: (liquid: [Color], ink: Color) {
        if sample?.charging == true { return ([0x30D158, 0x5BE37F, 0x9BF2B0].map { Color(RGBA($0)) }, .black) }
        if let sample, sample.percent <= 20 { return ([0xFF453A, 0xFF6B5E, 0xFF8A5E].map { Color(RGBA($0)) }, .black) }
        return (theme.liquid.map { Color($0) }, Color(theme.onLiquid))
    }
}

/// A few bubbles that rise for a moment and are gone.
struct Bubbles: View {
    static let lasting = 4.0
    private static let all: [(x: CGFloat, size: CGFloat, late: Double)] = [(6, 2.5, 0), (22, 2.5, 0.5), (18, 2, 1.1), (10, 2, 1.6)]

    var time: Double

    var body: some View {
        let _ = Draws.count("bubbles")
        Canvas { context, size in
            for bubble in Self.all where time > bubble.late {
                let turn = ((time - bubble.late) / 1.8).truncatingRemainder(dividingBy: 1), y = size.height - 2 - turn * (size.height - 3)
                context.opacity = 0.8 * (1 - turn) * min(max((Self.lasting - time) / 0.6, 0), 1)
                context.fill(Path(ellipseIn: CGRect(x: bubble.x - bubble.size / 2, y: y - bubble.size / 2, width: bubble.size, height: bubble.size)), with: .color(.white))
            }
        }
    }
}

/// The desktop that shows hangs lower than the rest, with a line of light at its foot.
struct HangingLight: View {
    /// How far below the bar it ends.
    static let below: CGFloat = 6

    var theme: Theme
    var sides: Sides

    /// Of the whole drop, on tiles so high.
    static func height(_ tile: CGFloat, _ theme: Theme) -> CGFloat { tile + theme.inset + below }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            HangingPiece(theme: theme, fill: theme.pillFill, sides: sides).frame(height: Self.height(size.height, theme))
            Capsule().fill(theme.pour).frame(width: max(size.width / 2, min(size.width - 6, 10)), height: 4)
                .position(x: size.width / 2, y: size.height + 2)
        }
    }
}

/// Everything but the light, to be filled even-odd. It slides along with the light.
struct Around: Shape {
    var light: Hanging?
    var left: CGFloat, width: CGFloat
    var height: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> { get { .init(left, width) } set { (left, width) = (newValue.first, newValue.second) } }

    func path(in rect: CGRect) -> Path {
        var path = Path(rect.insetBy(dx: -40, dy: -40))
        if let light { path.addPath(light.path(in: CGRect(x: rect.minX + left, y: rect.minY, width: width, height: height))) }
        return path
    }
}

/// Liquid at a piece's foot, as far along as the song is.
struct SongFoot: Shape {
    static let height: CGFloat = 5.5
    var fraction: Double
    var animatableData: Double { get { fraction } set { fraction = newValue } }

    func path(in rect: CGRect) -> Path {
        let end = rect.minX + rect.width * fraction, top = rect.maxY - Self.height
        return Path { path in
            guard end > rect.minX else { return }
            path.move(to: CGPoint(x: rect.minX, y: top))
            path.addLine(to: CGPoint(x: max(end - 8, rect.minX), y: top))
            path.addQuadCurve(to: CGPoint(x: end + 3, y: rect.maxY), control: CGPoint(x: end, y: top))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}
